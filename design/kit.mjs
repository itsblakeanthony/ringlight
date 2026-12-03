// The RingLight kit check.
//
//   node design/kit.mjs          check the app against the kit; fails if anything is outside the kit,
//                                was never measured, or the generated files are out of date
//   node design/kit.mjs --write  also rewrites the generated files (design/tokens.css, design/KIT-INDEX.md)
//
// It reads every class in RingLight.cs and Program.cs. Each class must be listed in tokens.json under "measure",
// so a new class can never be skipped by accident. In the classes that draw, every colour, size and font must be
// a kit value, every part in the kit must be found, and every method that draws must belong to a part.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..');
const write = process.argv.includes('--write');
const kit = JSON.parse(fs.readFileSync(path.join(here, 'tokens.json'), 'utf8'));
const SOURCES = ['RingLight.cs', 'Program.cs'];

const failures = [];
const fail = (msg) => failures.push(msg);

// ---------------------------------------------------------------- the kit's allowed values
const hex = (h) => h.replace('#', '').toUpperCase();
const argbKey = (a, r, g, b) => `${a}:${r}:${g}:${b}`;
const fromHex = (h, a = 255) => { const x = hex(h); return argbKey(a, parseInt(x.slice(0, 2), 16), parseInt(x.slice(2, 4), 16), parseInt(x.slice(4, 6), 16)); };

const colourTokens = new Map();   // argb key -> token names
const addColour = (key, name) => { if (!colourTokens.has(key)) colourTokens.set(key, []); colourTokens.get(key).push(name); };
for (const [name, c] of Object.entries(kit.colours)) {
  for (const theme of ['dark', 'light', 'both']) if (c[theme]) addColour(fromHex(c[theme][0], c[theme][1]), `${name} (${theme})`);
}
for (const [name, c] of Object.entries(kit.light)) {
  if (c.hex) addColour(fromHex(c.hex), name);
  if (c.stops) c.stops.forEach(([p, h]) => addColour(fromHex(h), `${name} at ${p}`));
}
const alphaTokens = new Map(Object.entries(kit.alphas).map(([n, a]) => [a.value, n]));

// Text contrast: every text colour must stand out from the card by kit.contrast.min, in both themes.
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

const sizeTokens = new Map();     // number -> token names
const addSize = (v, name) => { if (!sizeTokens.has(v)) sizeTokens.set(v, []); sizeTokens.get(v).push(name); };
for (const [n, v] of Object.entries(kit.space)) addSize(v, n);
for (const [n, v] of Object.entries(kit.text)) addSize(v.px, n);
for (const [n, v] of Object.entries(kit.sizes)) addSize(v.px, n);
const textSizes = new Set(Object.values(kit.text).map((t) => t.px));
const fonts = new Set(Object.values(kit.font));

const measure = kit.measure;
const mode = (cls) => cls in measure['sizes-and-colours'] ? 'all' : cls in measure['colours-only'] ? 'colours' : cls in measure['not-ui'] ? 'skip' : null;

// ---------------------------------------------------------------- read the source into classes and methods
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
    lines.push({ file, n: i + 1, src, cls, method });
  });
}
const where = (l) => `${l.file} line ${l.n} (${l.cls}${l.method ? '.' + l.method : ''})`;

const classes = new Set(lines.map((l) => l.cls).filter(Boolean));
for (const cls of classes) if (!mode(cls)) fail(`Class ${cls} is not in the kit's measure list, so nothing in it would be checked. Add it to "measure" in tokens.json.`);
for (const group of ['sizes-and-colours', 'colours-only', 'not-ui'])
  for (const cls of Object.keys(measure[group])) if (!classes.has(cls)) fail(`tokens.json lists class ${cls} under "${group}", but it is not in the code.`);

