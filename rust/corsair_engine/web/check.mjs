// Plays what `record_matches.dart` wrote through the WebAssembly build of
// the engine (feature `ffi`), and says whether every step came out as in
// Dart. `check` runs anywhere; from a shell:
//
//     node web/check.mjs <corsair_engine.wasm> <matches.jsonl>
//
// The exit code is 1 if anything differs. See PARITY.md.

/** Whether two JSON values say the same. A key with `null` is as none. */
function same(a, b) {
  if (a == null || b == null) return a == null && b == null;
  if (Array.isArray(a) || Array.isArray(b)) {
    return Array.isArray(a) && Array.isArray(b) && a.length === b.length && a.every((item, i) => same(item, b[i]));
  }
  if (typeof a === 'object' && typeof b === 'object') {
    return [...new Set([...Object.keys(a), ...Object.keys(b)])].every((key) => same(a[key], b[key]));
  }
  return a === b;
}

/** The functions of the module `bytes`, with texts in and JSON out. */
async function load(bytes) {
  // The bot works out one number with the browser's own function, as Dart
  // does there (`exp` in `src/planner.rs`).
  const { instance } = await WebAssembly.instantiate(bytes, { env: { exp: Math.exp } });
  const lib = instance.exports;
  const encoder = new TextEncoder();
  const decoder = new TextDecoder();
  // Memory can move whenever the module is called, so it is looked up anew.
  const view = () => new DataView(lib.memory.buffer);
  const send = (text, call) => {
    const sent = encoder.encode(text);
    const at = lib.corsair_alloc(sent.length);
    new Uint8Array(lib.memory.buffer, at, sent.length).set(sent);
    try {
      return call(at, sent.length);
    } finally {
      lib.corsair_free(at, sent.length);
    }
  };
  const read = (answer) => {
    const length = view().getUint32(answer, true);
    const json = JSON.parse(decoder.decode(new Uint8Array(lib.memory.buffer, answer + 4, length)));
    lib.corsair_answer_free(answer);
    return json;
  };
  return {
    abi: () => lib.corsair_abi(),
    catalog: (json) => send(json, lib.corsair_catalog_new),
    matchNew(catalog, json, writesLog) {
      const slot = lib.corsair_alloc(4);
      try {
        const { error } = read(send(json, (at, length) => lib.corsair_match_new(catalog, at, length, writesLog ? 1 : 0, slot)));
        return error ? { error } : { game: view().getUint32(slot, true) };
      } finally {
        lib.corsair_free(slot, 4);
      }
    },
    matchCopy: (game) => lib.corsair_match_copy(game),
    matchFree: (game) => lib.corsair_match_free(game),
    apply: (game, seat, action) => read(send(action, (at, length) => lib.corsair_match_apply(game, seat, at, length))).error ?? null,
    legal: (game, seat) => read(lib.corsair_match_legal(game, seat)).ok,
    state: (game) => read(lib.corsair_match_state(game)).ok,
    bot(catalog, json, moves, judge) {
      const copy = (values) => {
        const at = lib.corsair_alloc(values.byteLength);
        new Uint8Array(lib.memory.buffer, at, values.byteLength).set(new Uint8Array(values.buffer, values.byteOffset, values.byteLength));
        return at;
      };
      const movesAt = copy(moves);
      const judgeAt = judge ? copy(judge) : 0;
      try {
        return send(json, (at, length) => lib.corsair_bot_new(catalog, at, length, movesAt, moves.length, judgeAt, judge ? judge.length : 0));
      } finally {
        lib.corsair_free(movesAt, moves.byteLength);
        if (judge) lib.corsair_free(judgeAt, judge.byteLength);
      }
    },
    botFree: (bot) => lib.corsair_bot_free(bot),
    decide: (bot, game, seat) => read(lib.corsair_bot_decide(bot, game, seat)).ok,
  };
}

function floats(base64) {
  const text = atob(base64);
  const bytes = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) bytes[i] = text.charCodeAt(i);
  return new Float32Array(bytes.buffer);
}

