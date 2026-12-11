#!/usr/bin/env node
// Generates the shared test vectors for the relay (HomeLabber) and InboxCore.
// The functions below ARE the reference for docs/GATEWAY-API.md. Both codebases must reproduce the output byte for byte.
//   node tools/vectors/make-vectors.mjs          write the files
//   node tools/vectors/make-vectors.mjs --check  exit 1 if the files on disk differ
import { createCipheriv, createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const OUT = join(dirname(fileURLToPath(import.meta.url)), '..', '..', 'Packages', 'InboxCore', 'Tests', 'Vectors');
const b64u = (buf) => Buffer.from(buf).toString('base64url');
const sha256hex = (s) => createHash('sha256').update(s, 'utf8').digest('hex');

// ---- identifiers (GATEWAY-API.md section 3) ----
export const logicalId = (ev) => ev.sequence_id || ev.id;
export const notificationId = (deviceId, origin, topic, logical) =>
  sha256hex([deviceId, origin, topic, logical].join('\n')).slice(0, 32);
export const threadId = (origin, topic) => sha256hex([origin, topic].join('\n')).slice(0, 16);

// ---- planner (section 5) ----
export const DEFAULT_RULES = {
  '1': { level: 'passive', sound: null },
  '2': { level: 'passive', sound: null },
  '3': { level: 'active', sound: 'default' },
  '4': { level: 'timeSensitive', sound: 'default' },
  '5': { level: 'timeSensitive', sound: 'urgent' },
};
export const DEFAULT_PLAN_CONFIG = { lateAfterSec: 900, skipAfterSec: 43200, maxExpirySec: 86400 };
const SOUND_OK = /^[A-Za-z0-9._-]{1,64}$/;

export function plan({ event, rules, permissions, now, config }) {
  const cfg = { ...DEFAULT_PLAN_CONFIG, ...(config || {}) };
  if (!permissions.alerts) return { decision: 'hold', reason: 'disabled' };
  const nowSec = Math.floor(now / 1000);
  if (event.expires != null && event.expires <= nowSec) return { decision: 'hold', reason: 'expired' };
  const age = nowSec - event.time;
  if (age > cfg.skipAfterSec) return { decision: 'hold', reason: 'stale' };
  const t = rules?.topics?.[event.topic];
  if (t && t.muteUntil != null && t.muteUntil > nowSec) return { decision: 'hold', reason: 'muted' };
  const p = Number.isInteger(event.priority) && event.priority >= 1 && event.priority <= 5 ? event.priority : 3;
  const entry = t?.priorities?.[String(p)] ?? rules?.defaults?.[String(p)] ?? DEFAULT_RULES[String(p)];
  let level = entry.level;
  if (level === 'none') return { decision: 'hold', reason: 'rule' };
  if (level === 'critical' && !(permissions.criticalEntitlement && permissions.critical)) level = 'timeSensitive';
  if (level === 'timeSensitive' && !permissions.timeSensitive) level = 'active';
  let sound = entry.sound ?? null;
  if (sound !== null && !SOUND_OK.test(sound)) sound = 'default';
  const late = age > cfg.lateAfterSec;
  if (late) { level = 'passive'; sound = null; }
  if (level === 'passive') sound = null;
  const exp = Math.min(event.expires ?? Infinity, nowSec + cfg.maxExpirySec);
  return { decision: 'push', level, sound, late, expires: exp };
}

// ---- plaintext (section 4) ----
const PT_ORDER = ['e', 't', 'l', 'ts', 'ti', 'm', 'p', 'tg', 'cl', 'ic', 'ct', 'ac', 'at', 'x', 'lv', 'la', 'tr', 'ev', 'tl'];
const kindOf = (ev) => (ev.event === 'message_delete' ? 'delete' : ev.event === 'message_clear' ? 'clear' : 'message');
export function buildPlaintext(ev, { level, late, tr, expires, tail }) {
  const kind = kindOf(ev);
  const o = {
    e: ev.id, t: ev.topic, l: logicalId(ev), ts: ev.time,
    ti: ev.title || undefined, m: ev.message || undefined,
    p: Number.isInteger(ev.priority) ? ev.priority : 3,
    tg: ev.tags?.length ? ev.tags : undefined,
    cl: ev.click || undefined, ic: ev.icon || undefined, ct: ev.content_type || undefined,
    ac: ev.actions?.length ? ev.actions : undefined,
    at: ev.attachment ? pick(ev.attachment, ['name', 'type', 'size', 'expires', 'url']) : undefined,
    x: expires, lv: level, la: late ? true : undefined, tr: tr ? true : undefined,
    ev: kind === 'message' ? undefined : kind, tl: tail?.length ? tail : undefined,
  };
  return o;
}
const pick = (o, keys) => Object.fromEntries(keys.filter((k) => o[k] !== undefined).map((k) => [k, o[k]]));
export const serializePlaintext = (o) => {
  const ordered = {};
  for (const k of PT_ORDER) if (o[k] !== undefined) ordered[k] = o[k];
  return JSON.stringify(ordered);
};

// ---- seal (section 4) ----
const LEVEL_APS = { passive: 'passive', active: 'active', timeSensitive: 'time-sensitive', critical: 'critical' };
const RELEVANCE = { passive: 0, active: 0.5, timeSensitive: 1, critical: 1 };
export const MAX_BODY = 4000;
export const aadFor = (deviceId, s, k) => `1|${deviceId}|${s}|${k}`;

export function sealBytes(key, nonce, deviceId, s, k, plaintext) {
  const c = createCipheriv('aes-256-gcm', key, nonce);
  c.setAAD(Buffer.from(aadFor(deviceId, s, k), 'utf8'));
  const ct = Buffer.concat([c.update(plaintext, 'utf8'), c.final()]);
  return { n: b64u(nonce), c: b64u(Buffer.concat([ct, c.getAuthTag()])) };
}
export function aps({ kind, level, sound, thread }) {
  if (kind !== 'message') return { 'content-available': 1 };
  const a = {
    alert: { body: 'New notification' }, 'mutable-content': 1,
    'interruption-level': LEVEL_APS[level], 'relevance-score': RELEVANCE[level], 'thread-id': thread,
  };
  if (sound) a.sound = level === 'critical' ? { critical: 1, name: sound, volume: 1 } : sound;
  return a;
}
const cut = (str, n) => Array.from(str).slice(0, n).join('');
// Returns { body, plaintext, truncated }. Shortens in a fixed order until the serialized body fits MAX_BODY.
export function sealPush({ key, nonce, deviceId, s, k, pt, apsIn }) {
  const o = { ...pt };
  let truncated = !!o.tr;
  const build = () => {
    const sealed = sealBytes(key, nonce, deviceId, s, k, serializePlaintext(o));
    return JSON.stringify({ aps: aps(apsIn), v: 1, s, k, ...sealed });
  };
  let body = build();
  const size = () => Buffer.byteLength(body, 'utf8');
  const bump = () => { truncated = true; o.tr = true; };
  while (size() > MAX_BODY) {
    const over = size() - MAX_BODY;
    if (o.tl) { delete o.tl; }
    else if (o.m) { bump(); const cp = Array.from(o.m).length; const next = cp - (Math.ceil((over * 3) / 4) + 1); if (next > 0) o.m = cut(o.m, next); else delete o.m; }
    else if (o.ac) { bump(); delete o.ac; }
    else if (o.cl || o.ic) { bump(); delete o.cl; delete o.ic; }
    else if (o.ti && Array.from(o.ti).length > 100) { bump(); o.ti = cut(o.ti, 100); }
    else throw new Error('cannot fit');
    body = build();
  }
  return { body, plaintext: serializePlaintext(o), truncated, bytes: size() };
}

// ---- vector data ----
const KEY = Buffer.from(Array.from({ length: 32 }, (_, i) => (i * 7 + 3) & 255));
const NONCE = (i) => Buffer.from(Array.from({ length: 12 }, (_, j) => (i * 16 + j + 1) & 255));
const ORIGIN = 'https://ntfy.example.net';
const DEVICE = '3F2504E0-4F89-41D3-9A0C-0305E82C3301';
const KEYID = 'k1';

const sealCases = [];
function addSeal(name, ev, planInput, s, nonceIdx, extra = {}) {
  const d = { ...plan(planInput) };
  const kind = kindOf(ev);
  // delete and clear are never planned: level passive, no sound, expiry = received time + 24 h.
  const level = kind === 'message' ? (d.level ?? 'passive') : 'passive';
  if (kind !== 'message') { d.level = 'passive'; d.sound = null; d.late = false; }
  const pt = buildPlaintext(ev, { level, late: d.late, expires: d.expires, ...extra });
  const thread = threadId(ORIGIN, ev.topic);
  const apsIn = { kind, level, sound: d.sound, thread };
  const r = sealPush({ key: KEY, nonce: NONCE(nonceIdx), deviceId: DEVICE, s, k: KEYID, pt, apsIn });
  const sealed = JSON.parse(r.body);
  sealCases.push({
    name, origin: ORIGIN, deviceId: DEVICE, seq: s, keyId: KEYID,
    key: b64u(KEY), nonce: b64u(NONCE(nonceIdx)),
    event: ev, plan: planInput, decision: d,
    aps: apsIn,
    expect: {
      notificationId: notificationId(DEVICE, ORIGIN, ev.topic, logicalId(ev)), threadId: thread,
      aad: aadFor(DEVICE, s, KEYID),
      plaintext: r.plaintext, truncated: r.truncated, n: sealed.n, c: sealed.c, body: r.body, bodyBytes: r.bytes,
    },
  });
}
const NOW = 1_800_000_000_000;
const nowSec = NOW / 1000;
const PERMS = { alerts: true, timeSensitive: true, criticalEntitlement: false, critical: false };
const base = (ev) => ({ event: { ...ev, priority: ev.priority }, rules: { version: 1, defaults: {}, topics: {} }, permissions: PERMS, now: NOW });

addSeal('time-sensitive message with tags, actions and attachment', {
  id: 'abc123XYZ789', event: 'message', topic: 'media', time: nowSec - 2, priority: 4, title: 'Plex', message: 'Server restarted',
  tags: ['warning', 'tv'], click: 'https://plex.example.net/', icon: 'https://ntfy.example.net/icon.png', content_type: 'text/markdown',
  actions: [{ id: 'a1', action: 'view', label: 'Open', url: 'https://plex.example.net/', clear: false }],
  attachment: { name: 'log.txt', type: 'text/plain', size: 1234, expires: nowSec + 10800, url: 'https://ntfy.example.net/file/abc.txt' },
  expires: nowSec + 43200,
}, base({ topic: 'media', time: nowSec - 2, priority: 4, expires: nowSec + 43200 }), 1042, 1);

addSeal('passive late message with unicode', {
  id: 'uni000000001', event: 'message', topic: 'backup', time: nowSec - 1200, priority: 3, sequence_id: 'nightly',
  title: 'Sauvegarde ✅', message: 'Terminé 日本語 😀 — 3 Go', expires: nowSec + 600,
}, base({ topic: 'backup', time: nowSec - 1200, priority: 3, expires: nowSec + 600 }), 7, 2);

addSeal('critical clamped to time-sensitive without entitlement', {
  id: 'crit00000001', event: 'message', topic: 'alerts', time: nowSec - 1, priority: 5, message: 'Disk failing',
}, { ...base({ topic: 'alerts', time: nowSec - 1, priority: 5 }), rules: { version: 1, defaults: { '5': { level: 'critical', sound: 'urgent' } }, topics: {} } }, 9, 3);

addSeal('critical allowed', {
  id: 'crit00000002', event: 'message', topic: 'alerts', time: nowSec - 1, priority: 5, message: 'Fire',
}, { ...base({ topic: 'alerts', time: nowSec - 1, priority: 5 }), permissions: { ...PERMS, criticalEntitlement: true, critical: true }, rules: { version: 1, defaults: { '5': { level: 'critical', sound: 'urgent' } }, topics: {} } }, 10, 4);

addSeal('oversized message is shortened and flagged', {
  id: 'big000000001', event: 'message', topic: 'logs', time: nowSec - 1, priority: 3, title: 'Long',
  message: Array.from({ length: 1500 }, (_, i) => `日本語${i} `).join(''),
}, base({ topic: 'logs', time: nowSec - 1, priority: 3 }), 100, 5);

addSeal('oversized ASCII message with actions', {
  id: 'big000000002', event: 'message', topic: 'logs', time: nowSec - 1, priority: 4, message: 'x'.repeat(9000),
  actions: [{ id: 'b1', action: 'http', label: 'Restart', url: 'https://x.example.net/restart', method: 'POST', clear: true }],
}, base({ topic: 'logs', time: nowSec - 1, priority: 4 }), 101, 6);

addSeal('delete event is a background push', {
  id: 'del000000001', event: 'message_delete', topic: 'media', time: nowSec - 1, sequence_id: 'job-1',
}, base({ topic: 'media', time: nowSec - 1, priority: 3 }), 12, 7);

addSeal('clear event is a background push', {
  id: 'clr000000001', event: 'message_clear', topic: 'media', time: nowSec - 1, sequence_id: 'job-1',
}, base({ topic: 'media', time: nowSec - 1, priority: 3 }), 13, 8);

// planner cases
const planCases = [];
function addPlan(name, input) { planCases.push({ name, input, expect: plan(input) }); }
const ev = (o) => ({ topic: 'media', time: nowSec - 5, priority: 3, ...o });
const R = (o = {}) => ({ version: 1, defaults: {}, topics: {}, ...o });
for (const p of [1, 2, 3, 4, 5]) addPlan(`default rule for priority ${p}`, { event: ev({ priority: p }), rules: R(), permissions: PERMS, now: NOW });
addPlan('missing priority is 3', { event: ev({ priority: undefined }), rules: R(), permissions: PERMS, now: NOW });
addPlan('out of range priority is 3', { event: ev({ priority: 9 }), rules: R(), permissions: PERMS, now: NOW });
addPlan('phone-wide default overrides built-in', { event: ev({ priority: 3 }), rules: R({ defaults: { '3': { level: 'passive', sound: null } } }), permissions: PERMS, now: NOW });
addPlan('channel override beats phone default', { event: ev({ priority: 2 }), rules: R({ topics: { media: { priorities: { '2': { level: 'active', sound: 'chime' } } } } }), permissions: PERMS, now: NOW });
addPlan('channel override only for its own channel', { event: ev({ topic: 'other', priority: 2 }), rules: R({ topics: { media: { priorities: { '2': { level: 'active', sound: 'chime' } } } } }), permissions: PERMS, now: NOW });
addPlan('level none is held', { event: ev({ priority: 1 }), rules: R({ defaults: { '1': { level: 'none', sound: null } } }), permissions: PERMS, now: NOW });
addPlan('muted channel is held', { event: ev({ priority: 5 }), rules: R({ topics: { media: { muteUntil: nowSec + 60 } } }), permissions: PERMS, now: NOW });
addPlan('mute in the past does nothing', { event: ev({ priority: 5 }), rules: R({ topics: { media: { muteUntil: nowSec - 1 } } }), permissions: PERMS, now: NOW });
addPlan('mute ends exactly now does nothing', { event: ev({ priority: 5 }), rules: R({ topics: { media: { muteUntil: nowSec } } }), permissions: PERMS, now: NOW });
addPlan('time-sensitive off clamps to active', { event: ev({ priority: 5 }), rules: R(), permissions: { ...PERMS, timeSensitive: false }, now: NOW });
addPlan('critical without entitlement clamps to time-sensitive', { event: ev({ priority: 5 }), rules: R({ defaults: { '5': { level: 'critical', sound: 'urgent' } } }), permissions: PERMS, now: NOW });
addPlan('critical with entitlement but no permission clamps down', { event: ev({ priority: 5 }), rules: R({ defaults: { '5': { level: 'critical', sound: 'urgent' } } }), permissions: { ...PERMS, criticalEntitlement: true, critical: false }, now: NOW });
addPlan('critical with entitlement and permission', { event: ev({ priority: 5 }), rules: R({ defaults: { '5': { level: 'critical', sound: 'urgent' } } }), permissions: { ...PERMS, criticalEntitlement: true, critical: true }, now: NOW });
addPlan('critical clamps through to active', { event: ev({ priority: 5 }), rules: R({ defaults: { '5': { level: 'critical', sound: 'urgent' } } }), permissions: { ...PERMS, timeSensitive: false }, now: NOW });
addPlan('alerts switched off holds everything', { event: ev({ priority: 5 }), rules: R(), permissions: { ...PERMS, alerts: false }, now: NOW });
addPlan('exactly 15 minutes old is not late', { event: ev({ time: nowSec - 900, priority: 5 }), rules: R(), permissions: PERMS, now: NOW });
addPlan('15 minutes and 1 second is late', { event: ev({ time: nowSec - 901, priority: 5 }), rules: R(), permissions: PERMS, now: NOW });
addPlan('late event with level none stays held', { event: ev({ time: nowSec - 901, priority: 1 }), rules: R({ defaults: { '1': { level: 'none', sound: null } } }), permissions: PERMS, now: NOW });
addPlan('exactly 12 hours old is late, not stale', { event: ev({ time: nowSec - 43200, priority: 5 }), rules: R(), permissions: PERMS, now: NOW });
addPlan('12 hours and 1 second is stale', { event: ev({ time: nowSec - 43201, priority: 5 }), rules: R(), permissions: PERMS, now: NOW });
addPlan('event already expired is held', { event: ev({ priority: 5, expires: nowSec }), rules: R(), permissions: PERMS, now: NOW });
addPlan('ntfy expiry shorter than 24 h wins', { event: ev({ priority: 5, expires: nowSec + 600 }), rules: R(), permissions: PERMS, now: NOW });
addPlan('ntfy expiry longer than 24 h is capped', { event: ev({ priority: 5, expires: nowSec + 7 * 86400 }), rules: R(), permissions: PERMS, now: NOW });
addPlan('unsafe sound name falls back to default', { event: ev({ priority: 3 }), rules: R({ defaults: { '3': { level: 'active', sound: '../etc' } } }), permissions: PERMS, now: NOW });
addPlan('passive never carries a sound', { event: ev({ priority: 3 }), rules: R({ defaults: { '3': { level: 'passive', sound: 'chime' } } }), permissions: PERMS, now: NOW });
addPlan('custom config: late after 60 s', { event: ev({ time: nowSec - 61, priority: 5 }), rules: R(), permissions: PERMS, now: NOW, config: { lateAfterSec: 60 } });

// identifier cases
const idCases = [];
const addId = (name, deviceId, origin, e) => idCases.push({
  name, deviceId, origin, topic: e.topic, event: e, logicalId: logicalId(e),
  notificationId: notificationId(deviceId, origin, e.topic, logicalId(e)), threadId: threadId(origin, e.topic),
});
addId('plain event id', DEVICE, ORIGIN, { id: 'abc123XYZ789', topic: 'media' });
addId('sequence id wins', DEVICE, ORIGIN, { id: 'abc123XYZ789', topic: 'media', sequence_id: 'job-1' });
addId('same sequence id on another topic', DEVICE, ORIGIN, { id: 'zzz', topic: 'backup', sequence_id: 'job-1' });
addId('same sequence id on a third topic', DEVICE, ORIGIN, { id: 'yyy', topic: 'backups', sequence_id: 'job-1' });
addId('another device', '99999999-4F89-41D3-9A0C-0305E82C3301', ORIGIN, { id: 'abc123XYZ789', topic: 'media', sequence_id: 'job-1' });
addId('another origin', DEVICE, 'https://ntfy.other.example:8443', { id: 'abc123XYZ789', topic: 'media', sequence_id: 'job-1' });
addId('field boundary is unambiguous (a|bc)', DEVICE, ORIGIN, { id: 'x', topic: 'a', sequence_id: 'bc' });
addId('field boundary is unambiguous (ab|c)', DEVICE, ORIGIN, { id: 'x', topic: 'ab', sequence_id: 'c' });
addId('unicode sequence id', DEVICE, ORIGIN, { id: 'x', topic: 'media', sequence_id: 'épisode-日本' });

const files = {
  'seal.json': { note: 'Generated by tools/vectors/make-vectors.mjs. Do not edit.', version: 1, cases: sealCases },
  'planner.json': { note: 'Generated by tools/vectors/make-vectors.mjs. Do not edit.', version: 1, defaultConfig: DEFAULT_PLAN_CONFIG, cases: planCases },
  'ids.json': { note: 'Generated by tools/vectors/make-vectors.mjs. Do not edit.', version: 1, cases: idCases },
};

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const check = process.argv.includes('--check');
  let drift = false;
  mkdirSync(OUT, { recursive: true });
  for (const [name, data] of Object.entries(files)) {
    const text = JSON.stringify(data, null, 2) + '\n';
    const path = join(OUT, name);
    if (check) {
      if (!existsSync(path) || readFileSync(path, 'utf8') !== text) { console.error(`drift: ${name}`); drift = true; }
    } else writeFileSync(path, text);
  }
  if (drift) process.exit(1);
  console.log(check ? 'vectors up to date' : `wrote ${Object.keys(files).length} vector files to ${OUT}`);
}
