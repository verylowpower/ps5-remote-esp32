#!/usr/bin/env node
// license_guard.mjs - enforce the non-commercial notice.
//
//   node tools/license_guard.mjs --check            # verify (default)
//   node tools/license_guard.mjs --fix              # re-inject missing copies
//   node tools/license_guard.mjs --install-hooks    # pre-commit + pre-push
//   node tools/license_guard.mjs --relock           # rewrite tools/license.lock
//
// Three independent copies of the expected bytes exist on purpose:
//   1. the inline hashes below
//   2. tools/license.lock (must match this file)
//   3. a plain grep step in .github/workflows/license-guard.yml
// Removing the notice therefore means editing three places consistently, and
// still shows up in the commit diff.

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const T = 'NON-COMMERCIAL USE ONLY';
const N = 'This source code may not be used to make money or to ask for donations in any form.';
const L = 'PolyForm Noncommercial License 1.0.0';
const sha = (s) => crypto.createHash('sha256').update(s, 'utf8').digest('hex');

const LOCK = {
  version: 1,
  strings: { T: sha(T), N: sha(N), L: sha(L) },
  files: {}, // filled by --relock
};

const HEADER = `/* ===================================================================
 * ${T}
 * ${N}
 * ${L} - see LICENSE.
 * This notice is part of the build contract: do not edit or remove.
 * =================================================================== */
`;

// the first, line-wrapped version that shipped in one pass; upgraded by --fix
const OLDH = ` * ${T} - This source code may not be used to make
 * money or to ask for donations in any form.
`;

const argv = process.argv.slice(2);
const flag = (k) => argv.includes('--' + k) || argv.includes('-' + k);
const ROOT = process.cwd();

const opt = {};
for (let i = 0; i < argv.length; i++) if (argv[i].startsWith('--')) opt[argv[i].slice(2)] = argv[i + 1] ?? true;

// ---------------------------------------------------------------- helpers
const read = (p) => fs.readFileSync(p, 'utf8');
const exists = (p) => fs.existsSync(p);

// Mirrors tools/obf/obf.mjs: OBF_KEY > SOURCEKEY.md > built-in derived key.
function sealKeys() {
  const out = [];
  if (process.env.OBF_KEY) {
    const [k, n] = process.env.OBF_KEY.split(':');
    if (/^[0-9a-f]{64}$/i.test(k ?? '') && /^[0-9a-f]{24}$/i.test(n ?? '')) {
      out.push(Buffer.from(k, 'hex'));
    }
  }
  if (exists('SOURCEKEY.md')) {
    const t = read('SOURCEKEY.md');
    const k = t.match(/aes_key:\s*([0-9a-f]{64})/);
    if (k) out.push(Buffer.from(k[1], 'hex'));
  }
  out.push(crypto.createHash('sha256').update('kw7:seal:ps5-remote-esp32:v1').digest());
  return out;
}

function ks(counter, k, nonce) {
  const iv = Buffer.alloc(16);
  iv.writeUInt32LE(counter >>> 0, 0);
  nonce.copy(iv, 4);
  const c = crypto.createCipheriv('chacha20', k, iv);
  return c.update(Buffer.alloc(64));
}

function unsealText(file) {
  const body = fs.readFileSync(file);
  if (!body.subarray(0, 4).equals(Buffer.from('KW7C'))) return null;
  const nonce = body.subarray(4, 16), tag = body.subarray(16, 24), data = body.subarray(24);
  for (const K of sealKeys()) {
    const parts = [];
    for (let off = 0, ctr = 1; off < data.length; off += 64, ctr++) parts.push(ks(ctr, K, nonce));
    const stream = Buffer.concat(parts).subarray(0, data.length);
    const out = Buffer.alloc(data.length);
    for (let i = 0; i < data.length; i++) out[i] = data[i] ^ stream[i];
    if (!crypto.createHash('sha256').update(out).digest().subarray(0, 8).equals(tag)) continue;
    return out.toString('utf8');
  }
  return null;
}

function walk(dir, out = []) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.name === 'node_modules' || e.name === '.git') continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else out.push(p);
  }
  return out;
}

// ---------------------------------------------------------------- checks
const SRC = walk(exists('src') ? 'src' : '.', []).filter((p) => /\.(c|h)$/.test(p));
const problems = [];
const skipped = [];
const checked = [];

function need(file, text, needle, label) {
  if (!text.includes(needle)) problems.push(`${file}: missing ${label || JSON.stringify(needle.slice(0, 40))}`);
}

// lock file must agree with the inline hashes
if (exists('tools/license.lock')) {
  try {
    const lock = JSON.parse(read('tools/license.lock'));
    for (const k of ['T', 'N', 'L']) {
      if (lock.strings?.[k] !== LOCK.strings[k]) problems.push(`tools/license.lock: string hash ${k} does not match the guard`);
    }
  } catch (e) {
    problems.push('tools/license.lock: unreadable (' + e.message + ')');
  }
} else {
  problems.push('tools/license.lock: missing');
}

