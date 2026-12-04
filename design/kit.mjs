// The RingLight kit check.
//
//   node design/kit.mjs          check the app against the kit; fails if anything is outside the kit,
//                                was never measured, or a generated part is out of date
//   node design/kit.mjs --write  also rewrites the generated parts: the Kit class inside RingLight.cs,
//                                design/tokens.css and design/KIT-INDEX.md
//
// The kit lives in design/tokens.json. From it this script writes the Kit class into RingLight.cs, so the app reads
// every colour, size and font by name (Kit.Space4, Kit.ActionDark, ...). The check then reads every class in
// RingLight.cs and Program.cs. Each class must be listed in tokens.json under "measure", so a new class can never be
// skipped by accident. In the classes that draw:
//   - no colour may be typed in as numbers, or taken from outside the kit (named Windows colours, brushes, pens);
//   - no size may be typed in as a number times the screen scale (16 * s): it must be a Kit size;
//   - fonts and text sizes must be Kit fonts and Kit text sizes;
//   - every kit part must be found in the code, and every method that draws must belong to a kit part.
// It also measures text contrast against the card, in both themes.
// Windows contrast-theme colours come only from the Kit class, which reads them from "windows-contrast" in tokens.json.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..');
const write = process.argv.includes('--write');
const kit = JSON.parse(fs.readFileSync(path.join(here, 'tokens.json'), 'utf8'));
const SOURCES = ['RingLight.cs', 'Program.cs'];
const KIT_FILE = 'RingLight.cs';

const failures = [];
const fail = (msg) => failures.push(msg);
const hex = (h) => h.replace('#', '').toUpperCase();
const pascal = (name) => name.split('-').map((w) => w[0].toUpperCase() + w.slice(1)).join('');
const colourName = (token) => pascal(token.replace(/^color-/, ''));
const num = (v) => { const t = String(v); return (t.includes('.') ? t : t) + 'f'; };

