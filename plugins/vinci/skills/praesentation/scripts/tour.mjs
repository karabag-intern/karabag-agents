#!/usr/bin/env node
// Guided tours ("Rundgang") for Vinci presentations and videos: real software, step by step.
//
// One file describes a tour: <name>.tour.json (see references/rundgang.md).
// Web software with a "start" address is recorded by this script in its own browser
// profile, so the user keeps working. Everything else (desktop programs, sites that
// block automated browsers) is recorded by Claude/Codex with their own tools, which
// fill in the same file. `build` turns a tour into slides of the content file.
//
// Usage:
//   node tour.mjs login  <url>               visible window: the user signs in once, then closes it
//   node tour.mjs look   <tour.json> [n]     play the web tour up to step n, list what can be clicked
//   node tour.mjs record <tour.json>         record the web tour: picture + target of every step
//   node tour.mjs sheet  <tour.json>         one overview picture of all steps (privacy check)
//   node tour.mjs build  <content.html>      expand every <!-- kp:tour file.tour.json --> into slides
// Exit codes: 0 ok, 1 error, 2 usage, 3 no browser or Node too old, 4 a step was not found.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';

const PLAYWRIGHT = '1.64.0';
const VIEWPORT = { width: 1280, height: 800 }; // shown at about 85 % in a 16:9 video: sharp and legible
const HOME = path.join(os.homedir(), '.karabag-present');
const PROFILE = path.join(HOME, 'browser');

// Errors unwind through the finally blocks (browsers close), then end with their exit code.
const fail = (msg, code = 1) => { throw Object.assign(new Error(msg), { kpCode: code }); };
const [cmd, arg, extra] = process.argv.slice(2);
if (!['login', 'look', 'record', 'sheet', 'build'].includes(cmd) || !arg) {
  console.error('Usage: node tour.mjs login <url> | look <tour.json> [n] | record <tour.json> | sheet <tour.json> | build <content.html>');
  process.exit(2);
}
if (Number(process.versions.node.split('.')[0]) < 18) { console.error('Rundgänge brauchen Node 18 oder neuer.'); process.exit(3); }

// ---------- browser: the installed Chrome or Edge, driven by a pinned playwright-core
async function playwright() {
  let dir = process.env.KARABAG_PRESENT_PLAYWRIGHT;
  if (!dir) {
    const base = path.join(HOME, 'node');
    dir = path.join(base, 'node_modules', 'playwright-core');
    const have = fs.existsSync(path.join(dir, 'package.json')) && JSON.parse(fs.readFileSync(path.join(dir, 'package.json'), 'utf8')).version;
    if (have !== PLAYWRIGHT) {
      console.error('Einmalig: Browser-Steuerung wird eingerichtet …');
      fs.mkdirSync(base, { recursive: true });
      // npm runs through the node that runs this script: no shell, paths with spaces are safe.
      const args = ['install', '--prefix', base, `playwright-core@${PLAYWRIGHT}`, '--no-audit', '--no-fund', '--no-update-notifier', '--loglevel=error'];
      const cli = path.join(path.dirname(process.execPath), process.platform === 'win32' ? '' : '../lib', 'node_modules/npm/bin/npm-cli.js');
      try {
        if (fs.existsSync(cli)) execFileSync(process.execPath, [cli, ...args], { stdio: 'inherit' });
        else execFileSync('npm', args, { stdio: 'inherit' });
      } catch { fail('Browser-Steuerung ließ sich nicht einrichten (npm, Internet).', 3); }
    }
  }
  return (await import(pathToFileURL(path.join(dir, 'index.mjs')).href)).chromium;
}
// Recording runs in a real browser window placed off screen: sites with bot protection
// treat it like the window the user signed in with, and the user's screen stays free.
async function open(chromium, persistent, visible) {
  const hidden = !visible && process.env.KARABAG_PRESENT_HEADED !== '1';
  const opts = { headless: false, viewport: VIEWPORT, deviceScaleFactor: 2, locale: 'de-DE', args: hidden ? ['--window-position=-2400,-2400'] : [] };
  let last;
  for (const channel of ['chrome', 'msedge', undefined]) {
    try {
      if (!persistent) return await chromium.launch({ headless: true, channel });
      return await chromium.launchPersistentContext(PROFILE, { ...opts, channel });
    } catch (e) { last = e; }
  }
  if (/ProcessSingleton|already in use|lock/i.test(String(last))) fail('Das Rundgang-Fenster ist noch offen. Bitte schließen und erneut versuchen.', 3);
  fail(`Kein Chrome oder Edge gefunden. Bitte Google Chrome oder Microsoft Edge installieren.\n${String(last).split('\n')[0]}`, 3);
}