// ---------------------------------------------------------------- colours
function argsOf(src, start) {           // the text between the brackets that open at src[start]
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
const options = (arg) => { const t = arg.match(/\?\s*([^:]+):\s*(.+)$/); return t ? [t[1].trim(), t[2].trim()] : [arg]; };
const isNum = (s) => /^\d+$/.test(s);
const named = { White: argbKey(255, 255, 255, 255), Black: argbKey(255, 0, 0, 0), Transparent: argbKey(0, 255, 255, 255) };

const colourUse = new Map(); const sizeUse = new Map(); const skipped = new Map();
const note = (map, key, l) => { if (!map.has(key)) map.set(key, []); map.get(key).push(l); };
const describe = (k) => { const [a, r, g, b] = k.split(':').map(Number); return '#' + [r, g, b].map((v) => v.toString(16).padStart(2, '0')).join('').toUpperCase() + (a === 255 ? '' : ` at alpha ${a}`); };

for (const l of lines) {
  const md = mode(l.cls);
  if (!md) continue;
  const found = [];
  for (const m of l.src.matchAll(/Color\.FromArgb\(/g)) {
    if (l.cls === 'Tint') break;           // Tint works the light's colour out from its table, checked below
    const inner = argsOf(l.src, m.index + 'Color.FromArgb'.length);
    if (inner == null) { found.push({ bad: 'a colour the check could not read' }); continue; }
    const args = splitTop(inner);
    if (args.length === 2) {
      for (const a of options(args[0])) {
        if (!isNum(a)) found.push({ bad: `a colour whose strength is worked out in code (${inner})` });
        else if (!alphaTokens.has(+a) && ![...colourTokens.keys()].some((k) => k.startsWith(a + ':'))) found.push({ bad: `strength ${a} on ${args[1]}, which is not a kit strength` });
        else found.push({ alpha: +a });
      }
      continue;
    }
    const opts = args.map(options);
    if (args.length === 4 && opts[0].some((a) => !isNum(a)) && opts.slice(1).flat().every(isNum)) {
      // a fade: the strength changes along a shadow, the colour itself must be a kit colour
      const rgb = opts.slice(1).map((o) => +o[0]).join(':');
      if ([...colourTokens.keys()].some((k) => k.endsWith(':' + rgb))) found.push({ fade: true, rgb }); else found.push({ bad: `a fade of a colour that is not in the kit (${inner})` });
      continue;
    }
    if (opts.flat().some((a) => !isNum(a))) {
      found.push({ bad: `a colour worked out in code (${inner}), which the check can't compare with the kit` });
      continue;
    }
    const combos = opts.reduce((acc, o) => acc.flatMap((p) => o.map((v) => [...p, +v])), [[]]);
    for (const c of combos) found.push({ key: c.length === 3 ? argbKey(255, ...c) : argbKey(...c) });
  }
  for (const m of l.src.matchAll(/\b(Brushes|Pens|SystemColors|SystemBrushes|SystemPens|ColorTranslator)\.\w+|\bColor\.(?!FromArgb|White\b|Black\b|Transparent\b|Empty\b)([A-Z]\w*)/g))
    if (!/^Color\.(R|G|B|A)$/.test(m[0])) found.push({ bad: `${m[0]}, a colour from outside the kit` });
  for (const m of l.src.matchAll(/Color\.(White|Black|Transparent)\b/g)) found.push({ key: m[1] === 'Transparent' ? null : named[m[1]], clear: m[1] === 'Transparent' });
  for (const f of found) {
    if (md === 'skip') { note(skipped, l.cls, l); continue; }
    if (f.bad) fail(`${where(l)}: ${f.bad}.`);
    else if (f.clear) note(colourUse, 'color-clear', l);
    else if (f.alpha != null) note(colourUse, `strength ${f.alpha}`, l);
    else if (f.fade) note(colourUse, 'fade ' + f.rgb, l);
    else if (!colourTokens.has(f.key) && alphaTokens.has(+f.key.split(':')[0]) && [...colourTokens.keys()].some((k) => k.endsWith(f.key.slice(f.key.indexOf(':'))))) note(colourUse, `strength ${f.key.split(':')[0]}`, l);
    else if (!colourTokens.has(f.key)) fail(`${where(l)}: colour ${describe(f.key)} is not in the kit.`);
    else note(colourUse, f.key, l);
  }

  // sizes and fonts
  if (md !== 'all') continue;
  for (const m of l.src.matchAll(/new Font\("([^"]+)",\s*(\d+(?:\.\d+)?)f?/g)) {
    if (!fonts.has(m[1])) fail(`${where(l)}: font "${m[1]}" is not in the kit.`);
    if (!textSizes.has(+m[2])) fail(`${where(l)}: text size ${m[2]} is not in the kit.`);
  }
  for (const m of l.src.matchAll(/(?<![\w.])(\d+(?:\.\d+)?)f?\s*\*\s*(s|sc|scale)\b/g)) {
    const v = +m[1];
    if (!sizeTokens.has(v)) fail(`${where(l)}: size ${v} is not in the kit.`);
    else note(sizeUse, v, l);
  }
}

// The light's colour table must be the kit's slider stops, in order.
{
  const tint = lines.filter((l) => l.cls === 'Tint').map((l) => l.src).join('\n');
  const pos = (tint.match(/Pos = \{([^}]*)\}/) || [])[1];
  const cols = [...(tint.match(/Col = \{([\s\S]*?)\};/) || ['', ''])[1].matchAll(/\{\s*(\d+),\s*(\d+),\s*(\d+)\s*\}/g)].map((m) => [+m[1], +m[2], +m[3]]);
  const stops = kit.light['slider-stops'].stops;
  const posNums = pos ? pos.split(',').map((s) => parseFloat(s.replace(/f/g, ''))) : [];
  if (posNums.length !== stops.length || cols.length !== stops.length) fail(`Tint: the light's colour table has ${cols.length} colours but the kit's slider-stops has ${stops.length}.`);
  else stops.forEach(([p, h], i) => {
    const at = lines.find((l) => l.cls === 'Tint' && l.src.includes(`${cols[i][0]}, ${cols[i][1]}, ${cols[i][2]}`));
    if (at) note(colourUse, fromHex(h), at);
    if (Math.abs(posNums[i] - p) > 1e-6 || fromHex(h) !== argbKey(255, ...cols[i])) fail(`Tint: stop ${i + 1} is ${posNums[i]} ${describe(argbKey(255, ...cols[i]))} in the code but ${p} ${h} in the kit.`);
  });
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
for (const l of lines) if (l.method && ['all', 'colours'].includes(mode(l.cls)) && /\bg\.(Fill|Draw)\w*\(/.test(l.src)) drawing.add(`${l.cls}.${l.method}`);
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
css.push('  }', '}', '');

const idx = [];
idx.push('# RingLight kit index', '', 'GENERATED by `node design/kit.mjs --write` from design/tokens.json and the code. Do not edit by hand.', '', '## Parts and where they are drawn', '', '| Part | Job | States | Code |', '| --- | --- | --- | --- |');
for (const p of kit.parts) idx.push(`| ${p.name} | ${p.job} | ${p.states} | ${p.code.map((a) => methodLine.has(a) ? `${a} (${methodLine.get(a).file} line ${methodLine.get(a).n})` : `${a} (MISSING)`).join(', ')} |`);
idx.push('', '## Colours and where they are used', '', '| Colour | Job | Used at |', '| --- | --- | --- |');
const linesOf = (arr) => arr ? [...new Set(arr.map((l) => `${l.file.replace('.cs', '')} ${l.n}`))].join(', ') : '**not used yet**';
for (const [n, c] of Object.entries(kit.colours)) {
  const uses = ['dark', 'light', 'both'].filter((t) => c[t]).flatMap((t) => [...(colourUse.get(fromHex(c[t][0], c[t][1])) || []), ...(colourUse.get('fade ' + fromHex(c[t][0]).slice(4)) || [])]);
  idx.push(`| ${n} | ${c.job} | ${linesOf(n === 'color-clear' ? colourUse.get('color-clear') : uses.length ? uses : null)} |`);
}
for (const [n, c] of Object.entries(kit.light)) if (c.hex) idx.push(`| ${n} | ${c.job} | ${linesOf(colourUse.get(fromHex(c.hex)))} |`);
for (const [n, a] of Object.entries(kit.alphas)) idx.push(`| ${n} (strength ${a.value}) | ${a.job} | ${linesOf(colourUse.get(`strength ${a.value}`))} |`);
idx.push('', '## Sizes and where they are used', '', 'One number can serve several sizes; each line lists every place that number appears.', '', '| Size | Value | Used at |', '| --- | --- | --- |');
for (const [n, v] of [...Object.entries(kit.space), ...Object.entries(kit.text).map(([k, t]) => [k, t.px]), ...Object.entries(kit.sizes).map(([k, s]) => [k, s.px])])
  idx.push(`| ${n} | ${v} | ${linesOf(sizeUse.get(v))} |`);
idx.push('', '## Text contrast against the card', '', contrastReport.map((r) => '- ' + r).join('\n'));
idx.push('', '## Not measured, on purpose', '', '| Class | Why | Colours seen |', '| --- | --- | --- |');
for (const [cls, why] of Object.entries(measure['not-ui'])) idx.push(`| ${cls} | ${why} | ${skipped.has(cls) ? skipped.get(cls).length : 0} |`);
idx.push('');

for (const [file, text] of [['tokens.css', css.join('\n')], ['KIT-INDEX.md', idx.join('\n')]]) {
  const p = path.join(here, file);
  if (write) fs.writeFileSync(p, text);
  else if (!fs.existsSync(p) || fs.readFileSync(p, 'utf8') !== text) fail(`design/${file} is out of date. Run: node design/kit.mjs --write`);
}

// ---------------------------------------------------------------- report
const measured = lines.filter((l) => ['all', 'colours'].includes(mode(l.cls))).length;
console.log(`Measured ${measured} lines in ${[...classes].filter((c) => ['all', 'colours'].includes(mode(c))).length} classes; ${kit.parts.length} kit parts; skipped on purpose: ${Object.keys(measure['not-ui']).length} classes that draw no app UI.`);
console.log('Text contrast: ' + contrastReport.join(', '));
if (failures.length) {
  console.log(`\nFAILED: ${failures.length} problem(s)\n`);
  for (const f of failures) console.log(' - ' + f);
  process.exit(1);
}
console.log('PASSED: everything the app draws is in the kit.');