// ---------------------------------------------------------------- the generated Kit class
function kitClass() {
  const out = [];
  out.push('    // <kit> ---------------------------------------------------------- the design kit');
  out.push('    // GENERATED from design/tokens.json by "node design/kit.mjs --write". Do not edit by hand: change tokens.json.');
  out.push('    // Sizes are pixels at 100% scaling: multiply them by the screen\'s scale. Colours are 0xAARRGGBB.');
  out.push('    // DESIGN.md says what each one is for.');
  out.push('    static class Kit');
  out.push('    {');
  out.push(`        public const string FontRegular = "${kit.font.regular}", FontSemibold = "${kit.font.semibold}";`);
  for (const [n, v] of Object.entries(kit.text)) out.push(`        public const float ${pascal(n)} = ${num(v.px)};   // ${v.job}`);
  out.push(`        public const float ${Object.entries(kit.space).map(([n, v]) => `${pascal(n)} = ${num(v)}`).join(', ')};`);
  for (const [n, v] of Object.entries(kit.sizes)) out.push(`        public const float ${pascal(n)} = ${num(v.px)};   // ${v.job}`);
  const argb = ([h, a]) => '0x' + a.toString(16).padStart(2, '0').toUpperCase() + hex(h);
  for (const [n, c] of Object.entries(kit.light)) if (c.hex) out.push(`        public const uint ${pascal(n)} = ${argb([c.hex, 255])};   // ${c.job}`);
  for (const [n, c] of Object.entries(kit.colours)) {
    if (c.both) out.push(`        public const uint ${colourName(n)} = ${argb(c.both)};   // ${c.job}`);
    else out.push(`        public const uint ${colourName(n)}Dark = ${argb(c.dark)}, ${colourName(n)}Light = ${argb(c.light)};   // ${c.job}`);
  }
  for (const [n, a] of Object.entries(kit.alphas)) out.push(`        public const int Alpha${pascal(n)} = ${a.value};   // ${a.job}`);
  out.push(`        // Windows contrast themes: ${kit['windows-contrast'].about.split('.')[0]}.`);
  for (const [n, c] of Object.entries(kit['windows-contrast'].colours))
    out.push(`        public static Color Contrast${pascal(n)} { get { return SystemColors.${c.windows}; } }   // ${c.job}`);
  const stops = kit.light['slider-stops'].stops;
  out.push(`        // ${kit.light['slider-stops'].job}`);
  out.push(`        public static readonly float[] SliderPos = { ${stops.map(([p]) => num(p)).join(', ')} };`);
  out.push(`        public static readonly int[][] SliderCol = {`);
  for (let i = 0; i < stops.length; i += 4)
    out.push('            ' + stops.slice(i, i + 4).map(([, h]) => { const x = hex(h); return `new[] { ${parseInt(x.slice(0, 2), 16)}, ${parseInt(x.slice(2, 4), 16)}, ${parseInt(x.slice(4, 6), 16)} }`; }).join(', ') + (i + 4 < stops.length ? ',' : ' };'));
  out.push('        public static Color C(uint argb) { return Color.FromArgb(unchecked((int)argb)); }');
  out.push('        public static Color Pick(bool dark, uint darkColour, uint lightColour) { return C(dark ? darkColour : lightColour); }');
  out.push('    }');
  out.push('    // </kit>');
  return out.join('\n');
}
const KIT_START = '    // <kit> ', KIT_END = '    // </kit>';
{
  const p = path.join(root, KIT_FILE);
  const src = fs.readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
  const a = src.indexOf(KIT_START), b = src.indexOf(KIT_END);
  if (a < 0 || b < 0) fail(`${KIT_FILE} has no Kit class (the lines between "// <kit>" and "// </kit>"), so the app can't read the kit.`);
  else {
    const now = src.slice(a, b + KIT_END.length), want = kitClass();
    if (now !== want) {
      // written back with Windows line endings (CRLF), like every source file in the repository
      if (write) fs.writeFileSync(p, (src.slice(0, a) + want + src.slice(b + KIT_END.length)).replace(/\n/g, '\r\n'));
      else fail(`The Kit class in ${KIT_FILE} doesn't match design/tokens.json. Run: node design/kit.mjs --write`);
    }
  }
}

// ---------------------------------------------------------------- the script version (cmd branch)
// RingLight.ps1 compiles the same code at start-up: RingLight.cs from its first "using" line on, between the
// $code = @' and '@ lines. --write copies it in; the check fails if the two ever differ.
{
  const ps1 = path.join(root, 'RingLight.ps1');
  if (fs.existsSync(ps1)) {
    const script = fs.readFileSync(ps1, 'utf8'), cs = fs.readFileSync(path.join(root, KIT_FILE), 'utf8');
    const body = cs.replace(/\r\n/g, '\n').replace(/^[\s\S]*?(?=^using )/m, '').replace(/\n+$/, '\n');
    const eol = script.includes('\r\n') ? '\r\n' : '\n';
    const s = script.replace(/\r\n/g, '\n');
    const a = s.indexOf("$code = @'\n"), b = s.indexOf("\n'@\n", a);
    if (a < 0 || b < 0) fail(`RingLight.ps1 has no "$code = @'" ... "'@" block holding the program's code.`);
    else if (body.includes("\n'@")) fail(`RingLight.cs has a line starting with '@, which would end RingLight.ps1's code block early.`);
    else {
      const now = s.slice(a + "$code = @'\n".length, b + 1);
      if (now !== body) {
        if (write) fs.writeFileSync(ps1, (s.slice(0, a + "$code = @'\n".length) + body + s.slice(b + 1)).replace(/\n/g, eol));
        else fail(`The code in RingLight.ps1 doesn't match RingLight.cs, so the script version would run different code. Run: node design/kit.mjs --write`);
      }
    }
  }
}

