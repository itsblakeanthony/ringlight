// Tests for the kit check itself: each one breaks a copy of the app in one way and makes sure the check fails, with
// the right reason. The unbroken copy must pass. Run: node design/kit.test.mjs (it runs on every push to GitHub).

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
let failed = 0;

function copy() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'kit-test-'));
  for (const f of ['RingLight.cs', 'Program.cs']) fs.copyFileSync(path.join(root, f), path.join(dir, f));
  fs.cpSync(path.join(root, 'design'), path.join(dir, 'design'), { recursive: true, filter: (p) => !p.includes(`${path.sep}mockups`) && !p.endsWith('.png') });
  return dir;
}

function run(dir) {
  try { return { ok: true, out: execFileSync('node', [path.join(dir, 'design', 'kit.mjs')], { encoding: 'utf8' }) }; }
  catch (e) { return { ok: false, out: String(e.stdout) }; }
}

// name, a change to the copy, and the words the failure must contain (null: the check must pass)
function test(name, change, expect) {
  const dir = copy();
  try {
    change(dir);
    const r = run(dir);
    const good = expect == null ? r.ok : !r.ok && r.out.includes(expect);
    console.log((good ? 'PASS  ' : 'FAIL  ') + name);
    if (!good) { failed++; console.log(r.out.split('\n').map((l) => '        ' + l).join('\n')); }
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
}

const edit = (dir, file, from, to) => {
  const p = path.join(dir, file), s = fs.readFileSync(p, 'utf8');
  if (!s.includes(from)) throw new Error(`test setup: "${from}" is not in ${file}`);
  fs.writeFileSync(p, s.replace(from, to));
};
const editJson = (dir, fn) => {
  const p = path.join(dir, 'design', 'tokens.json'), k = JSON.parse(fs.readFileSync(p, 'utf8'));
  fn(k); fs.writeFileSync(p, JSON.stringify(k, null, 2));
};

test('the app as it is passes', () => {}, null);
test('a new class nobody listed fails', (d) => edit(d, 'RingLight.cs', '    static class Gfx', '    class Sneaky { }\n\n    static class Gfx'), 'Class Sneaky is not in the kit');
test('a named Windows colour fails', (d) => edit(d, 'RingLight.cs', 'Color c = on ? cOn : cOff', 'Color c = on ? Color.Red : cOff'), 'Color.Red is a colour from outside the kit');
test('a colour typed in as numbers fails', (d) => edit(d, 'RingLight.cs', 'Color c = on ? cOn : cOff', 'Color c = on ? Color.FromArgb(255, 0, 0) : cOff'), 'a colour typed in as numbers');
test('a size typed in as a number fails', (d) => edit(d, 'RingLight.cs', 'float inset = Kit.Space3 * s;', 'float inset = 8 * s;'), 'size 8 is typed in');
test('a font that is not a kit font fails', (d) => edit(d, 'RingLight.cs', 'new Font(Kit.FontRegular, Kit.TextNote * s', 'new Font("Arial", Kit.TextNote * s'), "a font that isn't a Kit font");
test('a kit part missing from the code fails', (d) => edit(d, 'RingLight.cs', 'void FocusRing(Graphics g)', 'void FocusOutline(Graphics g)'), 'PanelWindow.FocusRing is not in the code');
test('drawing code that belongs to no part fails', (d) => edit(d, 'RingLight.cs', 'void HoverShape(', 'void HoverShape2('), 'belongs to no kit part');
test('a contrast-theme colour the app never uses fails', (d) => edit(d, 'RingLight.cs', 'cDanger = Kit.ContrastDanger;', 'cDanger = Kit.ContrastText;'), 'Kit.ContrastDanger is never used');
test('a contrast-theme colour Windows does not have fails', (d) => editJson(d, (k) => { k['windows-contrast'].colours.text.windows = 'Purple'; }), "takes Purple, which isn't one of the colours");
test('text that does not stand out enough fails', (d) => editJson(d, (k) => { k.colours['color-muted'].dark = ['#555555', 255]; }), 'stands out from the card by only');
test('a Kit class out of step with tokens.json fails', (d) => editJson(d, (k) => { k.sizes['card-width'].px = 320; }), "doesn't match design/tokens.json");
test('a source file with LF line endings fails', (d) => { const p = path.join(d, 'Program.cs'); fs.writeFileSync(p, fs.readFileSync(p, 'utf8').replace(/\r\n/g, '\n')); }, 'Program.cs has');
test('rewriting the Kit class keeps Windows line endings', (d) => {
  editJson(d, (k) => { k.sizes['card-width'].px = 320; });
  execFileSync('node', [path.join(d, 'design', 'kit.mjs'), '--write'], { encoding: 'utf8' });
  editJson(d, (k) => { k.sizes['card-width'].px = 312; });
  execFileSync('node', [path.join(d, 'design', 'kit.mjs'), '--write'], { encoding: 'utf8' });
}, null);
const ps1 = (d, code) => fs.writeFileSync(path.join(d, 'RingLight.ps1'), "param()\r\n$code = @'\r\n" + code + "'@\r\nAdd-Type -TypeDefinition $code\r\n");
test('a script version whose code differs from RingLight.cs fails', (d) => ps1(d, 'using System;\r\n'), "The code in RingLight.ps1 doesn't match RingLight.cs");
test('--write copies RingLight.cs into the script version, keeping its line endings', (d) => {
  ps1(d, 'using System;\r\n');
  execFileSync('node', [path.join(d, 'design', 'kit.mjs'), '--write'], { encoding: 'utf8' });
  const s = fs.readFileSync(path.join(d, 'RingLight.ps1'), 'utf8');
  if (/(?<!\r)\n/.test(s) || !s.includes('class PanelWindow')) throw new Error('RingLight.ps1 was not rewritten correctly');
}, null);
test('an out of date tokens.css fails', (d) => fs.appendFileSync(path.join(d, 'design', 'tokens.css'), '/* edited by hand */\n'), 'tokens.css is out of date');

// The mock-ups read their colours from tokens.css: each theme must read back exactly as tokens.json has it.
{
  const readTokens = createRequire(import.meta.url)('./mockups/read-tokens.cjs');
  const got = readTokens(fs.readFileSync(path.join(root, 'design', 'tokens.css'), 'utf8'));
  const kit = JSON.parse(fs.readFileSync(path.join(root, 'design', 'tokens.json'), 'utf8'));
  const hex = (c) => c[1] === 255 ? c[0].toUpperCase() : null;
  const wrong = [];
  for (const [n, c] of Object.entries(kit.colours)) {
    if (c.dark && hex(c.dark) && got.dark['--' + n] !== hex(c.dark)) wrong.push(`${n} dark reads as ${got.dark['--' + n]}`);
    if (c.light && hex(c.light) && got.light['--' + n] !== hex(c.light)) wrong.push(`${n} light reads as ${got.light['--' + n]}`);
  }
  const good = wrong.length === 0;
  console.log((good ? 'PASS  ' : 'FAIL  ') + 'the mock-ups read every solid kit colour back as tokens.json has it, in both themes');
  if (!good) { failed++; console.log('        ' + wrong.join(', ')); }
}

console.log(failed ? `\n${failed} kit check test(s) failed.` : '\nAll kit check tests passed.');
process.exit(failed ? 1 : 0);