// ---------- the tour file
const readTour = file => {
  if (!fs.existsSync(file)) fail(`Rundgang nicht gefunden: ${file}`, 2);
  let tour;
  // Windows editors may write a byte order mark in front of the JSON.
  try { tour = JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '')); } catch (e) { fail(`${file} ist kein gültiges JSON: ${e.message}`); }
  if (!Array.isArray(tour.steps) || !tour.steps.length) fail(`${file}: es fehlen "steps".`);
  tour.steps.forEach((s, i) => { if (!['click', 'type', 'show', 'end'].includes(s.do)) fail(`${file}, Schritt ${i + 1}: "do" muss click, type, show oder end sein.`); });
  return tour;
};
const writeTour = (file, tour) => fs.writeFileSync(file, JSON.stringify(tour, null, 2) + '\n');
const shotsDir = file => file.replace(/\.tour\.json$|\.json$/, '') + '.shots';
const frameOf = tour => (tour.frame === 'window' ? 'window' : 'browser');

// ---------- web: find a target the way a person describes it
const SELECTOR = /^(role|text|css|xpath|id|data-testid|internal:[a-z-]+)=|^[#.[]/;
async function locate(page, target, timeout = 8000) {
  const t = String(target || '');
  const ways = SELECTOR.test(t) ? [page.locator(t)] : [
    ...['button', 'link', 'menuitem', 'tab', 'option', 'checkbox', 'radio', 'textbox', 'combobox', 'searchbox'].map(r => page.getByRole(r, { name: t })),
    page.getByLabel(t), page.getByPlaceholder(t), page.getByText(t),
  ];
  const until = Date.now() + timeout;
  do {
    for (const w of ways) {
      const n = await w.count().catch(() => 0);
      for (let k = 0; k < n; k++) if (await w.nth(k).isVisible().catch(() => false)) return w.nth(k);
    }
    await page.waitForTimeout(250);
  } while (Date.now() < until);
  return null;
}
async function settle(page, wait) {
  await page.waitForLoadState('networkidle', { timeout: 4000 }).catch(() => {});
  if (typeof wait === 'number') await page.waitForTimeout(wait);
  else if (wait && !(await locate(page, wait, 20000))) console.error(`Hinweis: „${wait}“ ist nicht erschienen, es geht trotzdem weiter.`);
  await page.waitForTimeout(500);
}
// Personal data is blurred in the page itself before every picture: e-mail addresses,
// phone numbers, IBANs, plus everything the tour lists under "mask".
async function mask(page, list = []) {
  await page.evaluate(() => {
    const rx = /[\w.+-]+@[\w-]+\.[\w.-]{2,}|\b[A-Z]{2}\d{2}(?:\s?[\dA-Z]{4}){3,7}\b|(?:\+\d{2}|\b0\d{2,4})[\s/-]?\d{3,}(?:[\s-]?\d{2,})*/;
    const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let n = walk.nextNode(); n; n = walk.nextNode()) if (rx.test(n.nodeValue) && n.parentElement) n.parentElement.style.filter = 'blur(8px)';
    for (const f of document.querySelectorAll('input, textarea')) if (rx.test(f.value)) f.style.filter = 'blur(8px)';
  });
  for (const m of list) {
    const loc = SELECTOR.test(m) ? page.locator(m) : page.getByText(m);
    await loc.evaluateAll(els => els.forEach(e => { e.style.filter = 'blur(8px)'; })).catch(() => {});
  }
}
async function elements(page) {
  return page.evaluate(() => {
    const sel = 'a[href], button, input:not([type=hidden]), textarea, select, [role=button], [role=link], [role=menuitem], [role=tab], [role=option], [role=checkbox], [contenteditable=true], [aria-label]';
    const seen = new Set(), out = [];
    for (const e of document.querySelectorAll(sel)) {
      const r = e.getBoundingClientRect();
      if (r.width < 4 || r.height < 4 || r.bottom < 0 || r.top > innerHeight || getComputedStyle(e).visibility === 'hidden') continue;
      const name = (e.getAttribute('aria-label') || e.innerText || e.getAttribute('placeholder') || e.getAttribute('title') || e.value || '').trim().replace(/\s+/g, ' ').slice(0, 60);
      const role = e.getAttribute('role') || (e.isContentEditable ? 'textbox' : e.tagName.toLowerCase());
      const key = role + name;
      if (!name || seen.has(key)) continue;
      seen.add(key);
      out.push(`${role} "${name}"`);
    }
    return out;
  });
}
async function showElements(page, file, why) {
  const look = file.replace(/\.tour\.json$|\.json$/, '') + '.look.png';
  await page.screenshot({ path: look, scale: 'css' });
  if (why) console.error(why);
  console.log(`Bild der Seite: ${look}\nAdresse: ${page.url()}\nKlickbar (für "target" den Namen in Anführungszeichen nehmen):`);
  for (const [i, e] of (await elements(page)).entries()) console.log(`  ${i + 1}. ${e}`);
}