// ---------------------------------------------------------------- line endings
// .gitattributes keeps the C# and batch files exactly as committed, with Windows line endings (CRLF). A line ending in
// a bare LF means an edit changed the whole file's line endings, which hides the real change in a diff
// (see design/LESSONS.md).
const CRLF_FILES = ['RingLight.cs', 'Program.cs', 'build.cmd', 'RingLight.cmd'];
for (const f of CRLF_FILES) {
  const p = path.join(root, f);
  if (!fs.existsSync(p)) continue;
  const bare = (fs.readFileSync(p, 'utf8').match(/(?<!\r)\n/g) || []).length;
  if (bare) fail(`${f} has ${bare} line(s) ending in LF alone; it must use Windows line endings (CRLF) throughout.`);
}

// ---------------------------------------------------------------- Windows contrast themes
// Each job takes one of the Windows colours a contrast theme sets, and must be the contrast-theme twin of a kit colour.
const WINDOWS_COLOURS = { Window: 'Canvas', WindowText: 'CanvasText', Highlight: 'Highlight', HighlightText: 'HighlightText', GrayText: 'GrayText' };
for (const [n, c] of Object.entries(kit['windows-contrast'].colours)) {
  if (!(c.windows in WINDOWS_COLOURS)) fail(`windows-contrast "${n}" takes ${c.windows}, which isn't one of the colours a Windows contrast theme sets (${Object.keys(WINDOWS_COLOURS).join(', ')}).`);
  if (!kit.colours['color-' + n]) fail(`windows-contrast "${n}" has no kit colour color-${n} to stand in for.`);
}

// ---------------------------------------------------------------- text contrast
const contrastReport = [];
{
  const lin = (v) => { v /= 255; return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; };
  const lum = ([r, g, b]) => 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
  const rgb = (h) => { const x = hex(h); return [0, 2, 4].map((i) => parseInt(x.slice(i, i + 2), 16)); };
  const over = (fg, a, bg) => fg.map((v, i) => v * a / 255 + bg[i] * (1 - a / 255));
  const k = kit.contrast;
  for (const theme of ['dark', 'light']) {
    const sv = kit.colours[k.on][theme] || kit.colours[k.on].both;
    const bg = over(rgb(sv[0]), sv[1], theme === 'dark' ? [0, 0, 0] : [255, 255, 255]);
    for (const name of k.text) {
      const c = kit.colours[name][theme] || kit.colours[name].both;
      const L1 = lum(over(rgb(c[0]), c[1], bg)), L2 = lum(bg);
      const ratio = (Math.max(L1, L2) + 0.05) / (Math.min(L1, L2) + 0.05);
      contrastReport.push(`${name} (${theme}) ${ratio.toFixed(2)}:1`);
      if (ratio < k.min) fail(`${name} in the ${theme} theme stands out from the card by only ${ratio.toFixed(2)}:1; text needs at least ${k.min}:1.`);
    }
  }
}

// ---------------------------------------------------------------- read the source into classes and methods
const measure = kit.measure;
const mode = (cls) => cls in measure['sizes-and-colours'] ? 'all' : cls in measure['colours-only'] ? 'colours'
  : cls in measure['not-ui'] ? 'skip' : cls in (measure.kit || {}) ? 'kit' : null;
