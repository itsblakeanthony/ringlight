// One template for every RingLight mock-up: draws the controls card and its parts from a token set.
// TODAY = the values in RingLight.cs before the kit (for the audit); KIT = the values read from design/tokens.css.
const WARM = [[0,'#FFBA5E'],[.20,'#FFD6A1'],[.30,'#FFE1BB'],[.37,'#FFEBD2'],[.41,'#FFF4E6'],[.47,'#FFFFFF'],[.52,'#FCFDFF'],[.60,'#F3F7FD'],[.70,'#EAF1FE'],[.80,'#DEE9FC'],[.90,'#CEE0FE'],[1,'#C8DCFE']];
const GRAD = 'linear-gradient(90deg,' + WARM.map(([p,c]) => c + ' ' + (p*100) + '%').join(',') + ')';

const TODAY = {
  dark: { surface:'rgba(32,32,36,.99)', text:'#fff', muted:'rgba(235,235,245,.62)', disabled:'rgba(235,235,245,.62)', border:'rgba(255,255,255,.17)', line:'rgba(255,255,255,.13)', hover:'rgba(255,255,255,.09)', pressed:null, action:'#0A84FF', on:'#30D158', off:'#4A4A50', iconOff:'#58585E', danger:'#FF6961' },
  light:{ surface:'rgba(246,246,248,.99)', text:'#1C1C1E', muted:'rgba(60,60,67,.59)', disabled:'rgba(60,60,67,.59)', border:'rgba(0,0,0,.16)', line:'rgba(0,0,0,.12)', hover:'rgba(0,0,0,.06)', pressed:null, action:'#007AFF', on:'#34C759', off:'#D0D0D6', iconOff:'#AEAEB2', danger:'#D70015' },
  f: { title:15, body:13, semi:13, small:12, tiny:11 },
  row: { header:58, bright:30, temp:38, heading:30, option:28, sw:34, swNote:48, disc:36, screen:34, dim:34, step:28, note:20, footer:40, hours:30 },
  bright: { kw:22, kh:15, th:5 }, dim: { kw:15, kh:15, th:4 },
  schedValue:'muted', screenValue:'action', radiusCard:14, radiusSmall:[6,5,6]
};

function kitFrom(v) {
  const g = (k) => v.dark[k], l = (k) => v.light[k] ?? v.dark[k], n = (k) => parseFloat(v.dark[k]);
  const pal = (f) => ({ knobPressed:f('--color-knob-pressed'), surface:f('--color-surface'), text:f('--color-text'), muted:f('--color-muted'), disabled:f('--color-disabled'), border:f('--color-line'), line:f('--color-line'), hover:f('--color-hover'), pressed:f('--color-pressed'), action:f('--color-action'), on:f('--color-on'), off:f('--color-off'), iconOff:f('--color-off'), danger:f('--color-danger') });
  return {
    dark: pal(g), light: pal(l),
    f: { title:n('--text-title'), body:n('--text-body'), semi:n('--text-body'), small:n('--text-note'), tiny:n('--text-note') },
    row: { header:n('--row-header'), bright:n('--row'), temp:n('--row'), heading:n('--row'), option:n('--row-option'), sw:n('--row'), swNote:n('--row-tall'), disc:n('--row'), screen:n('--row'), dim:n('--row'), step:n('--row-option'), note:n('--row-note'), footer:n('--row'), hours:n('--row-option') },
    bright: { kw:n('--slider-knob-w'), kh:n('--slider-knob-h'), th:n('--slider-track') },
    dim: { kw:n('--slider-knob-w'), kh:n('--slider-knob-h'), th:n('--slider-track') },
    schedValue:'action', screenValue:'action', radiusCard:n('--radius-card'), radiusSmall:[n('--radius-small'),n('--radius-small'),n('--radius-small')]
  };
}

const el = (tag, css, html) => { const e = document.createElement(tag); if (css) e.style.cssText = css; if (html != null) e.innerHTML = html; return e; };
const FONT = (w) => `font-family:'Segoe UI','Inter',system-ui,sans-serif;font-weight:${w||400};`;

