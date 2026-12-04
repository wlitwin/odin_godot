// Assert receipts from the real Godot scene, including predicted node visibility.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

function row(path, prefix) {
  const lines = readFileSync(path, 'utf8').split('\n').filter(line => line.startsWith(prefix + ' '));
  assert.equal(lines.length, 1, `${path}: ${prefix}`);
  return Object.fromEntries([...lines[0].matchAll(/(\w+)=(\d+)/g)].map(([, k, v]) => [k, Number(v)]));
}

const [phase, server, watcher, attacker] = process.argv.slice(2);
const [truth, remote, local] = [server, watcher, attacker].map(path => row(path, 'RQ_RESULT'));
for (const key of ['shots', 'hits', 'lobs', 'lands', 'buys', 'invalid']) {
  assert.equal(truth[key], remote[key], `${phase}: observer ${key}`);
  assert.equal(truth[key], local[key], `${phase}: attacker ${key}`);
}
// The attacker's first shots fire one to five seconds after it joins, while its
// input lead and presented view are still settling. At this 240 ms RTT a settled
// shot is judged 27 ticks back, three under the 30-tick rewind limit, so on a
// loaded machine those first views can be refused (Expired) or not yet presented
// (Unavailable). Every later shot must be judged at the attacker's view.
const COLD_START_SHOTS = 3;
const shots = readFileSync(server, 'utf8').split('\n').filter(line => line.startsWith('RQ_SHOT seat='))
  .map(line => line.match(/ status=(\w+)/)[1]);
const judged = phase === 'live' ? 'Live' : 'Historical';
assert.deepEqual(shots.slice(COLD_START_SHOTS).filter(status => status !== judged), [],
  `${phase}: invalid historical query after the first ${COLD_START_SHOTS} shots`);
assert.equal(truth.invalid, shots.filter(status => status !== judged && status !== 'Live').length,
  `${phase}: invalid historical query count`);
if (phase === 'lobs') {
  const metrics = row(attacker, 'RQ_METRICS');
  assert.equal(truth.buys, 2);
  assert.ok(truth.lobs >= 8);
  assert.equal(truth.lobs, truth.lands);
  assert.equal(local.predicted_lobs, truth.lobs);
  assert.equal(metrics.visible_lobs, truth.lobs);
  assert.equal(metrics.throw_cues, truth.lobs);
  assert.ok(metrics.throw_cue_max_ms < 120, JSON.stringify(metrics)); // muzzle responds before one injected network leg
} else {
  assert.ok(truth.shots >= 15);
  assert.equal(local.local, truth.shots, `${phase}: local shot effects`);
  assert.equal(remote.watched, truth.shots, `${phase}: watched shot effects`);
  assert.equal(local.watched, 0);
  assert.equal(remote.local, 0);
}
console.log(`REPLAY_QUICKDRAW_PHASE_OK phase=${phase}`);