const KEYWORDS = new Set(['if', 'for', 'foreach', 'while', 'switch', 'using', 'return', 'new', 'catch', 'lock', 'else', 'try']);
const lines = [];
for (const file of SOURCES) {
  const text = fs.readFileSync(path.join(root, file), 'utf8').split(/\r?\n/);
  let cls = null, method = null;
  text.forEach((src, i) => {
    const c = src.match(/^    (?:public |internal |private )?(?:static )?(?:partial )?class (\w+)/);
    if (c) { cls = c[1]; method = null; }
    const m = src.match(/^        (?:\[[^\]]*\]\s*)?(?:(?:public|private|protected|internal|static|override|virtual|readonly|extern|unsafe)\s+)*[\w<>\[\],.]+\s+(\w+)\s*\(/);
    if (m && !KEYWORDS.has(m[1]) && !/;\s*$/.test(src) && !/=/.test(src.split('(')[0])) method = m[1];
    else if (/^        \S/.test(src) && !/^        [{}]/.test(src) && !/^        \/\//.test(src) && !m) method = null;
    lines.push({ file, n: i + 1, src, code: src.replace(/\/\/.*$/, '').replace(/"(?:[^"\\]|\\.)*"/g, '""'), cls, method });
  });
}
const where = (l) => `${l.file} line ${l.n} (${l.cls}${l.method ? '.' + l.method : ''})`;
const classes = new Set(lines.map((l) => l.cls).filter(Boolean));
for (const cls of classes) if (!mode(cls)) fail(`Class ${cls} is not in the kit's measure list, so nothing in it would be checked. Add it to "measure" in tokens.json.`);
for (const group of ['sizes-and-colours', 'colours-only', 'not-ui', 'kit'])
  for (const cls of Object.keys(measure[group] || {})) if (!classes.has(cls)) fail(`tokens.json lists class ${cls} under "${group}", but it is not in the code.`);

// ---------------------------------------------------------------- colours, sizes and fonts
function argsOf(src, start) {
  let depth = 0;
  for (let i = start; i < src.length; i++) {
    if (src[i] === '(') depth++;
    else if (src[i] === ')' && --depth === 0) return src.slice(start + 1, i);
  }
  return null;
}
function splitTop(s) {
  const out = []; let depth = 0, cur = '';
  for (const ch of s) {
    if (ch === '(' || ch === '[') depth++;
    if (ch === ')' || ch === ']') depth--;
    if (ch === ',' && depth === 0) { out.push(cur.trim()); cur = ''; } else cur += ch;
  }
  out.push(cur.trim()); return out;
}
const hasNumber = (s) => /(?<![\w.])\d+(\.\d+)?f?(?![\w.])/.test(s.replace(/\bKit\.\w+/g, ''));

const kitUse = new Map();   // Kit name -> lines
let measuredLines = 0;
for (const l of lines) {
  const md = mode(l.cls);
  if (md === 'kit' || md === 'skip' || !md) continue;
  measuredLines++;
  for (const m of l.code.matchAll(/\bKit\.(\w+)/g)) { if (!kitUse.has(m[1])) kitUse.set(m[1], []); kitUse.get(m[1]).push(l); }

  // colours
  for (const m of l.code.matchAll(/Color\.FromArgb\(/g)) {
    if (l.cls === 'Tint') break;   // Tint works the light's colour out from Kit.SliderCol
    const inner = argsOf(l.code, m.index + 'Color.FromArgb'.length);
    if (inner == null) { fail(`${where(l)}: a colour the check could not read.`); continue; }
    const args = splitTop(inner);
    if (args.length === 1) continue;                       // Color.FromArgb(argb) from a variable
    const colourArgs = args.length === 2 ? [args[0]] : args;
    if (colourArgs.some(hasNumber)) fail(`${where(l)}: a colour typed in as numbers (${inner}). Use a Kit colour, or a Kit strength.`);
  }
  for (const m of l.code.matchAll(/\b(Brushes|Pens|SystemColors|SystemBrushes|SystemPens|ColorTranslator)\.\w+|\bColor\.(?!FromArgb\b|Transparent\b|Empty\b|R\b|G\b|B\b|A\b)([A-Z]\w*)/g))
    fail(`${where(l)}: ${m[0]} is a colour from outside the kit.`);

  if (md !== 'all') continue;
  // sizes: a number times the screen's scale
  for (const m of l.code.matchAll(/(?<![\w.])(\d+(?:\.\d+)?)f?\s*\*\s*(s|sc|scale)\b|\b(s|sc|scale)\s*\*\s*(\d+(?:\.\d+)?)f?(?![\w.])/g))
    fail(`${where(l)}: size ${m[1] || m[4]} is typed in. Use a Kit size.`);
  // fonts
  for (const m of l.code.matchAll(/new Font\(/g)) {
    const args = splitTop(argsOf(l.code, m.index + 'new Font'.length) || '');
    if (!/^Kit\.Font\w+$/.test(args[0] || '')) fail(`${where(l)}: a font that isn't a Kit font.`);
    if (!/\bKit\.Text\w+/.test(args[1] || '') || hasNumber((args[1] || '').replace(/\*\s*s\b/, ''))) fail(`${where(l)}: a text size that isn't a Kit text size.`);
  }
}

// ---------------------------------------------------------------- parts: every part found, every drawing method in a part
const methodLine = new Map();
for (const l of lines) if (l.method && !methodLine.has(`${l.cls}.${l.method}`)) methodLine.set(`${l.cls}.${l.method}`, l);
const owned = new Set();
for (const part of kit.parts) for (const anchor of part.code) {
  owned.add(anchor);
  if (!methodLine.has(anchor)) fail(`Part "${part.name}": ${anchor} is not in the code, so this part was never measured.`);
}
const drawing = new Set();
for (const l of lines) if (l.method && ['all', 'colours'].includes(mode(l.cls)) && /\bg\.(Fill|Draw)\w*\(/.test(l.code)) drawing.add(`${l.cls}.${l.method}`);
for (const m of drawing) if (!owned.has(m)) fail(`${where(methodLine.get(m))} draws something that belongs to no kit part. Add it to a part in tokens.json, or make it one.`);

// ---------------------------------------------------------------- generated files
const css = [];
css.push('/* RingLight design kit tokens. GENERATED from design/tokens.json by design/kit.mjs: do not edit by hand.', '   Sizes are pixels at 100% scaling. The website reads --ringlight-warm, --ringlight-cool and --ringlight-glow. */', ':root {');
const rgba = ([h, a]) => { const x = hex(h); return a === 255 ? '#' + x : `rgba(${parseInt(x.slice(0, 2), 16)}, ${parseInt(x.slice(2, 4), 16)}, ${parseInt(x.slice(4, 6), 16)}, ${+(a / 255).toFixed(3)})`; };
for (const [n, c] of Object.entries(kit.light)) if (c.hex) css.push(`  --${n}: ${c.hex};  /* ${c.job} */`);
css.push(`  --ringlight-slider: linear-gradient(90deg, ${kit.light['slider-stops'].stops.map(([p, h]) => `${h} ${Math.round(p * 1000) / 10}%`).join(', ')});`);
for (const [n, c] of Object.entries(kit.colours)) css.push(`  --${n}: ${rgba(c.dark || c.both)};  /* ${c.job} */`);
for (const [n, v] of Object.entries(kit.space)) css.push(`  --${n}: ${v}px;`);
for (const [n, v] of Object.entries(kit.text)) css.push(`  --${n}: ${v.px}px;  /* ${v.job} */`);
for (const [n, v] of Object.entries(kit.sizes)) css.push(`  --${n}: ${v.px}px;  /* ${v.job} */`);
css.push(`  --font: "${kit.font.regular}", system-ui, sans-serif;`, '}', '@media (prefers-color-scheme: light) {', '  :root {');
for (const [n, c] of Object.entries(kit.colours)) if (c.light) css.push(`    --${n}: ${rgba(c.light)};`);
css.push('  }', '}', '/* A Windows contrast theme: the same jobs in the theme\'s own colours. */', '@media (forced-colors: active) {', '  :root {');
for (const [n, c] of Object.entries(kit['windows-contrast'].colours)) css.push(`    --color-${n}: ${WINDOWS_COLOURS[c.windows]};`);
css.push('  }', '}', '');

const at = (names) => {
  const ls = names.flatMap((n) => kitUse.get(n) || []);
  return ls.length ? [...new Set(ls.map((l) => `${l.cls}${l.method ? '.' + l.method : ''} ${l.n}`))].join(', ') : '**not used**';
};
const idx = [];
idx.push('# RingLight kit index', '', 'GENERATED by `node design/kit.mjs --write` from design/tokens.json and the code. Do not edit by hand.', '',
  'Every kit value is read in the code by its Kit name; this lists each place that reads it (class.method line).', '',
  '## Parts and where they are drawn', '', '| Part | Job | States | Code |', '| --- | --- | --- | --- |');
for (const p of kit.parts) idx.push(`| ${p.name} | ${p.job} | ${p.states} | ${p.code.map((a) => methodLine.has(a) ? `${a} (line ${methodLine.get(a).n})` : `${a} (MISSING)`).join(', ')} |`);
idx.push('', '## Colours', '', '| Colour | Kit name | Job | Used at |', '| --- | --- | --- | --- |');
for (const [n, c] of Object.entries(kit.light)) if (c.hex) idx.push(`| ${n} | Kit.${pascal(n)} | ${c.job} | ${at([pascal(n)])} |`);
idx.push(`| slider-stops | Kit.SliderPos, Kit.SliderCol | ${kit.light['slider-stops'].job} | ${at(['SliderPos', 'SliderCol'])} |`);
for (const [n, c] of Object.entries(kit.colours)) {
  const names = c.both ? [colourName(n)] : [colourName(n) + 'Dark', colourName(n) + 'Light'];
  idx.push(`| ${n} | ${names.map((x) => 'Kit.' + x).join(', ')} | ${c.job} | ${at(names)} |`);
}
for (const [n, c] of Object.entries(kit['windows-contrast'].colours)) idx.push(`| ${n} in a contrast theme (Windows ${c.windows}) | Kit.Contrast${pascal(n)} | ${c.job} | ${at(['Contrast' + pascal(n)])} |`);
for (const [n, a] of Object.entries(kit.alphas)) idx.push(`| ${n} (strength ${a.value}) | Kit.Alpha${pascal(n)} | ${a.job} | ${at(['Alpha' + pascal(n)])} |`);
idx.push('', '## Sizes, spacing and text', '', '| Size | Kit name | Value | Used at |', '| --- | --- | --- | --- |');
for (const [n, v] of [...Object.entries(kit.space), ...Object.entries(kit.text).map(([k, t]) => [k, t.px]), ...Object.entries(kit.sizes).map(([k, s]) => [k, s.px])])
  idx.push(`| ${n} | Kit.${pascal(n)} | ${v} | ${at([pascal(n)])} |`);
idx.push('', '## Text contrast against the card', '', contrastReport.map((r) => '- ' + r).join('\n'));
idx.push('', '## Not measured, on purpose', '', '| Class | Why |', '| --- | --- |');
for (const [cls, why] of Object.entries(measure['not-ui'])) idx.push(`| ${cls} | ${why} |`);
idx.push('');

for (const [file, text] of [['tokens.css', css.join('\n')], ['KIT-INDEX.md', idx.join('\n')]]) {
  const p = path.join(here, file);
  if (write) fs.writeFileSync(p, text);
  else if (!fs.existsSync(p) || fs.readFileSync(p, 'utf8') !== text) fail(`design/${file} is out of date. Run: node design/kit.mjs --write`);
}

// ---------------------------------------------------------------- report
const unused = [...Object.keys(kit.sizes).map(pascal), ...Object.keys(kit.space).map(pascal)].filter((n) => !kitUse.has(n));
console.log(`Measured ${measuredLines} lines in ${[...classes].filter((c) => ['all', 'colours'].includes(mode(c))).length} classes; ${kit.parts.length} kit parts; skipped on purpose: ${Object.keys(measure['not-ui']).length} classes that draw no app UI.`);
console.log('Text contrast: ' + contrastReport.join(', '));
if (unused.length) console.log('Kit sizes the app does not use: ' + unused.join(', '));
for (const n of Object.keys(kit['windows-contrast'].colours).map((x) => 'Contrast' + pascal(x)))
  if (!kitUse.has(n)) fail(`Kit.${n} is never used, so the card doesn't follow that part of a Windows contrast theme.`);
if (failures.length) {
  console.log(`\nFAILED: ${failures.length} problem(s)\n`);
  for (const f of failures) console.log(' - ' + f);
  process.exit(1);
}
console.log('PASSED: everything the app draws is in the kit.');
