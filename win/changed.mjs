// Commands touched by the last app change: nodes.withdraw refusals, nodes.test over WireGuard and
// AmneziaWG, and the users count (payers) while a channel closes. Runs on the kept local node.
import { execFile } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const { connectCli, sleep } = await import(pathToFileURL(path.join(process.env.SRC, 'scripts/e2e/nm032/nm032-cli.mjs')));
const cli = await connectCli();
const GAP = 7_000;
const results = [];
const replies = [];

async function run(line, ms = 300_000) {
  const t = Date.now();
  const r = await cli.run(line, ms);
  let json;
  if (r.ok) {
    try {
      json = JSON.parse(r.text);
    } catch (err) {
      if (!(err instanceof SyntaxError)) throw err;
    }
  }
  replies.push({ at: new Date(t).toISOString(), ms: Date.now() - t, line, ok: r.ok, reply: String(r.ok ? r.text : r.error).slice(0, 4000) });
  return { ok: r.ok && json?.ok !== false, json, error: r.ok ? json?.error : r.error };
}
async function check(name, fn) {
  const t = Date.now();
  let status = 'PASS';
  let detail;
  try {
    detail = await fn();
  } catch (err) {
    status = 'FAIL';
    detail = err.message;
  }
  results.push({ name, status, detail, ms: Date.now() - t });
  console.log(`  ${status}  ${name}  - ${detail}  (${((Date.now() - t) / 1000).toFixed(1)}s)`);
  return status === 'PASS';
}
function assert(cond, msg) {
  if (!cond) throw new Error(msg);
}

/** Read without the app: the node account's bytes and the node key's token balance. */
async function rpc(method, params) {
  for (let i = 0; ; i += 1) {
    const res = await fetch(process.env.HELIUS_RPC_URL || 'https://api.devnet.solana.com', {
      method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
    });
    if (res.status === 429 && i < 6) {
      await sleep(1_000 * 2 ** i);
      continue;
    }
    const j = await res.json();
    if (j.error) throw new Error(`${method}: ${j.error.message}`);
    return j.result;
  }
}
async function onChain(n) {
  const a = await rpc('getAccountInfo', [n.nodePda, { encoding: 'base64', commitment: 'confirmed' }]);
  const t = await rpc('getTokenAccountsByOwner', [n.operatorAddress, { programId: 'TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb' }, { encoding: 'jsonParsed', commitment: 'confirmed' }]);
  const sigs = await rpc('getSignaturesForAddress', [n.operatorAddress, { limit: 1 }]);
  return JSON.stringify({
    account: createHash('sha256').update(a.value.data[0]).digest('hex').slice(0, 16),
    keyTokens: t.value.map((x) => x.account.data.parsed.info.tokenAmount.amount).join(),
    lastTx: sigs[0]?.signature.slice(0, 16),
  });
}

const n = (await run('nodes.list')).json.find((x) => x.target === 'local' && !x.removalStage);
if (!n) throw new Error('no local node is running');
const payers = async () => (await run(`nodes.status ${n.id}`)).json?.payers;
const revenue = async () => (await run(`nodes.chain ${n.id}`)).json?.revenue;

async function session(service) {
  await sleep(GAP);
  const r = await run(`nodes.test ${n.id} --service ${service}`, 420_000);
  const j = r.json ?? {};
  assert(r.ok, j.unsupported ?? j.blockedUpstream ?? r.error ?? 'session failed');
  assert(j.serviceType === service, `asked for ${service}, ran over ${j.serviceType}`);
  assert(j.downloadedBytes > 0 && j.revenueAfter > j.revenueBefore, `bytes ${j.downloadedBytes}, revenue ${j.revenueBefore} -> ${j.revenueAfter}`);
  return `${j.downloadedBytes} bytes, revenue ${j.revenueBefore} -> ${j.revenueAfter}`;
}

// ─── both protocols on one node ───
await check('nodes.setProtocols wireguard,amneziawg', async () => {
  await sleep(GAP);
  const r = await run(`nodes.setProtocols ${n.id} --protocols wireguard,amneziawg`, 480_000);
  assert(r.ok, r.error);
  const c = (await run(`nodes.chain ${n.id}`)).json;
  assert(c.protocols === 9, `chain mask ${c.protocols}, expected 9`);
  return 'chain mask 9';
});
await check('nodes.test over AmneziaWG: real traffic', () => session('amneziawg'));
await check('nodes.test over WireGuard: real traffic', () => session('wireguard'));

