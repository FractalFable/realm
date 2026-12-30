// Runs the recorder of `packages/corsair_core/tool` as JavaScript, so that
// Dart works out its numbers as it does in a browser:
//
//     dart compile js -O2 -o <dir>/record.js tool/record_matches_js.dart
//     node web/record.mjs <dir>/record.js --out matches.jsonl [recorder options]
import { closeSync, openSync, readFileSync, writeSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';

const args = process.argv.slice(3);
const out = args[args.indexOf('--out') + 1];
if (!args.includes('--out') || !out) {
  console.error('Usage: record.mjs <record.js> --out <file> [recorder options]');
  process.exit(64);
}
const file = openSync(out, 'w');
globalThis.corsairRecorder = {
  args,
  read: (path) => readFileSync(path, 'utf8'),
  write: (text) => writeSync(file, text),
  say: (text) => console.log(text),
};
// What dart2js expects of a browser.
globalThis.self = globalThis;
createRequire(import.meta.url)(resolve(process.argv[2]));
closeSync(file);