const ICON = {
  sun: (c, r, pw) => { let s = `<circle cx="0" cy="0" r="${r}" fill="${c}"/>`; for (let i=0;i<8;i++){const a=i*Math.PI/4;s+=`<line x1="${Math.cos(a)*r*1.8}" y1="${Math.sin(a)*r*1.8}" x2="${Math.cos(a)*r*2.6}" y2="${Math.sin(a)*r*2.6}" stroke="${c}" stroke-width="${pw}" stroke-linecap="round"/>`;} return s; },
  warm: (c) => { const r=2.3, sy=-2.2; let s=`<circle cx="0" cy="${sy}" r="${r}" fill="${c}"/>`; for(let i=0;i<5;i++){const a=Math.PI+i*Math.PI/4;s+=`<line x1="${Math.cos(a)*r*1.8}" y1="${sy+Math.sin(a)*r*1.8}" x2="${Math.cos(a)*r*2.6}" y2="${sy+Math.sin(a)*r*2.6}" stroke="${c}" stroke-width="1.3" stroke-linecap="round"/>`;} s+=`<line x1="-6" y1="3.2" x2="6" y2="3.2" stroke="${c}" stroke-width="1.3" stroke-linecap="round"/><line x1="-3.6" y1="6.4" x2="3.6" y2="6.4" stroke="${c}" stroke-width="1.3" stroke-linecap="round"/>`; return s; },
  check: (c) => `<polyline points="0,6.05 3.96,9.9 11,1.1" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>`,
  chev: (c, size, dir, pw) => { const s=size; const pts = dir===1?`${-s},${-s/2} 0,${s/2} ${s},${-s/2}`:dir===2?`${s/2},${-s} ${-s/2},0 ${s/2},${s}`:`${-s/2},${-s} ${s/2},0 ${-s/2},${s}`; return `<polyline points="${pts}" fill="none" stroke="${c}" stroke-width="${pw}" stroke-linecap="round" stroke-linejoin="round"/>`; }
};
function svgAt(parent, x, y, w, h, inner, ox, oy) { const s = el('div', `position:absolute;left:${x}px;top:${y}px;width:${w}px;height:${h}px`); s.innerHTML = `<svg width="${w}" height="${h}" style="overflow:visible"><g transform="translate(${ox??w/2},${oy??h/2})">${inner}</g></svg>`; parent.appendChild(s); return s; }
function txt(parent, t, size, color, x, y, h, weight, extra) { const e = el('div', `position:absolute;left:${x}px;top:${y}px;height:${h}px;line-height:${h}px;font-size:${size}px;color:${color};white-space:nowrap;${FONT(weight)}${extra||''}`, t); parent.appendChild(e); return e; }

function toggle(parent, x, y, on, enabled, C) {
  let c = on ? C.on : C.off; const t = el('div', `position:absolute;left:${x}px;top:${y}px;width:40px;height:22px;border-radius:11px;background:${c};opacity:${enabled?1:.43}`);
  t.appendChild(el('div', `position:absolute;top:2px;left:${on?20:2}px;width:18px;height:18px;border-radius:50%;background:#fff;${enabled?'':'opacity:.6;'}box-shadow:0 1px 1px rgba(0,0,0,.15)`));
  parent.appendChild(t); return t;
}
function slider(parent, x0, x1, cy, value, cfg, C, pressed) {
  const a = x0 + cfg.kw/2, b = x1 - cfg.kw/2, kx = a + (b-a)*value/100;
  parent.appendChild(el('div', `position:absolute;left:${x0}px;top:${cy-cfg.th/2}px;width:${x1-x0}px;height:${cfg.th}px;border-radius:${cfg.th}px;background:${C.off}`));
  parent.appendChild(el('div', `position:absolute;left:${x0}px;top:${cy-cfg.th/2}px;width:${kx-x0}px;height:${cfg.th}px;border-radius:${cfg.th}px;background:${C.action}`));
  parent.appendChild(el('div', `position:absolute;left:${kx-cfg.kw/2}px;top:${cy-cfg.kh/2}px;width:${cfg.kw}px;height:${cfg.kh}px;border-radius:${cfg.kh}px;background:${pressed && C.knobPressed ? C.knobPressed : '#fff'};border:1px solid rgba(0,0,0,.16);box-sizing:border-box;box-shadow:0 1px 0 rgba(0,0,0,.24)`));
}
function tempSlider(parent, x0, x1, cy, value, C) {
  const th = 20, a = x0 + th/2, b = x1 - th/2, kx = a + (b-a)*value/100;
  parent.appendChild(el('div', `position:absolute;left:${x0}px;top:${cy-th/2}px;width:${x1-x0}px;height:${th}px;border-radius:${th}px;background:${GRAD};box-shadow:inset 0 0 0 1px ${C.line}`));
  const k = el('div', `position:absolute;left:${kx-th/2}px;top:${cy-th/2}px;width:${th}px;height:${th}px;border-radius:50%;background:#fff;box-shadow:0 1px 0 rgba(0,0,0,.27),0 0 0 1px rgba(0,0,0,.18)`);
  k.appendChild(el('div', `position:absolute;left:2.5px;top:2.5px;width:15px;height:15px;border-radius:50%;background:#FFE7C6`)); parent.appendChild(k);
}
function hoverFill(parent, W, y, h, color, r) { parent.appendChild(el('div', `position:absolute;left:6px;top:${y+1}px;width:${W-12}px;height:${h-2}px;border-radius:${r}px;background:${color}`)); }