// ─── refusals must move nothing ───
await check('nodes.withdraw refused: nothing moves on chain', async () => {
  const before = await onChain(n);
  const rev = await revenue();
  assert(rev > 0, `revenue is ${rev}: an unchanged 0 would prove nothing`);
  const said = [];
  // Not base58; a valid address that is no wallet (off curve); zero; negative. Every one must say why.
  const noWallet = `${'1'.repeat(31)}2z`;
  for (const [flags, want] of [['--to not-an-address', /not a valid Solana address/], [`--to ${noWallet}`, /not a wallet/], ['--amount 0', /more than zero/], ['--amount -1', /more than zero/]]) {
    const r = await run(`nodes.withdraw --nodeId ${n.id} ${flags}`);
    assert(!r.ok, `accepted: ${flags}`);
    assert(want.test(r.error ?? ''), `${flags}: unclear reply "${r.error}"`);
    said.push(`${flags.slice(0, 22)}: ${r.error}`);
    await sleep(GAP);
    const after = await onChain(n);
    assert(after === before, `${flags} changed the chain: ${before} -> ${after}`);
  }
  assert((await revenue()) === rev, 'revenue changed');
  return `revenue still ${rev}; ${said.join(' | ')}`;
});

await check('wallet.send refuses an address that is no wallet', async () => {
  await sleep(GAP);
  const r = await run(`wallet.send --to ${'1'.repeat(31)}2z --amount 0.01`);
  assert(!r.ok, 'accepted');
  assert(r.error, 'refused without a reason');
  return `${r.json?.errorCode}: ${r.error}`;
});

// ─── users count ───
// The app starts closing a test channel right after its session, so no open channel is left to compare with.
// Control: the node's own list must hold a closing channel. The old count (everything not closed) would be >= 1.
const rawChannels = () => new Promise((resolve, reject) => {
  execFile('docker', ['--context', 'desktop-linux', 'exec', `sentinel-sol-${n.id.slice(0, 12)}`, 'sentinel-dvpn', '--home', '/root/.dvpnd/ctl', '--output', 'json', 'node', 'positions', '--instance', 'n1'], { timeout: 60_000 }, (err, stdout, stderr) => {
    if (err) {
      reject(new Error(`docker exec: ${stderr || err.message}`));
      return;
    }
    const j = JSON.parse(stdout);
    resolve((Array.isArray(j) ? j : j.positions ?? []).filter((p) => String(p.kind ?? p.Kind ?? '').toLowerCase() !== 'lease'));
  });
});
await check('payers leaves out a closing channel', async () => {
  const states = (await rawChannels()).map((p) => String(p.status ?? p.Status).toLowerCase());
  const closing = states.filter((s) => s !== 'open' && s !== 'closed').length;
  const open = states.filter((s) => s === 'open').length;
  assert(closing > 0, `control failed: no closing channel in the node's list [${states}]`);
  const shown = await payers();
  assert(shown === open, `payers ${shown}, open channels ${open}, states [${states}]`);
  const live = (await run(`nodes.sessions ${n.id}`)).json;
  assert(Array.isArray(live) && live.length === 0, `nodes.sessions: ${JSON.stringify(live).slice(0, 200)}`);
  return `payers ${shown}, open ${open}, closing ${closing} (the old count would say ${open + closing}); nodes.sessions empty`;
});

await check('nodes.withdraw: revenue reaches the wallet', async () => {
  const rev = await revenue();
  assert(rev > 0, 'no revenue to withdraw');
  await sleep(GAP);
  const w0 = (await run('wallet.refreshBalance')).json.balanceDVPN;
  const r = await run(`nodes.withdraw --nodeId ${n.id}`);
  assert(r.ok, r.error);
  await sleep(8_000);
  const w1 = (await run('wallet.refreshBalance')).json.balanceDVPN;
  assert((await revenue()) === 0, 'revenue left on the node');
  assert(Math.round((w1 - w0) * 1e6) >= rev, `wallet +${w1 - w0}, revenue was ${rev} base units`);
  return `revenue ${rev} -> 0, wallet +${Math.round((w1 - w0) * 1e6)} base units`;
});

cli.close();
fs.writeFileSync(path.join(process.env.RUNNER_TEMP, 'phase-changed-replies.log'), JSON.stringify({ results, replies }, null, 2));
process.exit(results.some((r) => r.status === 'FAIL') ? 1 : 0);
