#!/usr/bin/env node
// Runs the main flows of each app in a real browser, against its real server.
// CI runs this on every PR for the apps it affects, so runtime proof is not
// something an agent can only claim.
//
// Usage: node scripts/run_flows.mjs [--changed | <app>...]   (default: all apps)
//
// apps/<app>/flows.json:
//   { "server": { "app": "tavern_server", "env": { "NAME": "value" } },   // optional
//     "flows": [ { "name": "browse_menu", "args": ["--expect", "text"] } ] }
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

const apps = selectApps(process.argv.slice(2));
for (const app of apps) if (!specs.get(app).flows?.length) fail(`${app}: flows.json has no flows`);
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