async function playWeb(file, upto, record) {
  const tour = readTour(file);
  if (!tour.start) fail(`${file}: es fehlt "start" (Adresse der ersten Seite). Ohne Adresse nimmt Claude/Codex die Bilder selbst auf.`, 2);
  const chromium = await playwright();
  const ctx = await open(chromium, true, false);
  const page = ctx.pages()[0] || await ctx.newPage();
  const dir = shotsDir(file);
  try {
    await page.goto(tour.start, { waitUntil: 'domcontentloaded', timeout: 45000 }).catch(e => fail(`Seite nicht erreichbar: ${String(e).split('\n')[0]}`));
    if (record) { fs.rmSync(dir, { recursive: true, force: true }); fs.mkdirSync(dir, { recursive: true }); }
    const steps = upto ? tour.steps.slice(0, upto) : tour.steps;
    for (const [i, s] of steps.entries()) {
      await settle(page, s.wait);
      let loc = null;
      if (s.do !== 'end') {
        loc = await locate(page, s.target);
        if (!loc) { await showElements(page, file, `Schritt ${i + 1}: „${s.target}“ nicht gefunden.`); process.exitCode = 4; return; }
        await loc.scrollIntoViewIfNeeded().catch(() => {});
      }
      if (s.do === 'type') { await loc.click(); await loc.fill(String(s.value ?? '')); await page.waitForTimeout(300); }
      if (record) {
        await mask(page, tour.mask);
        const shot = path.join(dir, String(i + 1).padStart(2, '0') + '.png');
        await page.screenshot({ path: shot });
        const b = loc && await loc.boundingBox();
        s.shot = path.relative(path.dirname(file), shot).split(path.sep).join('/');
        s.box = b ? [b.x, b.y, b.width, b.height].map(v => Math.round(v * 2)) : null;
        s.url = page.url().replace(/^https?:\/\/(www\.)?/, '').replace(/[?#].*$/, '').replace(/\/$/, '');
        console.log(`Schritt ${i + 1} aufgenommen: ${s.do}${s.target ? ` „${s.target}“` : ''}`);
      }
      if (s.do === 'click') await loc.click();
      if (s.do === 'type' && s.then) await page.keyboard.press(s.then);
    }
    if (record) {
      writeTour(file, tour);
      console.log(`Aufnahme fertig: ${steps.length} Schritte in ${dir}`);
    } else {
      await settle(page);
      await showElements(page, file);
    }
  } finally { await ctx.close(); }
  if (record) await sheet(file);
}

// ---------- pictures: blur boxes burned into the pixels, re-encoded small and sharp
async function withPage(fn) {
  const browser = await open(await playwright(), false, false);
  try { return await fn(await browser.newPage()); } finally { await browser.close(); }
}
const dataUrl = f => `data:image/${/\.jpe?g$/i.test(f) ? 'jpeg' : /\.webp$/i.test(f) ? 'webp' : 'png'};base64,${fs.readFileSync(f).toString('base64')}`;
function stepFile(file, s, i) {
  if (!s.shot) fail(`${file}, Schritt ${i + 1}: es fehlt "shot" (Bild des Schritts). Mit "start": erst „record“ ausführen.`);
  const f = path.resolve(path.dirname(file), s.shot);
  if (!fs.existsSync(f)) fail(`${file}, Schritt ${i + 1}: Bild nicht gefunden: ${f}`);
  return f;
}
async function encode(page, src, blur, box) {
  return page.evaluate(async ({ src, blur, box }) => {
    const img = new Image();
    img.src = src;
    await img.decode();
    const c = document.createElement('canvas');
    c.width = img.naturalWidth; c.height = img.naturalHeight;
    const g = c.getContext('2d');
    g.drawImage(img, 0, 0);
    for (const [x, y, w, h] of blur || []) {
      // Pixelate, then blur: the content is gone from the file, not only hidden.
      const k = 18, sw = Math.max(1, Math.round(w / k)), sh = Math.max(1, Math.round(h / k));
      const t = document.createElement('canvas'); t.width = sw; t.height = sh;
      t.getContext('2d').drawImage(c, x, y, w, h, 0, 0, sw, sh);
      g.save(); g.beginPath(); g.rect(x, y, w, h); g.clip(); g.imageSmoothingEnabled = true; g.filter = 'blur(6px)';
      g.drawImage(t, 0, 0, sw, sh, x - 8, y - 8, w + 16, h + 16); g.restore();
    }
    const bad = box && (box[0] < 0 || box[1] < 0 || box[0] + box[2] > c.width + 2 || box[1] + box[3] > c.height + 2);
    return { url: c.toDataURL('image/webp', 0.88), w: c.width, h: c.height, bad };
  }, { src, blur, box });
}

async function sheet(file) {
  const tour = readTour(file);
  const files = tour.steps.map((s, i) => stepFile(file, s, i));
  const out = file.replace(/\.tour\.json$|\.json$/, '') + '.schritte.png';
  await withPage(async page => {
    const cells = [];
    for (const [i, s] of tour.steps.entries()) {
      const p = await encode(page, dataUrl(files[i]), s.blur, s.box);
      const pct = s.box ? s.box.map((v, k) => (v / (k % 2 ? p.h : p.w)) * 100) : null;
      cells.push(`<figure><div class="pic"><img src="${p.url}">${pct ? `<i style="left:${pct[0]}%;top:${pct[1]}%;width:${pct[2]}%;height:${pct[3]}%"></i>` : ''}</div><figcaption><b>${i + 1}</b> ${String(s.text || '').replace(/<[^>]+>/g, '')}</figcaption></figure>`);
    }
    await page.setViewportSize({ width: 1600, height: 900 });
    await page.setContent(`<style>body{margin:0;padding:24px;background:#f5f2ee;font:16px/1.35 Arial,sans-serif;color:#2a2224;display:grid;grid-template-columns:repeat(3,1fr);gap:20px}figure{margin:0}.pic{position:relative}img{display:block;width:100%;border:1px solid #ddd5d0}i{position:absolute;border:3px solid #96172e;border-radius:6px}figcaption{margin-top:6px}b{color:#96172e}</style>${cells.join('')}`);
    await page.screenshot({ path: out, fullPage: true });
  });
  console.log(`Übersicht aller Schritte: ${out}`);
}

// ---------- build: tour file → tour slides in the content file
const esc = t => String(t).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
async function build(content) {
  if (!fs.existsSync(content)) fail(`Inhaltsdatei nicht gefunden: ${content}`, 2);
  let doc = fs.readFileSync(content, 'utf8');
  // A marker either stands alone (not yet built) or is directly followed by its closing marker.
  const tokens = [...doc.matchAll(/<!-- (\/?)kp:tour(?: (.+?))? -->/g)];
  const marks = [];
  tokens.forEach((t, k) => {
    if (t[1]) return;
    if (!t[2]) fail('Rundgang-Marker ohne Dateinamen: <!-- kp:tour name.tour.json -->.');
    const close = tokens[k + 1] && tokens[k + 1][1] ? tokens[k + 1] : null;
    marks.push({ name: t[2].trim(), from: t.index, to: close ? close.index + close[0].length : t.index + t[0].length });
  });
  if (!marks.length) fail('Kein Rundgang in der Inhaltsdatei: an der Stelle <!-- kp:tour name.tour.json --> einsetzen.');
  const parts = await withPage(async page => {
    const out = [];
    for (const m of marks) {
      const file = path.resolve(path.dirname(content), m.name);
      const run = path.basename(m.name).replace(/\.tour\.json$|\.json$/, '').replace(/[^\w-]+/g, '-');
      const tour = readTour(file);
      const frame = frameOf(tour);
      const sections = [];
      for (const [i, s] of tour.steps.entries()) {
        if (!s.text) fail(`${file}, Schritt ${i + 1}: es fehlt "text" (Überschrift des Schritts).`);
        if (s.do !== 'end' && !s.box) fail(`${file}, Schritt ${i + 1}: es fehlt "box" (Ziel des Klicks in Bildpunkten).`);
        const p = await encode(page, dataUrl(stepFile(file, s, i)), s.blur, s.box);
        if (p.bad) fail(`${file}, Schritt ${i + 1}: "box" liegt außerhalb des Bildes (${p.w} × ${p.h}).`);
        const pct = s.box ? s.box.map((v, k) => Math.round((v / (k % 2 ? p.h : p.w)) * 10000) / 100).join(',') : '';
        const url = frame === 'browser' ? (tour.address || s.url || '') : '';
        const attrs = [`data-layout="tour"`, `data-tour="${run}"`, `data-frame="${frame}"`, url && `data-url="${esc(url)}"`, `data-size="${p.w}x${p.h}"`,
          pct && `data-box="${pct}"`, `data-do="${s.do}"`, s.zoom && `data-zoom="${Number(s.zoom)}"`].filter(Boolean).join(' ');
        sections.push(`<section ${attrs}>\n  <h2>${s.text}</h2>\n  <img src="${p.url}" alt="Schritt ${i + 1}">${s.note ? `\n  <p class="note">${s.note}</p>` : ''}${s.say ? `\n  <p class="say">${esc(s.say)}</p>` : ''}\n</section>`);
      }
      out.push(`<!-- kp:tour ${m.name} -->\n${sections.join('\n')}\n<!-- /kp:tour -->`);
      console.log(`Rundgang ${m.name}: ${sections.length} Schritte eingesetzt.`);
    }
    return out;
  });
  for (let k = marks.length - 1; k >= 0; k--) doc = doc.slice(0, marks[k].from) + parts[k] + doc.slice(marks[k].to);
  fs.writeFileSync(content, doc);
}

// ---------- login: a visible window with the tour profile; the user signs in and closes it
async function login(url) {
  const ctx = await open(await playwright(), true, true);
  const page = ctx.pages()[0] || await ctx.newPage();
  await page.goto(/^https?:/.test(url) ? url : 'https://' + url).catch(() => {});
  console.log('Fenster ist offen: bitte selbst anmelden und das Fenster danach schließen.');
  // Chrome on macOS keeps running without windows: done when the last page is closed.
  await new Promise(r => {
    const watch = p => p.on('close', () => { if (!ctx.pages().length) r(); });
    ctx.pages().forEach(watch); ctx.on('page', watch); ctx.on('close', r);
    setTimeout(r, 15 * 60 * 1000);
  });
  await ctx.close().catch(() => {});
  console.log('Anmeldung gespeichert (nur auf diesem Rechner).');
}

try {
  if (cmd === 'login') await login(arg);
  else if (cmd === 'look') await playWeb(path.resolve(arg), Number(extra) || 0, false);
  else if (cmd === 'record') await playWeb(path.resolve(arg), 0, true);
  else if (cmd === 'sheet') await sheet(path.resolve(arg));
  else await build(path.resolve(arg));
} catch (e) {
  if (!e.kpCode) throw e;
  console.error(e.message);
  process.exitCode = e.kpCode;
}
