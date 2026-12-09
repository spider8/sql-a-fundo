// Extrai dos dois artefatos o conteúdo que o app desenha de forma nativa.
//   node tools/extract.mjs
// Lê tools/sources/sql-a-fundo.html (o guia) e tools/sources/playground-de-sql.html (os
// exercícios) e grava em Resources/:
//   guide.json      partes, capítulos, seções e blocos do guia
//   labs.json       as gravações dos laboratórios de concorrência
//   exercises.json  os exercícios do playground, com módulos e trechos do manual
//   database.json   bootstrap, seed, setups dos capítulos, esquema e o diagrama da loja
//
// Texto corrido continua como HTML simples (o app lê esse subconjunto com RichText). As figuras
// em SVG saem prontas para o NSImage: classes viram atributos com as cores do tema escuro e as
// setas (marker-end, que o CoreSVG não desenha) viram triângulos.
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { adapt } from './native.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
// O guia foi escrito para o PGlite; `adapt` troca o que é falso no PostgreSQL que o app sobe.
const guideHTML = adapt(readFileSync(join(root, 'tools/sources/sql-a-fundo.html'), 'utf8'));
const playHTML = readFileSync(join(root, 'tools/sources/playground-de-sql.html'), 'utf8');

// ---------- árvore HTML mínima ----------

const VOID = new Set(['br', 'img', 'hr', 'input', 'meta', 'link', 'source', 'wbr']);

function parseHTML(src) {
  const rootNode = { tag: '#root', attrs: {}, children: [] };
  const stack = [rootNode];
  const re = /<!--[\s\S]*?-->|<\/([a-zA-Z0-9]+)\s*>|<([a-zA-Z][a-zA-Z0-9-]*)((?:\s+[^\s=>\/]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+))?)*)\s*(\/?)>|([^<]+|<)/g;
  let m;
  while ((m = re.exec(src))) {
    const top = stack[stack.length - 1];
    if (m[0].startsWith('<!--')) continue;
    if (m[1]) {
      const tag = m[1].toLowerCase();
      const at = stack.map((n) => n.tag).lastIndexOf(tag);
      if (at > 0) stack.length = at;
    } else if (m[2]) {
      const tag = m[2].toLowerCase();
      const node = { tag, attrs: parseAttrs(m[3]), children: [] };
      top.children.push(node);
      if (!m[4] && !VOID.has(tag)) stack.push(node);
    } else {
      top.children.push({ tag: '#text', text: m[5] });
    }
  }
  return rootNode;
}

