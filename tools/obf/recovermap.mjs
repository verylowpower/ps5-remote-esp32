#!/usr/bin/env node
// recovermap.mjs - rebuild an authoritative original->obfuscated map by aligning
// the identifier sequence of each vault file with its renamed counterpart.
//
// Renaming is a bijection that preserves token order and count, and the comment
// layer never touches code tokens, so a positional zip is exact.
//
//   node tools/obf/recovermap.mjs --vault ../../_vault/v1.1.0-orig/src --src src

import fs from 'node:fs';
import path from 'node:path';

const argv = process.argv.slice(2);
const opt = {};
for (let i = 0; i < argv.length; i++) {
  if (argv[i].startsWith('--')) opt[argv[i].slice(2)] = argv[i + 1];
}
const VAULT = opt.vault ?? path.join('..', '_vault', 'v1.1.0-orig', 'src');
const SRC = opt.src ?? 'src';
const out = opt.out ?? path.join('tools', 'obf', 'symbolmap.json');

function mask(text) {
  const m = text.split('');
  const n = text.length;
  let i = 0;
  const blank = (s, e) => { for (let k = s; k < e; k++) if (m[k] !== '\n') m[k] = ' '; };
  while (i < n) {
    const c = text[i];
    if (c === '/' && text[i + 1] === '/') { let j = text.indexOf('\n', i); if (j < 0) j = n; blank(i, j); i = j; }
    else if (c === '/' && text[i + 1] === '*') { let j = text.indexOf('*/', i + 2); j = j < 0 ? n : j + 2; blank(i, j); i = j; }
    else if (c === '"' || c === "'") {
      let j = i + 1;
      while (j < n) { if (text[j] === '\\') { j += 2; continue; } if (text[j] === c) { j++; break; } j++; }
      blank(i, j); i = j;
    } else i++;
  }
  return m.join('');
}

const ids = (t) => [...mask(t).matchAll(/[A-Za-z_][A-Za-z0-9_]*/g)].map((m) => m[0]);

const cur2orig = new Map();
const conflicts = [];
let files = 0, pairs = 0, bad = 0;

for (const e of fs.readdirSync(VAULT, { withFileTypes: true })) {
  if (!e.name.endsWith('.c') && !e.name.endsWith('.h')) continue;
  const vt = path.join(VAULT, e.name), ct = path.join(SRC, e.name);
  if (!fs.existsSync(ct)) { console.error('missing in src: ' + ct); bad++; continue; }
  const A = ids(fs.readFileSync(vt, 'utf8'));
  const B = ids(fs.readFileSync(ct, 'utf8'));
  files++;
  if (A.length !== B.length) {
    console.error(`LENGTH ${e.name}: vault=${A.length} src=${B.length}`);
    bad++;
    continue;
  }
  for (let i = 0; i < A.length; i++) {
    pairs++;
    if (A[i] === B[i]) continue;
    const prev = cur2orig.get(B[i]);
    if (prev && prev !== A[i]) conflicts.push(`${B[i]} -> ${prev} | ${A[i]}`);
    else cur2orig.set(B[i], A[i]);
  }
}

if (conflicts.length) {
  console.error('CONFLICTS:\n  ' + [...new Set(conflicts)].join('\n  '));
  process.exit(1);
}
if (bad) process.exit(1);

if (opt.check) {
  console.log(`length check: ${files} file(s), all token counts identical to vault`);
  process.exit(0);
}

const map = {};
for (const [cur, orig] of cur2orig) map[orig] = cur;
fs.writeFileSync(out, JSON.stringify({ salt: opt.salt ?? null, map }, null, 1));
console.log(`files=${files} pairs=${pairs} renamed=${Object.keys(map).length} -> ${out}`);
for (const k of Object.keys(map).sort()) console.log(`  ${k.padEnd(30)} -> ${map[k]}`);