/** Plays the lines of `text` through the module `bytes`. */
export async function check(bytes, text) {
  const lib = await load(bytes);
  const lines = text.split('\n').filter((line) => line.length > 0);
  const head = JSON.parse(lines[0]);
  const writesLog = head.writesLog === true;
  const catalog = lib.catalog(JSON.stringify(head.catalog));
  const report = { abi: lib.abi(), matches: 0, steps: 0, same: 0, tried: 0, decided: 0, first: null, seconds: 0 };
  if (catalog === 0) {
    report.first = 'The module could not read the cards.';
    return report;
  }
  const started = Date.now();
  let game = 0;
  let bot = 0;
  const differs = (why) => {
    report.first ??= `match ${report.matches}, step ${report.steps}: ${why}`;
    if (game) lib.matchFree(game);
    game = 0;
  };
  for (const raw of lines.slice(1)) {
    const line = JSON.parse(raw);
    if ('deckCheck' in line) continue;
    if ('match' in line) {
      if (game) lib.matchFree(game);
      if (bot) lib.botFree(bot);
      game = 0;
      bot = 0;
      report.matches++;
      const made = lib.matchNew(
        catalog,
        JSON.stringify({ matchId: `m${line.match}`, p1Deck: line.p1Deck, p2Deck: line.p2Deck, seed: line.seed, terms: line.terms }),
        writesLog,
      );
      if (made.error) {
        differs(`the match was refused: ${JSON.stringify(made.error)}`);
        continue;
      }
      game = made.game;
      if (!same(lib.state(game), line.state)) {
        differs('the first state');
        continue;
      }
      if (line.networks && head.plan) {
        const layout = (of) => ({ cards: of.cards, first: of.first, second: of.second });
        const { moves, judge } = line.networks;
        bot = lib.bot(
          catalog,
          JSON.stringify({ moves: layout(moves), judge: judge ? layout(judge) : null, guesses: head.plan.guesses, depth: head.plan.moves }),
          floats(moves.values),
          judge ? floats(judge.values) : null,
        );
        if (!bot) differs('the bot, which the library could not make');
      }
      continue;
    }
    if (!game) continue;
    report.steps++;
    const seat = line.seat === 'p1' ? 0 : 1;
    if (line.legal && !same(lib.legal(game, seat), line.legal)) {
      differs('the moves that are offered');
      continue;
    }
    if (line.plan && !bot) {
      // `--networks` or `--weights` of the recorder writes what it needs.
      differs('a decision of the bot, which has no bot to compare with');
      continue;
    }
    if (line.plan) {
      const found = lib.decide(bot, game, seat);
      if (!same(found.moves, line.plan.moves) || !same(found.scores, line.plan.scores) || !same(found.chances, line.plan.chances)) {
        differs(`what the bot decided: ${JSON.stringify(found).slice(0, 700)} instead of ${JSON.stringify(line.plan).slice(0, 700)}`);
        continue;
      }
      report.decided++;
    }
    for (const tried of line.wrong ?? []) {
      // On a copy, because some of them are allowed after all.
      const copy = lib.matchCopy(game);
      const answer = lib.apply(copy, tried.seat === 'p1' ? 0 : 1, JSON.stringify(tried.action));
      const isSame = 'code' in tried ? same(answer, { code: tried.code, message: tried.message }) : answer === null && same(lib.state(copy), tried.state);
      lib.matchFree(copy);
      if (!isSame) {
        differs(`a move that Dart tried beside the real one: ${JSON.stringify(answer)}`);
        break;
      }
      report.tried++;
    }
    if (!game) continue;
    const refused = lib.apply(game, seat, JSON.stringify(line.action));
    if (refused) {
      differs(`the move was refused: ${JSON.stringify(refused)}`);
      continue;
    }
    if (!same(lib.state(game), line.state)) {
      differs('the state after the move');
      continue;
    }
    report.same++;
  }
  report.seconds = (Date.now() - started) / 1000;
  return report;
}

/** The report as lines, and whether everything was the same. */
export function summary(report) {
  const lines = [
    `interface ${report.abi}`,
    `matches: ${report.matches}`,
    `steps the same: ${report.same} of ${report.steps}`,
    `moves beside the real ones that came out the same: ${report.tried}`,
    `decisions of the bot that were the same: ${report.decided}`,
    ...(report.first ? [`first difference: ${report.first}`] : []),
  ];
  return { lines, isSame: report.matches > 0 && report.same === report.steps && !report.first };
}

if (typeof process !== 'undefined' && process.argv[1]?.endsWith('check.mjs')) {
  const { readFileSync } = await import('node:fs');
  const report = await check(readFileSync(process.argv[2]), readFileSync(process.argv[3], 'utf8'));
  const { lines, isSame } = summary(report);
  console.log(lines.join('\n'));
  process.exit(isSame ? 0 : 1);
}