function parseAttrs(s) {
  const attrs = {};
  const re = /([^\s=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?/g;
  let m;
  while ((m = re.exec(s))) attrs[m[1]] = m[2] ?? m[3] ?? m[4] ?? '';
  return attrs;
}

const classes = (n) => (n.attrs?.class || '').split(/\s+/).filter(Boolean);
const hasClass = (n, c) => classes(n).includes(c);
const elements = (n) => n.children.filter((c) => c.tag !== '#text');

function find(n, pred) {
  for (const c of n.children || []) {
    if (c.tag === '#text') continue;
    if (pred(c)) return c;
    const r = find(c, pred);
    if (r) return r;
  }
  return null;
}

function findAll(n, pred, out = []) {
  for (const c of n.children || []) {
    if (c.tag === '#text') continue;
    if (pred(c)) out.push(c);
    findAll(c, pred, out);
  }
  return out;
}

const byClass = (n, c) => find(n, (x) => hasClass(x, c));

function decode(s) {
  return s
    .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    .replace(/&nbsp;/g, ' ').replace(/&rarr;/g, '→').replace(/&middot;/g, '·')
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(+d))
    .replace(/&amp;/g, '&');
}

const textOf = (n) => (n.tag === '#text' ? decode(n.text) : n.children.map(textOf).join(''));
const clean = (s) => s.replace(/\s+/g, ' ').trim();

function serialize(n) {
  if (n.tag === '#text') return n.text;
  const attrs = Object.entries(n.attrs).map(([k, v]) => ` ${k}="${v}"`).join('');
  if (VOID.has(n.tag)) return `<${n.tag}${attrs}>`;
  return `<${n.tag}${attrs}>${n.children.map(serialize).join('')}</${n.tag}>`;
}

const inner = (n) => (n ? n.children.map(serialize).join('') : '');
// O app só entende as tags de texto: o resto sai sem atributos, para não pesar.
const prose = (html) => html.replace(/<(\/?)([a-z0-9]+)(\s[^>]*)?>/gi, (all, slash, tag, attrs) => {
  tag = tag.toLowerCase();
  if (tag === 'a') return slash ? '</a>' : `<a href="${/href="([^"]*)"/.exec(attrs || '')?.[1] ?? ''}">`;
  return `<${slash}${tag}>`;
}).trim();

const slug = (s) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

// ---------- blocos do guia ----------

function codeText(pre) {
  const code = find(pre, (n) => n.tag === 'code') ?? pre;
  return textOf(code).replace(/^\n/, '').replace(/\s+$/, '');
}

function table(t) {
  const thead = find(t, (n) => n.tag === 'thead');
  const head = thead ? findAll(thead, (n) => n.tag === 'th').map((th) => prose(inner(th))) : [];
  const rows = findAll(t, (n) => n.tag === 'tr' && !(thead && find(thead, (x) => x === n)))
    .map((tr) => elements(tr).map((cell) => prose(inner(cell))));
  return { type: 'table', head, rows };
}

function example(el) {
  return {
    type: 'example',
    id: el.attrs.id,
    title: clean(textOf(byClass(el, 'x-title') ?? { tag: '#text', text: '' })),
    sql: codeText(byClass(el, 'x-src')),
    mode: el.attrs['data-mode'] || 'rollback',
    autorun: el.attrs['data-autorun'] === '1',
    expectError: el.attrs['data-expect-error'] || null,
    continueOnError: el.attrs['data-continue'] === '1',
  };
}

function exercise(el, chapter) {
  const get = (c) => { const n = byClass(el, c); return n ? codeText(n) : ''; };
  const tpl = (c) => find(el, (n) => n.tag === 'template' && hasClass(n, c));
  const hintsTpl = tpl('x-hints');
  const explainTpl = tpl('x-explain');
  return {
    type: 'exercise',
    id: el.attrs.id,
    num: clean(textOf(byClass(el, 'x-ex-num'))),
    title: clean(textOf(byClass(el, 'x-ex-title'))),
    level: Number(el.attrs['data-level'] || 1),
    check: el.attrs['data-check'] || 'result',
    ordered: el.attrs['data-ordered'] === '1',
    names: el.attrs['data-names'] === '1',
    expect: el.attrs['data-expect'] ? el.attrs['data-expect'].split('|') : [],
    forbid: el.attrs['data-forbid'] ? el.attrs['data-forbid'].split('|') : [],
    expectError: el.attrs['data-expect-error'] || null,
    alsoResult: el.attrs['data-also-result'] === '1',
    task: prose(inner(byClass(el, 'x-task'))),
    starter: get('x-starter'),
    hints: hintsTpl ? findAll(hintsTpl, (n) => hasClass(n, 'x-hint')).map((h) => prose(inner(h))) : [],
    solution: get('x-solution'),
    verify: get('x-verify'),
    target: get('x-target'),
    explain: explainTpl ? blocks(explainTpl, chapter) : [],
  };
}

function quiz(el) {
  const why = find(el, (n) => n.tag === 'template' && hasClass(n, 'x-why'));
  return {
    type: 'quiz',
    id: el.attrs.id,
    label: clean(textOf(byClass(el, 'x-quiz-label') ?? { tag: '#text', text: 'Pergunta rápida' })),
    question: prose(inner(byClass(el, 'x-q'))),
    options: findAll(el, (n) => hasClass(n, 'x-opt')).map((o) => ({
      key: clean(textOf(byClass(o, 'x-opt-key'))),
      html: prose(inner(byClass(o, 'x-opt-text'))),
      correct: o.attrs['data-c'] === '1',
    })),
    why: why ? prose(inner(why)) : '',
  };
}

function blocks(container, chapter) {
  const out = [];
  const push = (b) => out.push(b);
  for (const el of elements(container)) {
    const cls = classes(el);
    if (el.tag === 'h2') continue;
    if (el.tag === 'h3' || el.tag === 'h4') {
      const text = clean(textOf(el));
      push({ type: 'heading', level: +el.tag[1], text, anchor: slug(text) });
    } else if (el.tag === 'p') {
      push({ type: 'prose', html: prose(`<p>${inner(el)}</p>`) });
    } else if (el.tag === 'ul' || el.tag === 'ol') {
      push({ type: 'prose', html: prose(serialize(el)) });
    } else if (el.tag === 'blockquote') {
      push({ type: 'quote', html: prose(inner(el)) });
    } else if (el.tag === 'dl') {
      const items = [];
      let term = null;
      for (const d of elements(el)) {
        if (d.tag === 'dt') term = prose(inner(d));
        else if (d.tag === 'dd') items.push({ term: term ?? '', html: prose(inner(d)) });
      }
      push({ type: 'definitions', items });
    } else if (el.tag === 'pre') {
      const code = find(el, (n) => n.tag === 'code');
      push({ type: 'code', lang: code?.attrs['data-lang'] ?? '', caption: null, text: codeText(el) });
    } else if (el.tag === 'table') {
      push(table(el));
    } else if (el.tag === 'figure' && cls.includes('x-static')) {
      const pre = find(el, (n) => n.tag === 'pre');
      const code = find(el, (n) => n.tag === 'code');
      const cap = find(el, (n) => n.tag === 'figcaption');
      push({ type: 'code', lang: code?.attrs['data-lang'] ?? '', caption: cap ? clean(textOf(cap)) : null, text: codeText(pre) });
    } else if (el.tag === 'figure') {
      const svg = find(el, (n) => n.tag === 'svg');
      const cap = find(el, (n) => n.tag === 'figcaption');
      if (svg) push({ type: 'figure', svg: staticSVG(svg), label: svg.attrs['aria-label'] ?? null, caption: cap ? prose(inner(cap)) : null });
      else if (find(el, (n) => n.tag === 'table')) push(table(find(el, (n) => n.tag === 'table')));
      else throw new Error(`figura sem svg em ${chapter}`);
    } else if (el.tag === 'aside' && cls.includes('callout')) {
      const kind = (cls.find((c) => c.startsWith('callout-')) || 'callout-note').slice(8);
      push({
        type: 'callout',
        kind,
        label: clean(textOf(byClass(el, 'callout-kind') ?? { tag: '#text', text: '' })),
        title: clean(textOf(byClass(el, 'callout-name') ?? { tag: '#text', text: '' })),
        blocks: blocks(byClass(el, 'callout-body') ?? el, chapter),
      });
    } else if (cls.includes('x-example')) {
      push(example(el));
    } else if (cls.includes('x-ex')) {
      push(exercise(el, chapter));
    } else if (cls.includes('x-quiz')) {
      push(quiz(el));
    } else if (cls.includes('x-lab')) {
      push({ type: 'lab', id: el.attrs['data-lab'], title: clean(textOf(byClass(el, 'x-lab-title'))) });
    } else if (el.tag === 'div' || el.tag === 'template') {
      out.push(...blocks(el, chapter));
    } else if (el.tag === 'hr' || el.tag === 'br') {
      continue;
    } else {
      throw new Error(`elemento sem bloco em ${chapter}: <${el.tag} class="${cls.join(' ')}">`);
    }
  }
  return out;
}

// ---------- SVG estático ----------

const C = {
  surface: '#1B1E22', ink: '#E2E8EE', ink2: '#C3CCD5', muted: '#8E9AA7', lineStrong: '#3A4652',
  accent: '#6DB3E4', accentSoft: '#163044', warm: '#E2A65A', warmSoft: '#33261A',
  good: '#66C18C', goodSoft: '#15301F', bad: '#EF7F7F', badSoft: '#3A1C1E',
};
const UI = { 'font-family': 'Helvetica Neue' };
const MONO = { 'font-family': 'Menlo' };
const STYLE = {
  'd-box': { fill: C.surface, stroke: C.lineStrong, 'stroke-width': 1.2 },
  'd-box-accent': { fill: C.accentSoft, stroke: C.accent, 'stroke-width': 1.2 },
  'd-box-warm': { fill: C.warmSoft, stroke: C.warm, 'stroke-width': 1.2 },
  'd-box-good': { fill: C.goodSoft, stroke: C.good, 'stroke-width': 1.2 },
  'd-box-bad': { fill: C.badSoft, stroke: C.bad, 'stroke-width': 1.2 },
  'd-line': { stroke: C.ink2, 'stroke-width': 1.3, fill: 'none' },
  'd-line-muted': { stroke: C.lineStrong, 'stroke-width': 1.2, fill: 'none' },
  'd-text': { ...UI, fill: C.ink, 'font-size': 13 },
  'd-text-muted': { ...UI, fill: C.muted, 'font-size': 12 },
  'd-text-mono': { ...MONO, fill: C.ink, 'font-size': 12 },
  'd-text-accent': { ...UI, fill: C.accent, 'font-size': 13, 'font-weight': 600 },
  'd-fill-accent': { fill: C.accent },
  'd-fill-muted': { fill: C.lineStrong },
};
const VARS = {
  '--surface': C.surface, '--ink': C.ink, '--ink-2': C.ink2, '--muted': C.muted, '--line-strong': C.lineStrong,
  '--accent': C.accent, '--accent-soft': C.accentSoft, '--warm': C.warm, '--warm-soft': C.warmSoft,
  '--good': C.good, '--good-soft': C.goodSoft, '--bad': C.bad, '--bad-soft': C.badSoft,
};
const resolveVars = (v) => String(v).replace(/var\((--[a-z0-9-]+)\)/g, (_, name) => VARS[name] ?? (() => { throw new Error(`variável ${name}`); })());

function staticSVG(svg) {
  const styled = (n, inherited) => {
    if (n.tag === '#text') return n;
    const attrs = {};
    for (const c of classes(n)) {
      if (STYLE[c]) Object.assign(attrs, STYLE[c]);
      else throw new Error(`classe de SVG sem estilo: ${c}`);
    }
    for (const [k, v] of Object.entries(n.attrs)) {
      if (['class', 'role', 'aria-label', 'pointer-events', 'id'].includes(k)) continue;
      if (k === 'style') {
        for (const decl of v.split(';').filter((d) => d.trim())) {
          const [prop, val] = decl.split(':').map((x) => x.trim());
          attrs[prop] = resolveVars(val).replace(/px$/, '');
        }
      } else attrs[k] = resolveVars(v);
    }
    const node = { tag: n.tag, attrs, children: [] };
    const style = { ...inherited, ...attrs };
    for (const c of n.children) {
      if (c.tag === 'defs') continue;
      node.children.push(styled(c, style));
      if (c.tag !== '#text' && c.attrs['marker-end']) {
        const childStyle = { ...style, ...Object.assign({}, ...classes(c).map((k) => STYLE[k] ?? {})) };
        node.children.push(arrowhead(c, childStyle));
      }
    }
    delete node.attrs['marker-end'];
    return node;
  };

  const out = styled(svg, {});
  const [, , w, h] = svg.attrs.viewBox.split(/\s+/).map(Number);
  out.attrs = { xmlns: 'http://www.w3.org/2000/svg', viewBox: svg.attrs.viewBox, width: w, height: h, ...out.attrs };
  return serialize(out).replace(/>\s+</g, '><');
}

// O fim de uma linha ou caminho e a direção da última perna: onde o marker-end poria a ponta.
// Curvas (C, Q) contam pelo último ponto de controle.
function ending(n) {
  if (n.tag === 'line') {
    const [x1, y1, x2, y2] = ['x1', 'y1', 'x2', 'y2'].map((k) => +n.attrs[k]);
    return { x: x2, y: y2, angle: Math.atan2(y2 - y1, x2 - x1) };
  }
  if (n.tag === 'path') {
    const tokens = n.attrs.d.match(/[MLHVCQmlhvcq]|-?\d*\.?\d+/g);
    let x = 0, y = 0, px = 0, py = 0, cmd = 'M', i = 0;
    while (i < tokens.length) {
      if (/[A-Za-z]/.test(tokens[i])) cmd = tokens[i++];
      const num = () => +tokens[i++];
      switch (cmd) {
        case 'M': case 'L': px = x; py = y; x = num(); y = num(); break;
        case 'm': case 'l': px = x; py = y; x += num(); y += num(); break;
        case 'H': px = x; py = y; x = num(); break;
        case 'h': px = x; py = y; x += num(); break;
        case 'V': px = x; py = y; y = num(); break;
        case 'v': px = x; py = y; y += num(); break;
        case 'C': num(); num(); px = num(); py = num(); x = num(); y = num(); break;
        case 'Q': px = num(); py = num(); x = num(); y = num(); break;
        case 'c': { num(); num(); const cx = x + num(), cy = y + num(); px = cx; py = cy; x += num(); y += num(); break; }
        case 'q': { const cx = x + num(), cy = y + num(); px = cx; py = cy; x += num(); y += num(); break; }
        default: throw new Error(`comando de path ${cmd}`);
      }
    }
    return { x, y, angle: Math.atan2(y - py, x - px) };
  }
  throw new Error(`marker-end em <${n.tag}>`);
}

function arrowhead(n, style) {
  const { x, y, angle } = ending(n);
  // markerWidth 7 num viewBox de 10, em unidades de stroke-width; a ponta em (9, 5).
  const s = 0.7 * Number(style['stroke-width'] ?? 1);
  const cos = Math.cos(angle), sin = Math.sin(angle);
  const pt = ([px, py]) => {
    const dx = (px - 9) * s, dy = (py - 5) * s;
    return `${(x + dx * cos - dy * sin).toFixed(2)} ${(y + dx * sin + dy * cos).toFixed(2)}`;
  };
  return { tag: 'path', attrs: { d: `M${pt([0, 0])}L${pt([10, 5])}L${pt([0, 10])}Z`, fill: style.stroke ?? C.ink2 }, children: [] };
}

// ---------- guia ----------

const dataJSON = (html, id) => {
  const m = new RegExp(`<script type="application/json" id="${id}">([\\s\\S]*?)</script>`).exec(html);
  if (!m) throw new Error(`#${id} não encontrado`);
  return JSON.parse(m[1]);
};

const GUIDE = dataJSON(guideHTML, 'guide-data');
const doc = parseHTML(guideHTML);
const sectionsById = new Map(findAll(doc, (n) => n.tag === 'section' && hasClass(n, 'sec')).map((s) => [s.attrs.id, s]));

const partOf = {};
GUIDE.parts.forEach((p, i) => p.chapters.forEach((c) => { partOf[c] = i; }));

const chapters = GUIDE.chapters.map((c) => ({
  id: c.id,
  num: c.num,
  title: c.title,
  lede: typeof c.lede === 'string' ? c.lede : '',
  part: partOf[c.id],
  sections: c.sections.map((s) => {
    const node = sectionsById.get(s.id);
    if (!node) throw new Error(`seção ${s.id} não encontrada`);
    return { id: s.id, title: s.title, blocks: blocks(node, c.id) };
  }),
}));

const parts = GUIDE.parts.map((p) => ({ roman: p.roman, title: p.title, chapters: p.chapters }));
writeFileSync(join(root, 'Resources/guide.json'), JSON.stringify({ parts, chapters }));
writeFileSync(join(root, 'Resources/labs.json'), JSON.stringify(GUIDE.labs));

// ---------- playground ----------

const PLAY = dataJSON(playHTML, 'data');
const exScript = /<script>(\/\* ===== Exercícios[\s\S]*?)<\/script>/.exec(playHTML);
if (!exScript) throw new Error('script dos exercícios não encontrado');
const mod = { exports: {} };
new Function('module', exScript[1])(mod);
const { MODULES, EXERCISES } = mod.exports;

const exercises = EXERCISES.map((e) => ({
  id: e.id,
  module: e.mod,
  title: e.title,
  concept: e.concept,
  manual: e.manual,
  summary: e.summary,
  cols: e.cols ?? null,
  ordered: !!e.ordered,
  hints: e.hints,
  starter: e.starter,
  solution: e.solution,
  searchPath: e.sp ?? 'public',
  needs: e.needs ?? [],
  prep: e.prep ?? '',
  limitMs: e.limit ?? 3000,
  forbid: (e.forbid ?? []).map((f) => ({ pattern: f.re, message: f.msg })),
  traps: (e.traps ?? []).map((t) => ({ on: t.on, pattern: t.re ?? null, message: t.msg })),
  tests: e.tests.map((t) => ({
    name: t.n,
    detail: t.d ?? null,
    check: t.check ?? 'rows',
    setup: t.setup ?? '',
    verify: t.verify ?? null,
    ordered: t.ordered ?? (t.check === 'state' ? false : !!e.ordered),
    names: t.names ?? true,
    sql: t.sql ?? null,
    expect: t.expect ?? null,
    target: t.target ?? null,
    has: t.has ?? [],
    hasText: t.hasText ?? null,
    not: t.not ?? [],
    notText: t.notText ?? null,
    max: t.max ?? null,
  })),
}));

writeFileSync(join(root, 'Resources/exercises.json'), JSON.stringify({ modules: MODULES, exercises }));

// ---------- banco ----------

const setups = Object.fromEntries(GUIDE.chapters.filter((c) => c.setup).map((c) => [c.id, c.setup]));
const schema = Object.entries(PLAY.schema).map(([key, t]) => ({
  key,
  name: t.name,
  schema: t.schema,
  rows: t.rows,
  columns: t.columns,
}));
const erNode = find(parseHTML(GUIDE.erSvg), (n) => n.tag === 'svg');

writeFileSync(join(root, 'Resources/database.json'), JSON.stringify({
  bootstrap: GUIDE.bootstrap,
  seed: GUIDE.seed,
  extensions: GUIDE.extensions,
  setups,
  schema,
  er: staticSVG(erNode),
}));

const kinds = {};
const count = (bs) => { for (const b of bs) { kinds[b.type] = (kinds[b.type] ?? 0) + 1; if (b.blocks) count(b.blocks); if (b.explain) count(b.explain); } };
for (const ch of chapters) for (const s of ch.sections) count(s.blocks);
console.log(`${chapters.length} capítulos, ${chapters.reduce((n, c) => n + c.sections.length, 0)} seções:`, Object.entries(kinds).map(([k, v]) => `${k} ${v}`).join(', '));
console.log(`${exercises.length} exercícios em ${MODULES.length} módulos; ${Object.keys(GUIDE.labs).length} labs; ${Object.keys(setups).length} setups de capítulo`);
