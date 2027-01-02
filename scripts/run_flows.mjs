#!/usr/bin/env node
// Runs the main flows of each app in a real browser, against its real server.
// CI runs this on every PR for the apps it affects, so runtime proof is not
// something an agent can only claim.
//
// Usage: node scripts/run_flows.mjs [--shard 1/2] [--changed | <app>...]   (default: all apps)
// `--shard` runs one of equal shares of each app's flows, so that CI can use several machines.
//
// apps/<app>/flows.json:
//   { "server": { "app": "tavern_server", "env": { "NAME": "value" } },   // optional
//     "flows": [ { "name": "browse_menu", "args": ["--expect", "text"], "seconds": 40 } ] }
// `seconds` is for one that takes longer than 30 in CI, so that the shares stay equal.
// `args` are options of scripts/preview_app.mjs. The server starts in its own folder.
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, readFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(fileURLToPath(import.meta.url), '../..');
const specs = new Map(
  readdirSync(join(root, 'apps'))
    .filter((app) => existsSync(join(root, 'apps', app, 'flows.json')))
    .map((app) => [app, JSON.parse(readFileSync(join(root, 'apps', app, 'flows.json'), 'utf8'))]),
);

const servers = new Set();
const compiled = new Set();
process.on('exit', () => servers.forEach((server) => server.kill()));

function fail(message) {
  console.error(`FLOWS_FAILED: ${message}`);
  process.exit(1);
}

function selectApps(args) {
  if (!args.length) return [...specs.keys()];
  if (args[0] !== '--changed') {
    const unknown = args.filter((app) => !specs.has(app));
    if (unknown.length) fail(`no flows.json for ${unknown.join(', ')}`);
    return args;
  }
  const result = spawnSync('python3', ['scripts/changes.py', '--flows'], { cwd: root, encoding: 'utf8' });
  if (result.status !== 0) fail(`changes.py: ${result.stderr}`);
  return result.stdout.split('\n').filter(Boolean);
}

const freePort = () =>
  new Promise((done) => {
    const probe = createServer().listen(0, '127.0.0.1', () => {
      const { port } = probe.address();
      probe.close(() => done(port));
    });
  });

async function startServer({ app, env = {} }) {
  const cwd = join(root, 'apps', app);
  // Compiled, so that stopping this process stops the server itself.
  const exe = join(root, 'build', app);
  // Only once: another app may already run this server, and Linux does not let
  // anyone write to a program that runs.
  if (!compiled.has(app)) {
    mkdirSync(join(root, 'build'), { recursive: true });
    const compile = spawnSync('dart', ['compile', 'exe', `bin/${app}.dart`, '-o', exe], { cwd, encoding: 'utf8' });
    if (compile.status !== 0) fail(`${app} does not compile\n${compile.stdout}${compile.stderr}`);
    compiled.add(app);
  }

  const port = await freePort();
  const child = spawn(exe, [], { cwd, env: { ...process.env, ...env, HOST: '127.0.0.1', PORT: `${port}` } });
  servers.add(child);
  let log = '';
  child.stdout.on('data', (chunk) => (log += chunk));
  child.stderr.on('data', (chunk) => (log += chunk));
  const url = `http://127.0.0.1:${port}`;
  for (let i = 0; i < 100 && child.exitCode === null; i++) {
    const ok = await fetch(`${url}/health`).then((r) => r.ok, () => false);
    if (ok) return url;
    await new Promise((done) => setTimeout(done, 100));
  }
  fail(`${app} did not become healthy\n${log}`);
}

// Buffers output, so that apps running side by side do not mix their logs.
const run = (args) =>
  new Promise((done) => {
    const child = spawn('node', ['scripts/preview_app.mjs', ...args], { cwd: root });
    let log = '';
    child.stdout.on('data', (chunk) => (log += chunk));
    child.stderr.on('data', (chunk) => (log += chunk));
    child.on('close', (code) => done({ ok: code === 0, log }));
  });

const args = process.argv.slice(2);
let [share, shares] = [1, 1];
if (args[0] === '--shard') {
  [share, shares] = (/^([1-9]\d*)\/([1-9]\d*)$/.exec(args[1]) ?? fail('--shard needs a share such as 1/2')).slice(1).map(Number);
  if (share > shares) fail(`there is no share ${args[1]}`);
  args.splice(0, 2);
}
/** The flows of this share. Each flow is in exactly one, and they take about as long. */
function shareOf(flows) {
  const seconds = (flow) => flow.seconds ?? 9;
  const load = Array(shares).fill(0);
  const mine = new Set();
  for (const flow of [...flows].sort((a, b) => seconds(b) - seconds(a))) {
    const lightest = load.indexOf(Math.min(...load));
    load[lightest] += seconds(flow);
    if (lightest === share - 1) mine.add(flow);
  }
  return flows.filter((flow) => mine.has(flow));
}
const selected = [...new Set(selectApps(args))];
for (const app of selected) {
  const spec = specs.get(app);
  if (!spec.flows?.length) fail(`${app}: flows.json has no flows`);
  spec.flows = shareOf(spec.flows);
}
const apps = selected.filter((app) => specs.get(app).flows.length);
const failed = [];
let count = 0;

async function runApp(app) {
  const { server, flows } = specs.get(app);
  const api = server && (await startServer(server));
  for (const [i, { name, args }] of flows.entries()) {
    const options = [app, '--name', name, ...args];
    if (api) options.push('--api', api);
    if (i > 0) options.push('--no-build');
    const { ok, log } = await run(options);
    console.log(`==> ${app}: ${name}\n${log}`);
    count++;
    if (!ok) failed.push(`${app}: ${name}`);
  }
}

// Two at a time: a build uses more than one core.
const queue = [...apps];
await Promise.all([0, 1].map(async () => {
  for (let app; (app = queue.shift()); ) await runApp(app);
}));
if (failed.length) fail(failed.join(', '));
console.log(count ? `FLOWS_OK: ${count} flows in ${apps.join(', ')}` : 'FLOWS_OK: no app affected');
process.exit(0); // A running server would keep Node alive; exiting also stops it.
