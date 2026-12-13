// Copies logs to out/ with the test key, RPC key, key arrays and recovery phrases removed.
import fs from 'node:fs';
import path from 'node:path';

const T = process.env.RUNNER_TEMP;
const E2E = path.join(process.env.SRC, 'tests', 'e2e');
const DATA = path.join(process.env.APPDATA, 'sentinel-node-manager-solana');
const out = path.resolve('out');
fs.mkdirSync(out, { recursive: true });

const list = (d) => (fs.existsSync(d)
  ? fs.readdirSync(d).map((f) => path.join(d, f)).filter((f) => fs.statSync(f).isFile())
  : []);
const files = [
  ...list(T).filter((f) => /(phase-.*\.log|phases\.txt|keysaver\.log|hashes\.txt)$/.test(f)),
  ...list(path.join(DATA, 'logs')),
  ...list(path.join(E2E, 'reports')),
  ...['cli-rest-state.json', 'e2e-state.json', 'e2e-calls.json', 'cli-args-result.json'].map((f) => path.join(E2E, f)).filter((f) => fs.existsSync(f)),
];

const keyFile = process.env.TEST_KEYFILE;
const secrets = [
  keyFile && fs.existsSync(keyFile) ? fs.readFileSync(keyFile, 'utf8').trim() : '',
  (process.env.HELIUS_RPC_URL || '').match(/key=([^&\s]+)/)?.[1] ?? '',
].filter(Boolean);
for (const f of files) {
  let t = fs.readFileSync(f, 'utf8');
  for (const s of secrets) t = t.split(s).join('***');
  t = t
    .replace(/\[(\s*\d{1,3}\s*,){31,}\s*\d{1,3}\s*\]/g, '[***]')
    .replace(/(\\?"mnemonic\\?"\s*:\s*)\\?"[^"]*"/gi, '$1"***"');
  fs.writeFileSync(path.join(out, path.basename(f)), t);
}
console.log(files.map((f) => path.basename(f)).join('\n'));
