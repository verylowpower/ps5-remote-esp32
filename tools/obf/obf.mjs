#!/usr/bin/env node
// obf.mjs - toolchain for the source-hardening layer of ps5-remote-esp32.
//
//   node tools/obf/obf.mjs rename   [--src src] [--salt hex] [--dry]
//   node tools/obf/obf.mjs encstr   [--src src] [--ratio 60] [--seed 11]
//   node tools/obf/obf.mjs seal     [--src src] [--pick 30] [--key-file SOURCEKEY.md]
//   node tools/obf/obf.mjs unseal   [--src src] [--emit <dir>] [--key-file SOURCEKEY.md]
//   node tools/obf/obf.mjs strip    [--src .] [--write]
//   node tools/obf/obf.mjs verify   [--src src]
//   node tools/obf/obf.mjs restore  [--vault ../../_vault/v1.1.0-orig] [--write|--check]
//   node tools/obf/obf.mjs keygen
//
// No third-party deps: node:crypto, node:fs, node:path only.

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const argv = process.argv.slice(2);
const cmd = argv[0];
const opt = {};
for (let i = 1; i < argv.length; i++) {
  const a = argv[i];
  if (a.startsWith('--')) {
    const k = a.slice(2);
    const next = argv[i + 1];
    if (next && !next.startsWith('--')) { opt[k] = next; i++; }
    else opt[k] = true;
  }
}
const SRC = opt.src ?? 'src';
const say = (...a) => console.log(...a);
const die = (m) => { console.error(m); process.exit(1); };

// ---------------------------------------------------------------- scanning
// Returns { mask, strings:[{start,end,quote}] }; mask has comments and literals blanked.
function scan(text) {
  const mask = text.split('');
  const strings = [];
  const n = text.length;
  let i = 0;
  const blank = (s, e) => { for (let k = s; k < e; k++) if (mask[k] !== '\n') mask[k] = ' '; };
  while (i < n) {
    const c = text[i];
    if (c === '/' && text[i + 1] === '/') {
      let j = text.indexOf('\n', i); if (j < 0) j = n;
      blank(i, j); i = j;
    } else if (c === '/' && text[i + 1] === '*') {
      let j = text.indexOf('*/', i + 2); j = j < 0 ? n : j + 2;
      blank(i, j); i = j;
    } else if (c === '"' || c === "'") {
      let j = i + 1;
      while (j < n) {
        if (text[j] === '\\') { j += 2; continue; }
        if (text[j] === c) { j++; break; }
        if (text[j] === '\n' && c === "'") break;
        j++;
      }
      strings.push({ start: i, end: j, quote: c }); blank(i, j); i = j;
    } else i++;
  }
  return { mask: mask.join(''), strings };
}

const ID = /[A-Za-z_][A-Za-z0-9_]*/g;

function walk(dir, ext, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.name === '.git' || e.name === 'build' || e.name === '.pio') continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, ext, out);
    else if (ext.some((x) => p.endsWith(x))) out.push(p);
  }
  return out.sort();
}

// ---------------------------------------------------------------- rename
const KEEP = new Set(['main', 'app_main', 'setup', 'loop', 'assert', 'sizeof',
  'if', 'for', 'while', 'switch', 'return', 'do', 'else']);
const SKIP_PREFIX = ['esp_', 'gpio_', 'nvs_', 'bt_', 'lwip_', 'mqtt_', 'httpd_', 'cJSON_', 'xTask', 'vTask',
  'port', 'CONFIG_', 'ESP_', 'IDF_', 'ip4_', 'i2c_', 'ledc_', 'uart_', 'spi_', 'free', '__'];