// Row parts, shared by the card and the kit sheet. Each draws at y and returns its height.
function rowOption(root, T, C, y, id, label, note, sel, en, state) { const h = T.row.option, pad = 16, W = 312, f = T.f;
  if (state) hoverFill(root, W, y, h, state==='pressed'?C.pressed:C.hover, T.radiusSmall[0]);
  if (sel) svgAt(root, pad+5, y+h/2-5.5, 11, 11, ICON.check(en?C.text:C.disabled), 0, 0);
  txt(root, label, f.body, en?C.text:C.disabled, pad+28, y, h); if (note) txt(root, note, f.small, C.muted, pad+28+measure(label, f.body)+8, y, h); return h; }
function rowSwitch(root, T, C, y, label, note, on, en, state) { const pad = 16, W = 312, f = T.f, h = note ? T.row.swNote : T.row.sw;
  if (state && en) hoverFill(root, W, y, h, state==='pressed'?C.pressed:C.hover, T.radiusSmall[0]);
  if (note) { txt(root, label, f.body, en?C.text:C.disabled, pad, y+6-1, 18); txt(root, note, f.tiny, C.muted, pad, y+25-1, 16); } else txt(root, label, f.body, en?C.text:C.disabled, pad, y, h);
  toggle(root, W-pad-40, y+(h-22)/2, on, en, C); return h; }
function rowDisclosure(root, T, C, y, label, value, open, state, valueKey) { const pad = 16, W = 312, f = T.f, h = T.row.disc;
  if (state) hoverFill(root, W, y, h, state==='pressed'?C.pressed:C.hover, T.radiusSmall[0]);
  txt(root, label, f.body, C.text, pad, y, h); const vc = C[valueKey||T.schedValue];
  if (value) txt(root, value, f.body, vc, W-pad-22-measure(value, f.body), y, h);
  svgAt(root, W-pad-7-6, y+h/2-6, 12, 12, ICON.chev(value?vc:C.muted, 5, open?1:0, 1.6)); return h; }
function strip(T, theme, h, fn, w) { const C = T[theme]; const r = el('div', `position:relative;width:${w||312}px;height:${h}px;background:${C.surface};border-radius:8px;box-shadow:0 0 0 1px ${C.border}`); fn(r, C); return r; }