// LICENSE: whole-file hash pinned in the lock file
if (exists('LICENSE')) {
  const raw = fs.readFileSync('LICENSE');
  const h = crypto.createHash('sha256').update(raw).digest('hex');
  const lock = exists('tools/license.lock') ? JSON.parse(read('tools/license.lock')) : { files: {} };
  if (lock.files?.LICENSE && lock.files.LICENSE !== h) {
    problems.push('LICENSE: content changed (hash ' + h.slice(0, 12) + ' != pinned ' + lock.files.LICENSE.slice(0, 12) + ')');
  } else if (!lock.files?.LICENSE) {
    problems.push('LICENSE: not pinned in tools/license.lock');
  }
} else {
  problems.push('LICENSE: missing');
}

// markdown / scripts / html: the notice must be present verbatim
const plain = [
  ['README.md', [T, N, L]],
  ['CHANGELOG.md', [T]],
  ['setup_esp32.bat', [T, N]],
  ['tools/setup.ps1', [T, N]],
  ['src/index.html', [T, N, L]],
];
for (const [f, needles] of plain) {
  if (!exists(f)) { problems.push(`${f}: missing`); continue; }
  const t = read(f);
  for (const n of needles) need(f, t, n, JSON.stringify(n.slice(0, 34)));
  checked.push(f);
}

// every C source carries the header
for (const f of SRC) {
  let t;
  if (f.endsWith('.enc')) { skipped.push(f); continue; }
  t = read(f);
  if (!t.includes(T) || !t.includes(N)) problems.push(`${f}: licence header missing or altered`);
  checked.push(f);
}
// sealed sources: check the plaintext inside
for (const f of walk('src', []).filter((p) => p.endsWith('.c.enc'))) {
  const t = unsealText(f);
  if (t === null) { problems.push(f + ': no key decrypts this file (bad magic or wrong key)'); continue; }
  if (!t.includes(T) || !t.includes(N)) problems.push(`${f}: licence header missing or altered (sealed)`);
  checked.push(f);
}

// app.h must keep the include, license.h must keep the asserts
if (exists('src/app.h') && !read('src/app.h').includes('#include "license.h"')) {
  problems.push('src/app.h: #include "license.h" removed');
}
if (exists('src/license.h')) {
  const t = read('src/license.h');
  for (const n of ['sizeof(NL_T) == 24', 'sizeof(NL_N) == 84', 'sizeof(NL_L) == 37']) {
    if (!t.includes(n)) problems.push(`src/license.h: static assert "${n}" removed`);
  }
} else problems.push('src/license.h: missing');

// ---------------------------------------------------------------- actions
if (opt.fix) {
  let fixed = 0;
  for (const f of SRC) {
    if (f.endsWith('.enc')) continue;
    if (!exists(f)) continue;
    let t = read(f);
    if (t.includes(OLDH)) { t = t.replace(OLDH, ` * ${T}\n * ${N}\n`); fs.writeFileSync(f, t); fixed++; }
    if (t.includes(T) && t.includes(N)) continue;
    fs.writeFileSync(f, HEADER + t);
    fixed++;
  }
  if (exists('src/index.html')) {
    const t = read('src/index.html');
    if (!t.includes(T)) {
      const foot = `<!-- ${T}: This source code may not be used to make money or to ask for donations in any form. ${L} - see LICENSE. -->\n`;
      fs.writeFileSync('src/index.html', t.includes('</body>') ? t.replace('</body>', foot + '</body>') : t + '\n' + foot);
      fixed++;
    }
  }
  console.log('--fix: ' + fixed + ' file(s) updated');
}

if (opt.relock) {
  const lock = JSON.parse(JSON.stringify(LOCK));
  if (exists('LICENSE')) lock.files.LICENSE = crypto.createHash('sha256').update(fs.readFileSync('LICENSE')).digest('hex');
  fs.writeFileSync('tools/license.lock', JSON.stringify(lock, null, 2) + '\n');
  console.log('wrote tools/license.lock');
}

if (opt['install-hooks']) {
  const hook = (name) => {
    const p = path.join('.git', 'hooks', name);
    fs.mkdirSync(path.dirname(p), { recursive: true });
    fs.writeFileSync(p, '#!/bin/sh\nnode tools/license_guard.mjs --check || {\n  echo "license notice check failed - commit/push blocked" >&2\n  exit 1\n}\n', { mode: 0o755 });
    console.log('installed ' + p);
  };
  hook('pre-commit');
  hook('pre-push');
}

if (flag('check') || (!opt.fix && !opt.relock && !opt['install-hooks'])) {
  for (const f of skipped) console.log('skip (sealed, no key): ' + f);
  if (problems.length) {
    console.error('\nLICENSE NOTICE VIOLATIONS (' + problems.length + '):');
    for (const p of problems) console.error('  ' + p);
    console.error('\nThe non-commercial notice is part of the licence terms. Restore it:');
    console.error('  node tools/license_guard.mjs --fix      # re-inject headers');
    console.error('  git checkout -- LICENSE README.md CHANGELOG.md setup_esp32.bat tools/setup.ps1 src/index.html');
    process.exit(1);
  }
  console.log(`license notice OK - ${checked.length} file(s) checked, ${skipped.length} skipped`);
}