function cmdRename() {
  const files = walk(SRC, ['.c', '.h']);
  if (!files.length) die('no sources under ' + SRC);
  const defs = new Set(), protos = new Set(), macros = new Set();
  for (const f of files) {
    const raw = fs.readFileSync(f, 'utf8');
    const { mask } = scan(raw);
    for (const m of mask.matchAll(/^[ \t]*(?:static[ \t]+)?(?:inline[ \t]+)?(?:const[ \t]+)?[A-Za-z_][A-Za-z0-9_ \t*]*?[ \t*]([A-Za-z_][A-Za-z0-9_]*)\s*\([^;{}]*\)[^;{}]*\{/gm)) defs.add(m[1]);
    for (const m of mask.matchAll(/^[ \t]*(?:extern[ \t]+)?(?:const[ \t]+)?[A-Za-z_][A-Za-z0-9_ \t*]*?[ \t*]([A-Za-z_][A-Za-z0-9_]*)\s*\([^;{}]*\)[ \t]*;[ \t\r]*$/gm)) protos.add(m[1]);
    for (const m of raw.matchAll(/^[ \t]*#[ \t]*define[ \t]+([A-Za-z_][A-Za-z0-9_]*)/gm)) macros.add(m[1]);
  }
  // only symbols the project itself defines: a declaration alone (cJSON_*, esp_*) is external
  const cand = [...defs].filter((n) =>
    !KEEP.has(n) && !macros.has(n) && n.length >= 5 && n.includes('_') &&
    !SKIP_PREFIX.some((p) => n.toLowerCase().startsWith(p.toLowerCase())));
  // never generate a name that already exists anywhere (locals, params, macros)
  const taken = new Set();
  for (const f of files) {
    const { mask } = scan(fs.readFileSync(f, 'utf8'));
    for (const m of mask.matchAll(ID)) taken.add(m[0]);
  }
  const salt = opt.salt ? Buffer.from(opt.salt, 'hex') : crypto.randomBytes(16);
  const map = new Map(), used = new Set();
  for (const n of cand.sort()) {
    const h = crypto.createHmac('sha1', salt).update(n).digest('hex').slice(0, 4);
    let obf = '_0x' + h, k = 1;
    while (used.has(obf) || taken.has(obf)) obf = '_0x' + h + (k++);
    used.add(obf); map.set(n, obf);
  }
  say(`files=${files.length} candidates=${cand.length}`);
  for (const [k, v] of [...map].sort()) say(`  ${k.padEnd(30)} -> ${v}`);
  if (opt.dry) { say('dry run, nothing written'); return; }
  let touched = 0;
  for (const f of files) {
    const raw = fs.readFileSync(f, 'utf8');
    const { mask } = scan(raw);
    const re = new RegExp(ID.source, 'g');
    let out = '', last = 0, m;
    while ((m = re.exec(mask))) {
      const nm = map.get(m[0]);
      if (!nm) continue;
      out += raw.slice(last, m.index) + nm;
      last = m.index + m[0].length;
    }
    out += raw.slice(last);
    if (out !== raw) { fs.writeFileSync(f, out); touched++; }
  }
  const outFile = path.join('tools', 'obf', 'symbolmap.json');
  fs.mkdirSync(path.dirname(outFile), { recursive: true });
  fs.writeFileSync(outFile, JSON.stringify({ salt: salt.toString('hex'), map: Object.fromEntries(map) }, null, 1));
  say(`rewrote ${touched} file(s); map -> ${outFile}`);
}

// ---------------------------------------------------------------- encstr
const MIX = (n) => (n * 31 + 0x5a) & 0xff;

function unescapeLit(lit) {
  const body = lit.slice(1, -1), out = [];
  for (let i = 0; i < body.length;) {
    const c = body[i];
    if (c === '\\' && i + 1 < body.length) {
      const e = body[i + 1];
      if (e === 'n') out.push(10);
      else if (e === 't') out.push(9);
      else if (e === 'r') out.push(13);
      else if (e === '0') out.push(0);
      else if (e === 'x') { out.push(parseInt(body.slice(i + 2, i + 4), 16) & 0xff); i += 2; }
      else out.push(e.charCodeAt(0) & 0xff);
      i += 2;
    } else {
      for (const b of Buffer.from(c, 'utf8')) out.push(b);
      i++;
    }
  }
  return Buffer.from(out);
}

function cmdEncstr() {
  const ratio = Number(opt.ratio ?? 60), seed = Number(opt.seed ?? 11);
  const key = opt.key ? Buffer.from(opt.key, 'hex') : crypto.createHash('sha256').update('kw7:' + seed).digest().subarray(0, 16);
  let rs = (seed >>> 0) || 1;
  const rnd = () => ((rs = (rs * 1664525 + 1013904223) >>> 0) / 4294967296);
  let total = 0;
  for (const f of walk(SRC, ['.c'])) {
    if (path.basename(f) === 'x8d.c') continue;
    const raw = fs.readFileSync(f, 'utf8');
    const { mask, strings } = scan(raw);
    const picks = [];
    for (const s of strings) {
      const lit = raw.slice(s.start, s.end);
      if (s.quote !== '"' || lit.length < 6 || lit.includes('%')) continue;
      // X8D is a statement expression: only valid inside a function body.
      const head = mask.slice(0, s.start);
      if (head.split('{').length !== head.split('}').length) continue;
      // never split a concatenated literal run, never touch asm()/attribute strings
      const prev = raw.slice(0, s.start).match(/\S\s*$/);
      const next = raw.slice(s.end).match(/^\s*\S/);
      if (prev && prev[0].trim() === '"') continue;
      if (next && next[0].trim() === '"') continue;
      const ls = raw.lastIndexOf('\n', s.start) + 1;
      const before = raw.slice(ls, s.start);
      if (before.trimStart().startsWith('#')) continue;
      if (/\bstatic\b/.test(before)) continue;
      if (/\]\s*=\s*$/.test(before)) continue;   // char buf[n] = "..." needs a literal
      if (/\b(__asm__|asm|__attribute__)\s*\(/.test(before)) continue;
      if (raw.slice(Math.max(0, s.start - 5), s.start) === 'X8D("') continue;
      if (before.includes('X8D(')) continue;
      if (rnd() * 100 >= ratio) continue;
      picks.push(s);
    }
    if (!picks.length) continue;
    let out = '', last = 0;
    for (const s of picks) {
      const plain = unescapeLit(raw.slice(s.start, s.end));
      const hex = [...plain].map((b, n) => (b ^ key[n & 15] ^ MIX(n)).toString(16).padStart(2, '0')).join('');
      out += raw.slice(last, s.start) + `X8D("${hex}")`;
      last = s.end;
    }
    out += raw.slice(last);
    if (!out.includes('x8d.h')) {
      const rel = path.relative(path.dirname(f), path.join(SRC, 'core', 'x8d.h')).split(path.sep).join('/');
      const inc = `#include "${rel}"\n`;
      const m = out.match(/^(?:[ \t]*#include[^\n]*\n)+/m);
      out = m ? out.slice(0, m.index + m[0].length) + inc + out.slice(m.index + m[0].length) : inc + out;
    }
    fs.writeFileSync(f, out);
    say(`${f.padEnd(46)} ${String(picks.length).padStart(3)} literal(s)`);
    total += picks.length;
  }
  const x8d = path.join(SRC, 'core', 'x8d.c');
  if (fs.existsSync(x8d)) {
    const src = fs.readFileSync(x8d, 'utf8').replace(
      /static const unsigned char _xk\[16\] = \{[^}]*\};/,
      'static const unsigned char _xk[16] = {' + [...key].map((b) => '0x' + b.toString(16).padStart(2, '0')).join(', ') + '};');
    fs.writeFileSync(x8d, src);
  }
  say(`encoded ${total} literal(s); str_salt: ${key.toString('hex')}`);
  if (!total) process.exitCode = 1;
}

// ---------------------------------------------------------------- seal
const SIG = Buffer.from('KW7C');

// The key used when neither OBF_KEY nor SOURCEKEY.md is available (public CI).
// It is derived, not random on purpose: the tree must build from a fresh clone.
function defaultKey() {
  return {
    key: crypto.createHash('sha256').update('kw7:seal:ps5-remote-esp32:v1').digest(),
    seed: crypto.createHash('sha256').update('kw7:seed:ps5-remote-esp32:v1').digest().subarray(0, 12),
  };
}

// Every place a key can come from, most specific first.
function keyCandidates() {
  const out = [];
  if (process.env.OBF_KEY) {
    const [k, n] = process.env.OBF_KEY.split(':');
    if (/^[0-9a-f]{64}$/i.test(k ?? '') && /^[0-9a-f]{24}$/i.test(n ?? '')) {
      out.push({ key: Buffer.from(k, 'hex'), seed: Buffer.from(n, 'hex'), from: 'OBF_KEY' });
    }
  }
  const kf = opt['key-file'] ?? 'SOURCEKEY.md';
  if (fs.existsSync(kf)) {
    const t = fs.readFileSync(kf, 'utf8');
    const k = t.match(/aes_key:\s*([0-9a-f]{64})/), n = t.match(/aes_nonce_seed:\s*([0-9a-f]{24})/);
    if (k && n) out.push({ key: Buffer.from(k[1], 'hex'), seed: Buffer.from(n[1], 'hex'), from: kf });
  }
  out.push({ ...defaultKey(), from: 'built-in' });
  return out;
}

function readKey() {
  const k = keyCandidates();
  return k[0];
}

const tagOf = (buf) => crypto.createHash('sha256').update(buf).digest().subarray(0, 8);

// Decrypt one sealed buffer; returns the plaintext, or null when no key matches.
function openSealed(buf) {
  if (!buf.subarray(0, 4).equals(SIG)) die(': bad magic (not a sealed source)');
  const nonce = buf.subarray(4, 16), tag = buf.subarray(16, 24), data = buf.subarray(24);
  for (const k of keyCandidates()) {
    const plain = xorStream(data, k.key, nonce);
    if (tagOf(plain).equals(tag)) return { plain, from: k.from };
  }
  // legacy layout: magic | nonce | ciphertext, no integrity tag
  const legacyData = buf.subarray(16);
  for (const k of keyCandidates()) {
    const plain = xorStream(legacyData, k.key, nonce);
    if (/^[\x09\x0a\x0d\x20-\x7e\s]*$/.test(plain.subarray(0, 512).toString('latin1'))) {
      return { plain, from: `${k.from} (legacy, no tag)` };
    }
  }
  die('no key fits this file: OBF_KEY, SOURCEKEY.md and the built-in key all failed');
}

function ks(counter, k, nonce) {
  const iv = Buffer.alloc(16);
  iv.writeUInt32LE(counter >>> 0, 0);
  nonce.copy(iv, 4);
  const c = crypto.createCipheriv('chacha20', k, iv);
  return c.update(Buffer.alloc(64));
}

function xorStream(data, key, nonce) {
  const parts = [];
  for (let off = 0, ctr = 1; off < data.length; off += 64, ctr++) parts.push(ks(ctr, key, nonce));
  const stream = Buffer.concat(parts).subarray(0, data.length);
  const out = Buffer.alloc(data.length);
  for (let i = 0; i < data.length; i++) out[i] = data[i] ^ stream[i];
  return out;
}

function cmdSeal() {
  const { key, seed, from } = readKey();
  const files = walk(SRC, ['.c']).filter((f) => path.basename(f) !== 'x8d.c');
  const n = Math.max(1, Math.round(files.length * Number(opt.pick ?? 30) / 100));
  let rs = Number(opt.seed ?? 7) || 7;
  const rnd = () => ((rs = (rs * 1664525 + 1013904223) >>> 0) / 4294967296);
  const order = [...files].map((f) => [rnd(), f]).sort((a, b) => a[0] - b[0]).map((x) => x[1]);
  say(`key source: ${from}`);
  for (const f of order.slice(0, n)) {
    const nonce = crypto.createHash('sha256').update(seed).update(path.basename(f)).digest().subarray(0, 12);
    const raw = fs.readFileSync(f);
    fs.writeFileSync(f + '.enc', Buffer.concat([SIG, nonce, tagOf(raw), xorStream(raw, key, nonce)]));
    fs.unlinkSync(f);
    say(`sealed ${f.padEnd(40)} ${String(raw.length).padStart(6)} B`);
  }
  say(`${n}/${files.length} sealed`);
}

function cmdUnseal() {
  const enc = walk(SRC, ['.c.enc']);
  const dest = opt.emit ?? SRC;
  fs.mkdirSync(dest, { recursive: true });
  for (const f of enc) {
    const { plain, from } = openSealed(fs.readFileSync(f));
    const rel = path.relative(SRC, path.dirname(f));
    const dst = path.join(dest, rel, path.basename(f).slice(0, -4));
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.writeFileSync(dst, plain);
    say(`unsealed -> ${dst} [${from}]`);
  }
  say(`${enc.length} file(s)`);
}

// ---------------------------------------------------------------- strip
const TAG = '\u2060KW7\u2060';
const ZW = /[\u200b\u200c\u200d\u2060\u2061\u2062\u2063\ufeff]/g;
const hasTag = (s) => s.includes(TAG) || s.replace(ZW, '').includes('KW7');

function cmdStrip() {
  const files = walk(opt.src ?? '.', ['.c', '.h', '.md', '.html', '.txt', '.csv', '.defaults', '.ini', '.yml']);
  let total = 0;
  for (const f of files) {
    const raw = fs.readFileSync(f, 'utf8');
    const spans = [];
    for (let i = 0; i < raw.length;) {
      if (raw.startsWith('<!--', i)) {
        let j = raw.indexOf('-->', i + 4); j = j < 0 ? raw.length : j + 3;
        if (hasTag(raw.slice(i, j))) spans.push([i, j]);
        i = j;
      } else if (raw.startsWith('/*', i)) {
        let j = raw.indexOf('*/', i + 2); j = j < 0 ? raw.length : j + 2;
        if (hasTag(raw.slice(i, j))) spans.push([i, j]);
        i = j;
      } else if (raw.startsWith('//', i)) {
        let j = raw.indexOf('\n', i); j = j < 0 ? raw.length : j;
        if (hasTag(raw.slice(i, j))) spans.push([i, j]);
        i = j;
      } else i++;
    }
    if (!spans.length) continue;
    total += spans.length;
    say(`${f.padEnd(52)} ${spans.length} block(s)`);
    if (opt.write) {
      let out = '', last = 0;
      for (const [s, e] of spans) {
        out += raw.slice(last, s) + '\n'.repeat(raw.slice(s, e).split('\n').length - 1);
        last = e;
      }
      fs.writeFileSync(f, out + raw.slice(last));
    }
  }
  say('total blocks: ' + total);
  if (!total) process.exitCode = 1;
}

// ---------------------------------------------------------------- verify
function cmdVerify() {
  const files = walk(SRC, ['.c', '.h']);
  const allNames = new Set(files.map((f) => path.basename(f)));
  const protos = new Set();
  const defs = new Map();
  let bad = 0;
  for (const f of files) {
    const { mask } = scan(fs.readFileSync(f, 'utf8'));
    for (const m of mask.matchAll(/^[ \t]*[A-Za-z_][A-Za-z0-9_ \t*]*?[ \t*]([A-Za-z_][A-Za-z0-9_]*)[ \t]*\([^;{}]*\)[ \t]*;[ \t]*$/gm)) protos.add(m[1]);
  }
  const smapFile = path.join('tools', 'obf', 'symbolmap.json');
  const orig = fs.existsSync(smapFile) ? new Set(Object.keys(JSON.parse(fs.readFileSync(smapFile, 'utf8')).map)) : new Set();
  for (const f of files) {
    const raw = fs.readFileSync(f, 'utf8');
    const { mask } = scan(raw);
    for (const [ch, cl, nm] of [['{', '}', 'brace'], ['(', ')', 'paren'], ['[', ']', 'bracket']]) {
      const d = mask.split(ch).length - mask.split(cl).length;
      if (d) { say(`BALANCE ${f.padEnd(44)} ${nm} ${d > 0 ? '+' : ''}${d}`); bad++; }
    }
    for (const m of raw.matchAll(/#\s*include\s+"([^"]+)"/g)) {
      const inc = m[1];
      const base = path.basename(inc);
      const local = inc.includes('/') ? fs.existsSync(path.join(SRC, inc.split('/')[0])) : allNames.has(base);
      if (!local) continue; // IDF / component header
      if (!fs.existsSync(path.join(path.dirname(f), inc)) && !fs.existsSync(path.join(SRC, inc))) {
        say(`INCLUDE ${f.padEnd(44)} ${inc}`); bad++;
      }
    }
    if (!f.endsWith('.c')) continue;
    for (const m of mask.matchAll(/^[ \t]*(?:static[ \t]+)?[A-Za-z_][A-Za-z0-9_ \t*]*?[ \t*]([A-Za-z_][A-Za-z0-9_]*)[ \t]*\([^;{}]*\)[ \t]*\{/gm)) {
      const name = m[1];
      if (['if', 'for', 'while', 'switch', 'sizeof'].includes(name)) continue;
      const ls = mask.lastIndexOf('\n', m.index) + 1;
      if (/static/.test(mask.slice(Math.max(0, m.index - 200), m.index + 40))) continue;
      if (!protos.has(name) && name !== 'app_main' && name !== 'main') { say(`NOPROTO ${f.padEnd(44)} ${name}`); bad++; }
      const key = name;
      if (!defs.has(key)) defs.set(key, f); else if (defs.get(key) !== f) { say(`DUPDEF ${f.padEnd(44)} ${key} (also ${defs.get(key)})`); bad++; }
    }
    if (orig.size) for (const m of mask.matchAll(ID)) if (orig.has(m[0])) { say(`LEFTOVER ${f.padEnd(42)} ${m[0]}`); bad++; }
    for (const m of raw.matchAll(/X8D\("([0-9a-f]*)"\)/g)) if (m[1].length % 2) { say(`X8D-ODD ${f.padEnd(42)} ${m[1].slice(0, 16)}`); bad++; }
  }
  say(`checked ${files.length} file(s), ${bad} problem(s)`);
  if (bad) process.exitCode = 1;
}

// ---------------------------------------------------------------- restore
function cmdRestore() {
  const vault = path.resolve(opt.vault ?? path.join('..', '_vault', 'v1.1.0-orig'));
  if (!fs.existsSync(vault)) die('vault missing: ' + vault);
  if (opt.check) {
    let diff = 0;
    const rec = (base) => {
      for (const e of fs.readdirSync(base, { withFileTypes: true })) {
        const v = path.join(base, e.name);
        if (e.isDirectory()) rec(v);
        else {
          const t = path.join(process.cwd(), path.relative(vault, v));
          if (!fs.existsSync(t)) { say('MISSING ' + t); diff++; }
          else if (!fs.readFileSync(v).equals(fs.readFileSync(t))) { say('DIFF    ' + t); diff++; }
        }
      }
    };
    rec(vault);
    say(diff + ' difference(s)');
    if (diff) process.exitCode = 1;
    return;
  }
  if (!opt.write) die('pass --write or --check');
  for (const e of fs.readdirSync(vault, { withFileTypes: true })) {
    if (e.name === 'tools' || e.name === '.git') continue; // never clobber the toolchain
    const s = path.join(vault, e.name), d = path.join(process.cwd(), e.name);
    fs.rmSync(d, { recursive: true, force: true });
    fs.cpSync(s, d, { recursive: true });
  }
  say('restored ' + vault);
}

// ---------------------------------------------------------------- main
switch (cmd) {
  case 'rename': cmdRename(); break;
  case 'encstr': cmdEncstr(); break;
  case 'seal': cmdSeal(); break;
  case 'unseal': cmdUnseal(); break;
  case 'strip': cmdStrip(); break;
  case 'verify': cmdVerify(); break;
  case 'restore': cmdRestore(); break;
  case 'keygen':
    say('aes_key: ' + crypto.randomBytes(32).toString('hex'));
    say('aes_nonce_seed: ' + crypto.randomBytes(12).toString('hex'));
    break;
  default: die('usage: obf.mjs <rename|encstr|seal|unseal|strip|verify|restore|keygen> [options]');
}