// Draw the whole card. o: { theme, sched, more, hot:{id:'hover'|'pressed'}, marks:{id:n} }
function card(T, o) {
  const C = T[o.theme], W = 312, pad = 16, f = T.f, R = T.row, marks = [], M = (id, y, h) => { if (o.marks && o.marks[id] != null) marks.push([o.marks[id], y + h/2]); };
  const root = el('div', `position:relative;width:${W}px;border-radius:${T.radiusCard}px;background:${C.surface};box-shadow:0 0 0 1px ${C.border},0 3px 24px rgba(0,0,0,.35)`);
  let y = 4; const st = (id) => o.hot && o.hot[id];
  // header
  let h = R.header; root.appendChild(el('div', `position:absolute;left:${pad}px;top:${y+(h-30)/2}px;width:30px;height:30px;border-radius:50%;background:${o.on===false?C.iconOff:C.on}`));
  svgAt(root, pad, y+(h-30)/2, 30, 30, ICON.sun('#fff', 3.75, 1.8));
  txt(root, 'Edge Light', f.title, C.text, pad+41, y+10-3, 20, 600); txt(root, o.on===false?'Off':'On', f.small, C.muted, pad+41, y+31-2, 16);
  toggle(root, W-pad-40, y+(h-22)/2, o.on!==false, true, C); M('header', y, h); y += h;
  // brightness
  h = R.bright; svgAt(root, pad+13-10, y+h/2-10, 20, 20, ICON.sun(C.muted, 2.7, 1.3)); slider(root, pad+36, W-pad, y+h/2, 55, T.bright, C); M('bright', y, h); y += h;
  h = R.temp; svgAt(root, pad+13-10, y+h/2-10, 20, 20, ICON.warm(C.muted)); tempSlider(root, pad+36, W-pad, y+h/2, 30, C); M('temp', y, h); y += h + 6;
  const div = () => { root.appendChild(el('div', `position:absolute;left:16px;top:${y}px;width:${W-32}px;height:1px;background:${C.line}`)); M('div', y-3, 6); y += 7; };
  div();
  h = R.heading; txt(root, 'Turn Edge Light On', f.semi, C.text, pad, y, h, 600); M('heading', y, h); y += h;
  const radio = (id, label, note, sel, en) => { const h = rowOption(root, T, C, y, id, label, note, sel, en, st(id)); M(id, y, h); y += h; };
  radio('auto', 'Automatically', 'when your camera is on', true, true); radio('manual', 'Manually', null, false, true); y += 6; div();
  if (o.sched !== false) {
    h = R.disc; if (st('sched')) hoverFill(root, W, y, h, C.hover, T.radiusSmall[0]);
    txt(root, 'Schedule', f.body, C.text, pad, y, h); const v = 'Sunset to sunrise', vc = C[T.schedValue];
    txt(root, v, f.body, vc, W-pad-22-measure(v, f.body), y, h); svgAt(root, W-pad-7-6, y+h/2-6, 12, 12, ICON.chev(vc, 5, o.sched?1:0, 1.6)); M('sched', y, h); y += h;
    if (o.sched) {
      radio('w0','Always',null,false,true); if (o.lowLight !== 'hidden') radio('w1','In low light','needs a light sensor',false,false); radio('w2','Sunset to sunrise',null,true,true); radio('w3','Set hours',null,false,true);
      h = R.note; txt(root, 'Sunset 15:58, sunrise 07:36', f.tiny, C.muted, pad+28, y, h); txt(root, 'London', f.tiny, C.muted, W-pad-measure('London', f.tiny), y, h); M('note', y, h); y += h;
      h = R.step; txt(root, 'Start early, end late by', f.small, C.muted, pad+28, y, h); stepper(root, W-pad-(18+38+18)+6, y, h, '30 min', C, f, st('step')); M('step', y, h); y += h; y += 4;
    }
    div();
  }
  h = R.disc; if (st('more')) hoverFill(root, W, y, h, st('more')==='pressed'?C.pressed:C.hover, T.radiusSmall[0]);
  txt(root, 'More options', f.body, C.text, pad, y, h); svgAt(root, W-pad-7-6, y+h/2-6, 12, 12, ICON.chev(C.muted, 5, o.more?1:0, 1.6)); M('more', y, h); y += h;
  if (o.more) {
    h = R.dim; txt(root, 'Dim rest of screen', f.body, C.text, pad, y, h); slider(root, W-pad-130, W-pad, y+h/2, 35, T.dim, C); M('dim', y, h); y += h;
    const sw = (id, label, note, on, en) => { const h = rowSwitch(root, T, C, y, label, note, on, en); M(id, y, h); y += h; };
    sw('boost', 'Boost screen brightness', 'Not supported by this screen', false, false);
    sw('recede', 'Recede from pointer', null, true, true);
    sw('capture', 'Hide from screen sharing', 'Also hidden from screenshots', true, true);
    sw('startup', 'Start with Windows', null, false, true);
    if (o.screenOpen) { const y0 = y; y += rowDisclosure(root, T, C, y, 'Screen', 'Main screen', true, null, 'action'); y += rowOption(root, T, C, y, 's0', 'Main screen', '2560 × 1440', true, true); y += rowOption(root, T, C, y, 's1', 'Screen 2', '1920 × 1080', false, true); M('screen', y0, T.row.disc); y += 4; } else {
    h = R.screen; if (st('screen')) hoverFill(root, W, y, h, C.hover, T.radiusSmall[0]); txt(root, 'Screen', f.body, C.text, pad, y, h); const sv = 'Main screen', sc = C[T.screenValue];
    if (T.screenValue === T.schedValue) { txt(root, sv, f.body, sc, W-pad-22-measure(sv, f.body), y, h); svgAt(root, W-pad-7-6, y+h/2-6, 12, 12, ICON.chev(sc, 5, 0, 1.6)); }
    else { txt(root, sv, f.body, sc, W-pad-14-measure(sv, f.body), y, h); svgAt(root, W-pad-5-6, y+h/2-6, 12, 12, ICON.chev(sc, 4, 0, 1.5)); }
    M('screen', y, h); y += h; y += 4; }
  }
  div();
  h = R.footer; txt(root, 'Ctrl+Alt+L turns it on or off', f.tiny, C.muted, pad, y, h); const qw = measure('Quit', f.semi);
  if (st('quit')) root.appendChild(el('div', `position:absolute;left:${W-pad-qw-10}px;top:${y+7}px;width:${qw+20}px;height:${h-14}px;border-radius:${T.radiusSmall[2]}px;background:${st('quit')==='pressed'?C.pressed:C.hover}`));
  txt(root, 'Quit', f.semi, C.danger, W-pad-qw, y, h, 600); M('quit', y, h); y += h;
  root.style.height = Math.ceil(y) + 'px';
  root._marks = marks; return root;
}
function stepper(parent, x, y, h, value, C, f, hot, limit) {
  const cw = 18, tw = measure(value, f.body), vw = Math.max(tw, 34) + 4;
  if (hot) parent.appendChild(el('div', `position:absolute;left:${x+cw+vw}px;top:${y+4}px;width:${cw}px;height:${h-8}px;border-radius:5px;background:${hot==='pressed'&&C.pressed?C.pressed:C.hover}`));
  svgAt(parent, x, y, cw, h, ICON.chev(limit==='-'?C.disabled:C.action, 4, 2, 1.5)); txt(parent, value, f.body, C.text, x+cw+(vw-tw)/2, y, h); svgAt(parent, x+cw+vw, y, cw, h, ICON.chev(limit==='+'?C.disabled:C.action, 4, 0, 1.5));
}
let _m; function measure(t, size, w) { _m = _m || document.createElement('canvas').getContext('2d'); _m.font = `${w||400} ${size}px 'Segoe UI','Inter',system-ui,sans-serif`; return _m.measureText(t).width; }

function pill(hot) { const p = el('div', `position:relative;width:48px;height:22px;border-radius:11px;background:rgba(22,22,26,${hot==='pressed'?1:hot?.89:.66})`); svgAt(p, 0, 0, 48, 22, ICON.sun('rgba(255,255,255,.96)', 3.3, 1.65)); return p; }
function badge(n, color) { return el('div', `width:22px;height:22px;border-radius:50%;background:${color||'#E0464E'};color:#fff;font:700 12px/22px system-ui,sans-serif;text-align:center;flex:none`, String(n)); }
function withMarks(c, side) { const wrap = el('div', 'position:relative;display:inline-block'); wrap.appendChild(c); document.body.appendChild(wrap); for (const [n, y] of c._marks) { const b = badge(n); b.style.cssText += `;position:absolute;top:${y-11}px;${side==='left'?'left:-32px':'right:-32px'}`; wrap.appendChild(b); } return wrap; }
