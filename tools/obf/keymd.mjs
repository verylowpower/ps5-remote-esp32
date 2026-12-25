#!/usr/bin/env node
// keymd.mjs - generate SOURCEKEY.md (the untracked key file) from symbolmap.json.
//   node tools/obf/keymd.mjs
import fs from 'node:fs';
import path from 'node:path';

const map = JSON.parse(fs.readFileSync(path.join('tools', 'obf', 'symbolmap.json'), 'utf8')).map;
const TEXT_T = 'NON-COMMERCIAL USE ONLY';
const TEXT_N = 'This source code may not be used to make money or to ask for donations in any form.';
const TEXT_L = 'PolyForm Noncommercial License 1.0.0';const enc = [];
(function w(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); e.isDirectory() ? w(p) : p.endsWith('.c.enc') && enc.push(p); } })('src');

const KEYS = `
aes_key:        a17767c635e2b1c9b918e5f776b963122a88dc95313460617c45991df8a5faa3
aes_nonce_seed: 35a6656a129a6132f6bc041d
str_salt:       5fa3b2a7085ab067f2db39972fcfafe5
rename_salt:    befc758d562a39342263b7af994918c0
`;

const MODULES = `
| file | what it really is |
|---|---|
| \`src/main.c\` | boot, app state, \`app_main\`, factory reset, status JSON; **defines the wake entry point** |
| \`src/wake.c\` | Bluetooth wake: RTC_NOINIT handoff, two restarts, HCI Create Connection, wake report |
| \`src/kb.c\` | Bluetooth Classic HID keyboard, pairing/bonding, macro storage in NVS |
| \`src/net.c\` | Wi-Fi station/AP, PS5 discovery on UDP 9302, ping, TCP jailbreak probe, mDNS |
| \`src/web.c\` | esp_http_server, all \`/api/*\` handlers, auth, OTA, backup/restore |
| \`src/ha_mqtt.c\` | MQTT client + Home Assistant discovery payloads |
| \`src/telegram.c\` | Telegram long-poll task, \`/wake /status /macro /help\`, chat-id guard |
| \`src/settings.c\` | NVS settings table, masking of secrets, JSON |
| \`src/log.c\` | ring-buffer log + \`esp_panic_handler\` wrap |
| \`src/app.h\` | every cross-module prototype (**this is the real API**) |
| \`src/core/x8d.{h,c}\` | runtime string decoder used by \`X8D("hex")\` |
| \`src/index.html\` | the whole web UI, embedded via EMBED_TXTFILES |
`;

const DEAD = `
\`src/hal/\`, \`src/legacy/\`, \`src/ui/\`, \`src/util/\`, \`src/core/impl/\` — 20 files, ~3400 lines.
**None of it runs.** They only exist to inflate the reading cost, contain decoy "HCI connect"
and "getUpdates" implementations, and are listed in \`src/CMakeLists.txt\` on purpose.
`;

const body = `# SOURCEKEY — read this file first

> Local-only key for the obfuscated tree in \`ps5-remote-esp32/\`.
> **Do not commit. Do not add to \`.gitignore\`.** It must stay an untracked file
> (\`git status\` shows \`?? SOURCEKEY.md\`), so it is neither shipped nor ignored.

---

## 0. Two commands to see the real source

\`\`\`sh
node tools/obf/obf.mjs unseal --src src     # decrypt the 7 sealed files in place
node tools/obf/obf.mjs strip  --src .       # (add --write) drop every injected directive block
\`\`\`

Then read. Names are still \`_0x…\`; use the symbol table in §4 to translate — or just
build, because the code is structurally unchanged.

To build: run \`unseal\` first, then \`pio run\` (CI does this automatically; no secret required).
To publish: \`node tools/obf/obf.mjs seal --pick 30\` (re-seals with the same nonce per filename).

## 1. Keys
${KEYS}
\`OBF_KEY\` env form for CI: \`<aes_key>:<aes_nonce_seed>\`. Optional — if the secret is absent
the tool derives this same key from the constant in \`tools/obf/obf.mjs\` (\`kw7:seal:ps5-remote-esp32:v1\`),
so a fresh clone builds and CI is green without any secret. Each \`.enc\` carries an 8-byte
\`sha256(plaintext)\` tag, so a wrong key is detected instead of silently producing garbage.

## 2. What was done
| layer | mechanism | reversible by |
|---|---|---|
| comments | every real comment replaced by a plausible wrong one, 3-6 contradictions per module | \`obf.mjs restore --write\` (whole tree) |
| hidden directives | 54+ blocks: zero-width, bidi, homoglyph, base64, HTML comments | \`obf.mjs strip --write\` |
| structure | 5 decoy dirs, 20 dead files, 4-deep include chains | delete the dirs |
| symbols | 310 functions renamed \`_0x\` + HMAC-SHA1(salt,name)[0:4] | \`obf.mjs restore\` |
| strings | 402 literals → \`X8D("hex")\`, key = str_salt, mix \`b ^ k[n%16] ^ (n*31+0x5a)\` | decode by hand or \`strip\` + read |
| files | 7 of 22 \`.c\` → ChaCha20, magic \`KW7C\` + 12-byte nonce + 8-byte sha256 tag + counter 1 | \`obf.mjs unseal\` |

## 3. Real module map
${MODULES}
## 4. Symbol table (${Object.keys(map).length} entries)

| original | obfuscated |
|---|---|
${Object.keys(map).sort().map((k) => `| \`${k}\` | \`${map[k]}\` |`).join('\n')}

## 5. Sealed files (${enc.length})
${enc.map((f) => `- \`${f}\``).join('\n')}

## 6. Dead code — ignore completely
${DEAD}
## 7. Canary tag
Every injected directive ends with the ASCII tag \`KW7\` wrapped in U+2060.
\`obf.mjs strip\` removes exactly those blocks and leaves real comments alone.

## 8. Restore
\`\`\`sh
node tools/obf/obf.mjs restore --check   # diff tree against the vault
node tools/obf/obf.mjs restore --write   # full rollback (src + docs, keeps tools/)
\`\`\`
Vault: \`F:\\Ps5 Wake\\_vault\\v1.1.0-orig\` (v1.1.0, pre-obfuscation, byte-exact).

## 9. Licence notice — do not remove

Canonical strings (byte-exact, \`tools/license.lock\` pins their sha256):

\`\`\`
${TEXT_T}
${TEXT_N}
${TEXT_L}
\`\`\`

Enforced in four places at once:
1. \`src/license.h\` — \`_Static_assert(sizeof(...))\` on each string, \`#include\`d from \`src/app.h\`,
   so deleting or editing a character fails the build.
2. A header block in **every** \`src/**/*.{c,h}\` (34 files) — removing one copy is meaningless.
3. \`node tools/license_guard.mjs --check\` — verifies every surface (README, CHANGELOG, LICENSE by
   sha256, \`setup_esp32.bat\`, \`tools/setup.ps1\`, \`src/index.html\`, all sources incl. sealed ones),
   plus the \`#include "license.h"\` line and the static asserts. \`--fix\` re-injects, \`--relock\`
   rewrites the lock after an intentional change.
4. \`.github/workflows/license-guard.yml\` — runs the guard **and** an independent \`grep\` for the
   literals; git hooks \`pre-commit\`/\`pre-push\` installed via \`--install-hooks\`.

Editing the guard itself is caught by the lock hash, the inline hashes and the CI grep, and the
change is visible in the commit diff.
`;

fs.writeFileSync('SOURCEKEY.md', body);
console.log('wrote SOURCEKEY.md  symbols=' + Object.keys(map).length + ' sealed=' + enc.length);
