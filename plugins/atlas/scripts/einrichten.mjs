#!/usr/bin/env node
// Atlas: setup and migration into the current structure of ~/karabag-ai, the deterministic half of the skill inspektion.
// The agent decides, this script executes.
//   inventory              JSON of the earlier Claude/Codex setup, repos (also those in the folder's 40-Code) and work folders
//   backup [path...]       ZIP beside the folder of what the migration changes (instructions, settings, memory) and the given paths
//   move <src> [name]      repo into Software/<name>, with its companion folders (<repo>.<x>), worktrees, Claude memory and
//                          transcripts, Codex trust and memory
//   sort <plan.json>       moves and deletes in the folder by the agent's plan ({"old/path": "new/path" | null}),
//                          rewrites every relative link, keeps excluded files excluded, deletes only what the history knows
//   refs <path>            files that still mention a path (settings, start files, Codex memory, texts in the folder)
//   rehome [--scheduled]   chat records follow every folder that moved, once Claude and Codex are closed; links at
//                          the old places keep every chat working until then (--scheduled: run by the system job)
//   history                begins the folder history anew; the old one stays whole beside the folder
//   step <n>               progress after step n (shown at the next start)
//   done | skip | problem  migration finished and saved | user declined | something went wrong (keeps the backup)
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { HOME, ROOT, MIGRATION_STEPS, STRUCTURE, PLUGIN, SOFTWARE, git, gitBin, ensureRoot, legacyLeft, looksSecret, loadState, saveState, saveAll, schedule, unschedule, writeWhole, onlyBridges } from './ai.mjs';

const CLAUDE = path.join(HOME, '.claude'), CODEX = path.join(HOME, '.codex');
const PROJECTS = path.join(CLAUDE, 'projects');
const WIN = process.platform === 'win32';
const ls = d => { try { return fs.readdirSync(d, { withFileTypes: true }); } catch { return []; } };
const exists = p => fs.existsSync(p);
// A main repository; a worktree has a .git file and is listed under its repository.
const isRepo = d => { try { return fs.statSync(path.join(d, '.git')).isDirectory(); } catch { return false; } };
export const slug = p => p.replace(/[^A-Za-z0-9]/g, '-');
const fold = p => (WIN ? p.toLowerCase() : p); // Windows paths ignore case
// The true spelling on disk, so ~/projects and ~/Projects on a case-insensitive disk are one folder.
const canon = p => { try { return fs.realpathSync.native(p); } catch { return p; } };
const under = (p, dir) => fold(p) === fold(dir) || fold(p).startsWith(fold(dir + path.sep));

// A path as config files spell it: plain, JSON/TOML-escaped, or with forward slashes;
// matched whole (followed by a quote, separator or end), so "demo" never hits "demo-api".
const spellings = p => [...new Set([p, p.replaceAll('\\', '\\\\'), p.replaceAll('\\', '/')])];
const esc = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const END = String.raw`(?=["'\\/\s,}\]]|$)`;
const pathRe = p => new RegExp(`(?:${spellings(p).map(esc).join('|')})${END}`, WIN ? 'gi' : 'g');
// In prose (Codex memory) a path may also end in a backtick, a bracket or a full stop.
const TEXT_END = String.raw`(?=["'\\/\s,;:}\])\x60]|\.(?:\s|$)|$)`;
const textRe = p => new RegExp(`(?:${spellings(p).map(esc).join('|')})${TEXT_END}`, WIN ? 'gim' : 'gm');
const spellLike = (p, seen) => (seen.includes('\\\\') ? p.replaceAll('\\', '\\\\') : seen.includes('/') && p.includes('\\') ? p.replaceAll('\\', '/') : p);

// First cwd recorded in a session file (Claude and Codex both write it near the top).
function cwdOf(file) {
  try {
    const fd = fs.openSync(file, 'r'), buf = Buffer.alloc(65536);
    const n = fs.readSync(fd, buf, 0, buf.length, 0);
    fs.closeSync(fd);
    const m = buf.toString('utf8', 0, n).match(/"cwd":"((?:[^"\\]|\\.)*)"/);
    return m ? JSON.parse(`"${m[1]}"`) : null;
  } catch { return null; }
}

function walk(dir, depth, onFile) {
  for (const e of ls(dir)) {
    const p = path.join(dir, e.name);
    if (e.isDirectory() && depth > 0) walk(p, depth - 1, onFile);
    else if (e.isFile() && e.name.endsWith('.jsonl')) onFile(p);
  }
}

// Companion folders beside a repo that move with it: <repo>.<x>, never a repo of its own, and either a folder of
// k-dev tasks or one that holds a worktree of this repo. A sibling like <repo>.github.io or <repo>.wiki stays.
function companionsOf(d, worktrees) {
  const base = path.basename(d), parent = path.dirname(d);
  return ls(parent).filter(e => e.isDirectory() && e.name.startsWith(`${base}.`)).map(e => path.join(parent, e.name))
    .filter(c => !isRepo(c) && (c.endsWith('.k-dev-tasks') || worktrees.some(w => under(w, c))));
}

function repoFacts(d) {
  const q = args => { try { return git(args, d); } catch { return ''; } };
  const worktrees = q(['worktree', 'list', '--porcelain']).split('\n').filter(l => l.startsWith('worktree ')).map(l => path.resolve(l.slice(9))).slice(1); // git prints C:/… on Windows
  return {
    path: d,
    dirty: q(['status', '--porcelain']).split('\n').filter(Boolean).length,
    worktrees,
    companions: companionsOf(d, worktrees),
    remote: q(['remote', 'get-url', 'origin']).trim() || null,
  };
}

function inventory() {
  const folders = new Map(); // every folder Claude or Codex worked in -> sessions count
  const memory = [];
  for (const e of ls(PROJECTS)) {
    if (!e.isDirectory()) continue;
    const dir = path.join(PROJECTS, e.name);
    const files = ls(dir).filter(f => f.name.endsWith('.jsonl')).map(f => path.join(dir, f.name));
    const cwd = files.map(cwdOf).find(Boolean) || null;
    if (cwd) folders.set(cwd, (folders.get(cwd) || 0) + files.length);
    const mem = path.join(dir, 'memory');
    if (exists(mem)) memory.push({ slug: e.name, path: cwd, files: ls(mem).filter(f => f.name.endsWith('.md')).length });
  }
  walk(path.join(CODEX, 'sessions'), 4, f => { const c = cwdOf(f); if (c) folders.set(c, (folders.get(c) || 0) + 1); });
  const repos = new Set();
  const roots = ['Projects', 'projects', 'source/repos', 'repos', 'code', 'dev', 'git', 'Documents/GitHub', 'Developer'].map(r => path.join(HOME, r));
  for (const r of roots) for (const e of ls(r)) if (e.isDirectory() && isRepo(path.join(r, e.name))) repos.add(canon(path.join(r, e.name)));
  for (const f of folders.keys()) {
    let d = f;
    while (under(d, HOME) && d !== HOME && !isRepo(d)) d = path.dirname(d);
    if (isRepo(d) && d !== HOME && !under(d, ROOT)) repos.add(canon(d));
  }
  // Old transcripts expire, memory stays: without one, find the folder by its slug. path null = unknown, never orphaned.
  for (const m of memory) {
    // A session can start in one folder and move on; the slug names the folder the memory belongs to.
    m.path = [...folders.keys(), ...repos].find(c => slug(c) === m.slug) || m.path || null;
    m.missing = m.path ? !exists(m.path) : null;
  }
  const read = f => (exists(f) ? fs.readFileSync(f, 'utf8') : null);
  const agents = path.join(CODEX, 'AGENTS.md');
  return {
    root: ROOT,
    claude: {
      claudeMd: read(path.join(CLAUDE, 'CLAUDE.md')),
      rules: ls(path.join(CLAUDE, 'rules')).map(e => e.name),
      memory,
    },
    codex: exists(CODEX) ? {
      agentsMd: exists(agents) ? (fs.lstatSync(agents).isSymbolicLink() ? { linkTo: fs.readlinkSync(agents) } : { text: read(agents) }) : null,
      memories: ls(path.join(CODEX, 'memories')).length,
    } : null,
    repos: [...repos].sort().map(repoFacts),
    // Repos of structure 2 inside the folder, to be moved into Software.
    folderRepos: ls(path.join(ROOT, '40-Code')).filter(e => e.isDirectory() && isRepo(path.join(ROOT, '40-Code', e.name))).map(e => repoFacts(path.join(ROOT, '40-Code', e.name))),
    workFolders: [...folders.entries()].filter(([f]) => under(f, HOME) && ![...repos].some(r => under(f, r)) && f !== HOME && !under(f, ROOT) && !/[\\/]scratch-workspaces[\\/]/.test(f) && exists(f)) // temp folders and the apps' scratch folders are no work
      .sort((a, b) => b[1] - a[1]).map(([f, sessions]) => ({ path: f, sessions })),
  };
}

const migration = () => loadState().migration || { total: MIGRATION_STEPS };

// Codex memory names folders by path (cwd=…); after a move it must name the new one, or Codex forgets.
function codexMemoryFiles() {
  const out = [];
  const go = d => { for (const e of ls(d)) { const p = path.join(d, e.name); if (e.isDirectory() && e.name !== '.git') go(p); else if (e.isFile() && e.name.endsWith('.md')) out.push(p); } };
  go(path.join(CODEX, 'memories'));
  return out;
}

// One session, one transcript: lines the target lacks (by uuid) are appended, then the source goes.
function mergeTranscript(from, to) {
  const id = l => { try { return JSON.parse(l).uuid || l; } catch { return l; } };
  const have = new Set(fs.readFileSync(to, 'utf8').split('\n').filter(Boolean).map(id));
  const add = fs.readFileSync(from, 'utf8').split('\n').filter(l => l && !have.has(id(l)));
  if (add.length) fs.appendFileSync(to, add.join('\n') + '\n');
  fs.rmSync(from);
}

// A file that looks like a password, or a folder holding one at any depth (links are not followed: tar packs them as links).
function secretIn(p) {
  try {
    const st = fs.lstatSync(p);
    if (st.isFile()) return looksSecret(p);
    return st.isDirectory() && ls(p).some(e => secretIn(path.join(p, e.name)));
  } catch { return false; }
}

function backup(extra) {
  ensureRoot();
  const day = new Date().toISOString().slice(0, 10);
  // Beside the folder, not in it: the folder has no archive, and the backup must outlive a failed move.
  let out = path.join(path.dirname(ROOT), `karabag-ai-Sicherung-${day}.zip`);
  for (let i = 2; exists(out); i++) out = path.join(path.dirname(ROOT), `karabag-ai-Sicherung-${day}-${i}.zip`);
  // Only what the migration changes or deletes: transcripts, caches and moved files stay untouched,
  // and packing gigabytes of them stalls behind virus scanners.
  const changed = [
    path.join(CLAUDE, 'CLAUDE.md'), path.join(CLAUDE, 'settings.json'), path.join(CLAUDE, 'settings.local.json'), path.join(CLAUDE, 'rules'),
    path.join(CODEX, 'AGENTS.md'), path.join(CODEX, 'config.toml'), path.join(CODEX, 'hooks.json'),
    ...ls(PROJECTS).map(e => path.join(PROJECTS, e.name, 'memory')),
  ];
  const args = ['-a', '-c', '-f', out];
  const refused = [];
  for (const p of [...changed, ...extra.map(d => path.resolve(d))].filter(exists)) {
    // Files the agent adds that look like passwords never go into the backup.
    if (extra.length && !changed.includes(p) && secretIn(p)) { refused.push(p); continue; }
    // "./" keeps a name starting with "-" or "@" from being read as an option or an archive to include.
    if (under(p, HOME)) args.push('-C', HOME, `./${path.relative(HOME, p).split(path.sep).join('/')}`); // keeps the memory folders apart
    else args.push('-C', path.dirname(p), `./${path.basename(p)}`);
  }
  const said = refused.length ? `\nNicht gesichert, weil sie nach Passwort aussehen: ${refused.join(', ')}` : '';
  if (args.length === 4) { console.log(`Nichts zu sichern.${said}`); return; } // a fresh computer: no settings, no memory
  // Git Bash puts GNU tar first on the PATH; only the Windows tar writes ZIP.
  const tar = WIN ? path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'tar.exe') : 'tar';
  execFileSync(tar, args, { stdio: ['ignore', 'ignore', 'pipe'] });
  try { fs.chmodSync(out, 0o600); } catch {} // settings inside: readable by this account only (on Windows the home folder protects it)
  const mb = Math.round(fs.statSync(out).size / 1048576);
  saveState({ migration: { ...migration(), backup: out } });
  console.log(`Sicherung: ${out} (${mb} MB)${said}`);
}

// Claude Code finds a chat's transcript and memory by the folder the chat names. Moved: everything into the new
// place; the same file in both (a hard link from mirror) is simply let go at the old one, a transcript both wrote on
// is merged, a memory file of the same name is kept for the agent to merge.
const sameFile = (a, b) => { try { const x = fs.statSync(a), y = fs.statSync(b); return x.ino === y.ino && x.dev === y.dev; } catch { return false; } };
function moveMemory(from, to) {
  const a = path.join(PROJECTS, slug(from)), b = path.join(PROJECTS, slug(to));
  if (!exists(a) || a === b) return [];
  if (!exists(b)) { fs.renameSync(a, b); return []; }
  const kept = [];
  const merge = (s, d) => {
    for (const e of ls(s)) {
      const x = path.join(s, e.name), y = path.join(d, e.name);
      if (e.isDirectory()) { fs.mkdirSync(y, { recursive: true }); merge(x, y); continue; }
      if (!exists(y)) { fs.mkdirSync(d, { recursive: true }); fs.renameSync(x, y); }
      else if (sameFile(x, y)) fs.rmSync(x);
      else if (e.name.endsWith('.jsonl')) mergeTranscript(x, y); // the running session wrote on at the old place
      else kept.push(x);
    }
  };
  merge(a, b);
  try { if (!kept.length) fs.rmSync(a, { recursive: true }); } catch {}
  return kept;
}
// While a chat still names its old folder, its transcript and memory are found there and at the new place alike:
// each file is linked into the new place (one file, two names), so whichever place a chat opens from, it sees all.
function mirrorMemory(from, to) {
  const a = path.join(PROJECTS, slug(from)), b = path.join(PROJECTS, slug(to));
  if (!exists(a) || a === b) return;
  const go = (s, d) => {
    for (const e of ls(s)) {
      const x = path.join(s, e.name), y = path.join(d, e.name);
      if (e.isDirectory()) { go(x, y); continue; }
      if (exists(y)) continue;
      fs.mkdirSync(d, { recursive: true });
      try { fs.linkSync(x, y); } catch { fs.copyFileSync(x, y); } // another disk: a copy, merged at the clean-up
    }
  };
  go(a, b);
}

function longestPath(d, limit = 200000) {
  let max = 0, seen = 0;
  const go = dir => {
    for (const e of ls(dir)) {
      if (++seen > limit) return;
      const p = path.join(dir, e.name);
      max = Math.max(max, p.length - d.length);
      if (e.isDirectory() && e.name !== '.git' && e.name !== 'node_modules') go(p);
    }
  };
  go(d);
  return max;
}

function move(src, name) {
  ensureRoot();
  src = path.resolve(src);
  if (String(name || path.basename(src)).includes('"')) throw new Error('Kein Anführungszeichen im Namen eines Repos.');
  const target = path.join(ROOT, SOFTWARE, name || path.basename(src));
  if (!isRepo(src)) throw new Error(`${src} ist kein Git-Repo (Worktrees ziehen mit ihrem Repo um).`);
  if (exists(target)) throw new Error(`${target} gibt es schon.`);
  const { worktrees } = repoFacts(src);
  // Companion folders (e.g. <repo>.k-dev-tasks with worktrees) move with it under the new name.
  const base = path.basename(src);
  const companions = companionsOf(src, worktrees).map(c => [c, target + path.basename(c).slice(base.length)]);
  for (const [, b] of companions) if (exists(b)) throw new Error(`${b} gibt es schon.`);
  fs.mkdirSync(path.dirname(target), { recursive: true });
  if (WIN) {
    const longest = Math.max(target.length + longestPath(src), ...companions.map(([a, b]) => b.length + longestPath(a)));
    if (longest > 259) {
      let on = '';
      try { on = execFileSync(gitBin(), ['config', '--global', 'core.longpaths'], { encoding: 'utf8' }).trim(); } catch {}
      if (on !== 'true') throw new Error(`Pfade würden ${longest} Zeichen lang. Erst "git config --global core.longpaths true".`);
    }
  }
  // All or nothing: a rename that fails (a file open in an editor) puts back what already moved.
  const renames = [[src, target], ...companions], done = [];
  try {
    for (const [a, b] of renames) { fs.renameSync(a, b); done.push([a, b]); } // same disk: instant
  } catch (e) {
    const stuck = [];
    for (const [a, b] of done.reverse()) { try { fs.renameSync(b, a); } catch { stuck.push(`${b} (gehört nach ${a})`); } }
    throw new Error(`${e.message} ${stuck.length ? `Nicht zurückgestellt: ${stuck.join(', ')}.` : 'Nichts wurde verschoben;'} Das Programm schließen, das den Ordner offen hält, und erneut versuchen.`);
  }
  const legacy = path.join(ROOT, '40-Code');
  if (fold(path.dirname(src)) === fold(legacy) && !ls(legacy).some(e => !/^(\.DS_Store|desktop\.ini|Thumbs\.db)$/i.test(e.name))) fs.rmSync(legacy, { recursive: true }); // the last repo left
  const moved = wt => { for (const [a, b] of [[src, target], ...companions]) if (under(wt, a)) return b + wt.slice(a.length); return wt; };
  const wts = worktrees.map(moved).filter(exists);
  try { git(['worktree', 'repair', ...wts], target); } catch {}
  const pairs = [src, ...worktrees].map(p => [p, moved(p)]);
  for (const [a, b] of pairs) mirrorMemory(a, b);
  // Chats that ran in a folder below the repo find their transcript by that folder.
  let refsBelow = [];
  try { refsBelow = chatRefs().filter(c => under(c, src) && !pairs.some(([a]) => fold(a) === fold(c))); } catch {}
  for (const c of refsBelow) mirrorMemory(c, target + c.slice(src.length));
  saveState({ migration: { ...migration(), moves: [...(migration().moves || []), ...pairs] } });
  addChatMoves([...pairs, ...companions]);
  // Codex trusts the new place as it trusted the old one; the old entry stays for the chats that still name it.
  const toml = path.join(CODEX, 'config.toml');
  if (exists(toml)) {
    const lines = fs.readFileSync(toml, 'utf8').split('\n'), add = [];
    for (let i = 0; i < lines.length; i++) {
      if (!/^\s*\[projects\./.test(lines[i]) || !pathRe(src).test(lines[i])) continue;
      const head = lines[i].replace(pathRe(src), seen => spellLike(target, seen));
      if (lines.some(l => l.trim() === head.trim())) continue;
      const body = [];
      for (let j = i + 1; j < lines.length && !/^\s*\[/.test(lines[j]); j++) body.push(lines[j]);
      add.push('', head, ...body.filter(l => l.trim()));
    }
    if (add.length) writeWhole(toml, `${lines.join('\n').replace(/\n*$/, '')}\n${add.join('\n')}\n`, fs.statSync(toml).mode);
  }
  // Codex memory names the new place right away (text only; the link keeps the old one valid meanwhile).
  for (const f of codexMemoryFiles()) {
    const s = fs.readFileSync(f, 'utf8'), n = s.replace(textRe(src), seen => spellLike(target, seen));
    if (n !== s) fs.writeFileSync(f, n);
  }
  let bridged = [];
  try { bridged = bridgeChats(); } catch (e) { console.error(`Warnung: Verknüpfungen für Chats nicht angelegt (${e.message}); done holt es nach.`); }
  console.log(JSON.stringify({ moved: src, to: target, companions: companions.map(([, b]) => b), worktrees: wts, bridged }, null, 2));
}

// Texts in the folder (outside .git and Software) that can hold paths and links.
const TEXTS = /\.(md|html?|txt|json|csv)$/i;
function folderTexts() {
  const out = [];
  const go = d => { for (const e of ls(d)) { const p = path.join(d, e.name); if (e.isDirectory()) { if (e.name !== '.git' && !(d === ROOT && ['Software', '40-Code'].includes(e.name.normalize('NFC')))) go(p); } else if (e.isFile() && TEXTS.test(e.name)) out.push(p); } }; // links are never followed
  go(ROOT);
  return out;
}

// Relative links in Markdown: ](target), ](<target>), with an optional title; one level of parentheses in a name.
const LINK = /\]\((<[^>]+>|(?:[^()\s]|\([^()\s]*\))+)(\s+"[^"]*")?\)/g;
const encLink = p => encodeURI(p).replace(/[()#?]/g, c => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);
// A literal path as a .gitignore line: no character of it acts as a pattern.
const ignoreLine = p => `/${p.replace(/[\\[\]*?!#]/g, '\\$&').replace(/ $/, '\\ ')}`;
const key = p => (WIN || process.platform === 'darwin' ? p.normalize('NFC').toLowerCase() : p.normalize('NFC')); // how the disk tells names apart

function sort(planFile) {
  const plan = JSON.parse(fs.readFileSync(planFile, 'utf8'));
  // "." segments go, so "./Software" is judged like "Software"; ".." is refused below.
  const rel = p => p.split(/[\\/]/).filter(x => x && x !== '.').join('/');
  // Repos, the history and the old repo folder are never sorted: their files belong together with their .git.
  // Nor the folder itself, its ignore list or ICH.md: moving them would let excluded files into the history.
  const FENCED = /^(?:Software|40-Code|\.git|\.gitignore|ICH\.md)(?:\/|$)/i;
  const entries = Object.entries(plan).map(([a, b]) => [rel(a), b === null ? null : rel(b), a, b]);
  const realRoot = fs.realpathSync(ROOT);
  // A path stays inside the folder only if no link on its way leads out (a link or junction is never followed).
  const insideReal = p => { let d = path.join(ROOT, p); while (!exists(d)) d = path.dirname(d); const r = fs.realpathSync(d); return r === realRoot || r.startsWith(realRoot + path.sep); };
  for (const [a, b, rawA, rawB] of entries) {
    if (!a || a === '.' || (b !== null && (!b || b === '.'))) throw new Error(`Der ganze Ordner wird nicht sortiert: ${rawA}`);
    if (b && b.includes('"')) throw new Error(`Kein Anführungszeichen in Namen (Chats und Einstellungen nennen den Pfad): ${b}`);
    if (path.isAbsolute(rawA) || (rawB && path.isAbsolute(rawB)) || /^[a-z]:/i.test(a) || (b && /^[a-z]:/i.test(b))) throw new Error(`Nur Pfade im Ordner, relativ: ${rawA}`);
    if (/(^|\/)\.\.(\/|$)/.test(a) || (b && /(^|\/)\.\.(\/|$)/.test(b))) throw new Error(`Pfad außerhalb des Ordners: ${a}`);
    if (FENCED.test(a.normalize('NFC')) || (b && FENCED.test(b.normalize('NFC')))) throw new Error(`Repos und die Versionsgeschichte sortiert sort nicht: ${a}`);
    if (!exists(path.join(ROOT, a))) throw new Error(`Gibt es nicht: ${a}`);
    if (fs.lstatSync(path.join(ROOT, a)).isSymbolicLink() || !insideReal(a) || (b && !insideReal(b))) throw new Error(`Führt aus dem Ordner hinaus: ${a}`);
  }
  // Every file moves by the longest matching entry (a file, or a folder with all inside it); a repo inside is refused.
  const files = [], dirs = [];
  const go = (d, r) => { dirs.push(d); for (const e of ls(d)) { const p = path.join(d, e.name), q = r ? `${r}/${e.name}` : e.name; if (e.name === '.git') throw new Error(`Darin liegt ein eigenes Repo: ${r}`); if (e.isSymbolicLink()) continue; if (e.isDirectory()) go(p, q); else files.push(q); } }; // a link (Atlas's own) stays where it is
  for (const [a] of entries) { const abs = path.join(ROOT, a); if (fs.lstatSync(abs).isDirectory()) go(abs, a); else files.push(a); }
  const nf = s => s.normalize('NFC');
  const target = f => {
    const hit = entries.filter(([a]) => nf(f) === nf(a) || nf(f).startsWith(`${nf(a)}/`)).sort((x, y) => y[0].length - x[0].length)[0];
    return !hit ? undefined : hit[1] === null ? null : hit[1] + f.slice(hit[0].length);
  };
  const all = [...new Set(files)];
  const tracked = new Set(git(['ls-files', '-z']).split('\0').filter(Boolean).map(nf));
  // Changed since the last save: such a file is never deleted, its edit would be lost.
  const changed = new Set();
  const st = git(['status', '--porcelain=v1', '-z', '-uno']).split('\0');
  for (let i = 0; i < st.length; i++) { if (!st[i]) continue; changed.add(nf(st[i].slice(3))); if (/^[RC]/.test(st[i])) i++; } // a rename's old path follows
  const ignored = new Set(git(['ls-files', '-o', '-i', '--exclude-standard', '-z']).split('\0').filter(Boolean).map(nf));
  // The history knows a file when exactly its content is in it (also after an earlier, unsaved round moved it).
  const known = f => {
    if (tracked.has(nf(f)) && !changed.has(nf(f))) return true;
    try { return !!git(['log', '--all', '-1', '--format=%h', `--find-object=${git(['hash-object', '--', f]).trim()}`]).trim(); } catch { return false; } // in a saved state, not just a stray copy
  };
  const moves = [], deletes = [], kept = [];
  for (const f of all) {
    const t = target(f);
    if (t === null) (known(f) ? deletes : kept).push(f);
    else if (key(t) !== key(f) || t !== f) moves.push([f, t]);
  }
  // A saved file over 25 MB falls out of the history at its new place: named, so the plan can say so.
  const tooBig = moves.filter(([f]) => tracked.has(nf(f)) && fs.statSync(path.join(ROOT, f)).size > 25 * 1048576).map(([f]) => f);
  // No two files to one place, no file where a folder goes, no target that is already taken by a file staying put.
  const seen = new Map();
  for (const [f, t] of moves) { if (seen.has(key(t))) throw new Error(`Zwei Dateien nach ${t}: ${seen.get(key(t))} und ${f}`); seen.set(key(t), f); }
  const targets = [...seen.keys()];
  const nested = targets.find(t => targets.some(u => u.startsWith(`${t}/`)));
  if (nested) throw new Error(`Ziel ist zugleich Datei und Ordner: ${nested}`);
  const leaving = new Set(moves.map(([f]) => key(f)));
  const clash = moves.find(([, t]) => exists(path.join(ROOT, t)) && !leaving.has(key(t)));
  if (clash) throw new Error(`Ziel gibt es schon: ${clash[1]}`);
  // Links are read before anything moves: each one keeps pointing at the same file afterwards.
  // A link to a folder follows the folder its overview moved to.
  const repoMoves = loadState().migration?.moves || []; // repos moved by move: links to them follow too
  const newPath = abs => {
    for (const [a, b] of repoMoves) if (under(abs, a)) return b + abs.slice(a.length);
    const r = path.relative(ROOT, abs).split(path.sep).join('/');
    const t = target(r);
    if (t) return path.join(ROOT, t);
    if (t === null) return null;
    const o = target(`${r}/README.md`) || target(`${r}/Übersicht.md`);
    return o ? path.join(ROOT, path.dirname(o)) : abs;
  };
  const texts = folderTexts().filter(f => /\.md$/i.test(f)).map(f => ({ from: f, to: newPath(f), text: fs.readFileSync(f, 'utf8') }));
  // Where a chat that ran in one of these folders (or above a moved file) belongs afterwards.
  for (const f of all) for (let d = path.dirname(path.join(ROOT, f)); d !== ROOT && under(d, ROOT); d = path.dirname(d)) dirs.push(d);
  const resolved = new Map([...new Set(dirs)].map(d => [d, newPath(d)]).filter(([d, t]) => t && t !== d));
  // Two phases: first every file to a parking place, then to its target, so a chain (A→B, B→C) loses nothing.
  // All or nothing: a rename that fails (a file open in Excel) puts every file back; the list beside the parked files
  // says which was which, should even the way back fail.
  const park = path.join(ROOT, '.git', 'karabag-ai', `sort-${Date.now()}`);
  fs.mkdirSync(park, { recursive: true });
  fs.writeFileSync(path.join(park, 'liste.json'), JSON.stringify(moves.map(([f, t], i) => ({ i, from: f, to: t })), null, 2));
  const where = moves.map(() => 'from');
  try {
    moves.forEach(([f], i) => { fs.renameSync(path.join(ROOT, f), path.join(park, String(i))); where[i] = 'park'; });
    moves.forEach(([, t], i) => { fs.mkdirSync(path.dirname(path.join(ROOT, t)), { recursive: true }); fs.renameSync(path.join(park, String(i)), path.join(ROOT, t)); where[i] = 'to'; });
  } catch (e) {
    // Back in two phases too: first every arrived file to the parking place, then all to where they came from.
    const stuck = [];
    moves.forEach(([, t], i) => { if (where[i] === 'to') { try { fs.renameSync(path.join(ROOT, t), path.join(park, String(i))); where[i] = 'park'; } catch {} } });
    moves.forEach(([f, t], i) => {
      if (where[i] === 'from') return;
      if (where[i] === 'to') { stuck.push(`${f} (liegt unter ${t})`); return; }
      if (exists(path.join(ROOT, f))) { stuck.push(`${f} (liegt als ${path.join(park, String(i))}; am Ursprung liegt schon eine Datei)`); return; } // never overwrite on the way back
      try { fs.mkdirSync(path.dirname(path.join(ROOT, f)), { recursive: true }); fs.renameSync(path.join(park, String(i)), path.join(ROOT, f)); }
      catch { stuck.push(`${f} (liegt als ${path.join(park, String(i))})`); }
    });
    if (!stuck.length) fs.rmSync(park, { recursive: true });
    throw new Error(`${e.message} ${stuck.length ? `Nicht zurückgestellt: ${stuck.join(', ')}; die Liste steht in ${path.join(park, 'liste.json')}.` : 'Nichts wurde verschoben.'} Das Programm schließen, das eine Datei offen hält, und erneut versuchen.`);
  }
  fs.rmSync(park, { recursive: true });
  for (const f of deletes) fs.rmSync(path.join(ROOT, f));
  let rewritten = 0;
  for (const t of texts) {
    if (!t.to) continue; // deleted
    const out = t.text.replace(LINK, (whole, raw, title = '') => {
      const bare = raw.replace(/^<|>$/g, '');
      if (/^(?:[a-z][a-z0-9+.-]*:|#|\/)/i.test(bare)) return whole;
      const [p, anchor = ''] = bare.split(/(?=#)/);
      let dec = p;
      try { dec = decodeURIComponent(p); } catch {}
      const before = path.resolve(path.dirname(t.from), dec);
      const after = newPath(before);
      if (after === null || (after === before && path.dirname(t.from) === path.dirname(t.to))) return whole;
      let r = path.relative(path.dirname(t.to), after).split(path.sep).join('/') || '.';
      if (dec.endsWith('/') && !r.endsWith('/')) r += '/';
      rewritten++;
      return `](${encLink(r)}${anchor}${title})`;
    });
    if (out !== t.text) fs.writeFileSync(t.to, out);
  }
  // What the history kept out stays out at its new place.
  const nowSaved = moves.filter(([f]) => ignored.has(f.normalize('NFC'))).map(([, t]) => t).filter(t => { try { git(['check-ignore', '-q', '--', t]); return false; } catch { return true; } });
  if (nowSaved.length) fs.appendFileSync(path.join(ROOT, '.gitignore'), `\n# Bisher ausgeschlossen (Umzug)\n${nowSaved.map(ignoreLine).join('\n')}\n`);
  const leak = nowSaved.filter(t => { try { git(['check-ignore', '-q', '--', t]); return false; } catch { return true; } });
  if (leak.length) throw new Error(`Bisher ausgeschlossen, jetzt nicht mehr: ${leak.join(', ')}. Vor dem nächsten Speichern in .gitignore eintragen.`);
  // Folders left empty go.
  const junk = n => /^(\.DS_Store|desktop\.ini|Thumbs\.db)$/i.test(n); // system files do not keep a folder
  const prune = d => { for (const e of ls(d)) if (e.isDirectory() && e.name !== '.git') prune(path.join(d, e.name)); if (d !== ROOT && !ls(d).some(e => !junk(e.name))) fs.rmSync(d, { recursive: true }); };
  for (const [a] of entries) { let d = path.join(ROOT, a); if (!exists(d)) d = path.dirname(d); if (exists(d) && fs.statSync(d).isDirectory()) prune(d); let up = path.dirname(d); while (up !== ROOT && exists(up) && !ls(up).some(e => !junk(e.name))) { fs.rmSync(up, { recursive: true }); up = path.dirname(up); } }
  // A chat in a folder that is gone follows the folder's overview, else the nearest folder still there.
  const chats = [...new Set(dirs)].filter(d => !exists(d) || onlyBridges(d)).map(d => { // a folder left holding only links is gone too
    let to = resolved.get(d);
    if (!to) { let a = path.dirname(d); while (a !== ROOT && !resolved.has(a)) a = path.dirname(a); to = resolved.has(a) ? resolved.get(a) + d.slice(a.length) : path.dirname(d); }
    while (!exists(to) && to !== ROOT) to = path.dirname(to);
    return [d, to];
  });
  addChatMoves(chats.map(([a, b]) => [a, b, 'point']));
  let bridged = [];
  try { bridged = bridgeChats(); } catch (e) { console.error(`Warnung: Verknüpfungen für Chats nicht angelegt (${e.message}); done holt es nach.`); }
  console.log(JSON.stringify({ moved: moves.length, deleted: deletes.length, keptUnknown: kept, stillExcluded: nowSaved, leavesHistoryOver25MB: tooBig, linksRewritten: rewritten, bridged }, null, 2));
}

// Chats remember the folder they ran in: Claude's sessions (the desktop app's records, ~/.claude.json), Codex's threads
// (its database and session files). After a move they follow, but only while both apps are closed: they keep their
// records in memory and would write the old paths back. What changes is copied beside the folder first.
function addChatMoves(pairs) {
  if (pairs.length) saveState({ chatMoves: [...(loadState().chatMoves || []), ...pairs] });
}
const APPS = (process.env.ATLAS_APPS ?? (WIN ? 'claude.exe,chatgpt.exe,codex.exe' : 'claude,chatgpt,codex')).split(',').filter(Boolean);
function appsRunning() {
  const names = WIN
    ? execFileSync(path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'tasklist.exe'), ['/FO', 'CSV', '/NH'], { encoding: 'utf8', windowsHide: true }).split(/\r?\n/).map(l => l.split('","')[0].replace(/^"/, ''))
    : execFileSync('/bin/ps', ['-axo', 'comm='], { encoding: 'utf8' }).split('\n').map(l => path.basename(l.trim()));
  return [...new Set(names.filter(n => APPS.includes(n.toLowerCase())))];
}
function chatFiles() {
  const bases = WIN ? [process.env.APPDATA, process.env.LOCALAPPDATA].filter(Boolean) : [path.join(HOME, 'Library', 'Application Support')];
  const files = [path.join(HOME, '.claude.json'), path.join(CODEX, 'config.toml'), ...codexMemoryFiles()];
  const deep = (d, depth, ext) => { for (const e of ls(d)) { const p = path.join(d, e.name); if (e.isDirectory() && depth > 0) deep(p, depth - 1, ext); else if (e.isFile() && e.name.endsWith(ext)) files.push(p); } };
  for (const b of bases) for (const e of ls(b)) {
    if (!e.isDirectory() || !/^Claude/i.test(e.name)) continue;
    const d = path.join(b, e.name);
    deep(d, 0, '.json'); // the app's own records (worktrees, presets)
    deep(path.join(d, 'claude-code-sessions'), 4, '.json'); // one file per chat
  }
  deep(path.join(CODEX, 'sessions'), 4, '.jsonl');
  deep(path.join(CODEX, 'archived_sessions'), 0, '.jsonl');
  return [...new Set(files)].filter(exists);
}
// The folders chats ran in, as their records name them near the top.
function chatCwds(file) {
  try {
    const fd = fs.openSync(file, 'r'), buf = Buffer.alloc(65536);
    const n = fs.readSync(fd, buf, 0, buf.length, 0);
    fs.closeSync(fd);
    return [...buf.toString('utf8', 0, n).matchAll(/"(?:cwd|originCwd|worktreePath)"\s*:\s*"((?:[^"\\]|\\.)*)"/g)].map(m => { try { return JSON.parse(`"${m[1]}"`); } catch { return null; } }).filter(Boolean);
  } catch { return []; }
}
const codexDbs = () => ls(CODEX).filter(e => /^state_\d+\.sqlite$/.test(e.name)).map(e => path.join(CODEX, e.name));
// The lock names its waiter: one that slept past the minute and finds another's name in it steps back.
// Every folder a chat names, as Claude (the app's records, ~/.claude.json) and Codex (database, session files) keep it.
function chatRefs() {
  const seen = new Set(chatFiles().flatMap(chatCwds));
  const dbs = codexDbs();
  if (!dbs.length) return [...seen];
  const { DatabaseSync } = createRequire(import.meta.url)('node:sqlite');
  for (const f of dbs) { const db = new DatabaseSync(f, { readOnly: true }); try { for (const r of db.prepare('SELECT cwd FROM threads').all()) if (r.cwd) seen.add(r.cwd); } catch {} finally { db.close(); } }
  return [...seen];
}
// The moves as old -> new. A repo moves whole (tree: every path below follows); a sorted folder only as itself
// (point); an old top folder takes every chat below it to exactly its target (whole). A chain ends where the last
// move put it.
function chatChain(pairs, refs) {
  const exact = pairs.filter(p => p[2] !== 'whole').map(([a, b, k]) => [a, b, k === 'point' ? 'point' : 'tree']);
  for (const c of refs) { const w = pairs.find(p => p[2] === 'whole' && under(c, p[0])); if (w && !exact.some(([a]) => under(c, a))) exact.push([c, w[1], 'point']); }
  const chain = [];
  for (const [a, b, k] of exact) { for (const p of chain) if (under(p[1], a)) p[1] = b + p[1].slice(a.length); chain.push([a, b, k]); }
  return chain;
}
// A chat that names a folder that is gone finds it through a link there to the new place (a junction on Windows,
// which needs no rights): it keeps working from the moment of the move, whenever its record is rewritten. A link is
// never made inside another one, so nothing is ever written into the real folder through it.
function bridgeChats() {
  const pairs = loadState().chatMoves || [];
  if (!pairs.length) return [];
  const refs = chatRefs();
  const chain = chatChain(pairs, refs);
  const linked = p => { for (let d = p; d !== path.dirname(d); d = path.dirname(d)) { try { if (fs.lstatSync(d).isSymbolicLink()) return true; } catch {} } return false; };
  const made = [];
  const add = (a, b) => {
    if (exists(a) || !exists(b) || linked(a)) return false;
    fs.mkdirSync(path.dirname(a), { recursive: true });
    // A link to a folder that holds it would be a loop: an empty folder stands in, the chat opens in it.
    if (under(a, b)) fs.mkdirSync(a);
    else fs.symlinkSync(b, a, WIN ? 'junction' : 'dir');
    made.push(a);
    return true;
  };
  // A repo moves whole: one link at its root serves every chat below.
  for (const [a, b] of chain.filter(([, , k]) => k === 'tree').sort((x, y) => x[0].length - y[0].length)) if (refs.some(c => under(c, a))) add(a, b);
  // A sorted folder: a link at the outermost one where every chat below finds its own target through it, else one
  // per chat, deepest first.
  const points = chain.filter(([a, , k]) => k === 'point' && refs.some(c => fold(c) === fold(a)));
  const target = new Map(points.map(([a, b]) => [fold(a), b]));
  const covered = new Set();
  for (const [a, b] of [...points].sort((x, y) => x[0].length - y[0].length)) {
    if (covered.has(fold(a))) continue;
    const below = points.filter(([c]) => fold(c) !== fold(a) && under(c, a));
    // Only a real link serves the chats below; an empty stand-in (target holds the folder) serves only its own.
    if (!under(a, b) && below.every(([c]) => fold(target.get(fold(c))) === fold(b + c.slice(a.length))) && add(a, b)) { for (const [c] of below) covered.add(fold(c)); covered.add(fold(a)); }
  }
  for (const [a, b] of [...points].sort((x, y) => y[0].length - x[0].length)) if (!covered.has(fold(a))) add(a, b);
  if (made.length) { saveState({ bridges: [...new Set([...(loadState().bridges || []), ...made])] }); excludeBridges(); }
  return made;
}
// The folder's history never takes a link in: they are listed in the folder's own exclude file, not in .gitignore.
function excludeBridges() {
  const f = path.join(ROOT, '.git', 'info', 'exclude');
  let t = '';
  try { t = fs.readFileSync(f, 'utf8'); } catch {}
  t = t.replace(/\n?# atlas:bridges[\s\S]*?# atlas:bridges-end\n?/, '\n').replace(/\n+$/, '\n');
  const isLink = b => { try { return fs.lstatSync(b).isSymbolicLink(); } catch { return false; } };
  const mine = (loadState().bridges || []).filter(b => under(b, ROOT) && isLink(b)).map(b => ignoreLine(path.relative(ROOT, b).split(path.sep).join('/')));
  if (mine.length) t += `# atlas:bridges\n${mine.join('\n')}\n# atlas:bridges-end\n`;
  fs.mkdirSync(path.dirname(f), { recursive: true });
  fs.writeFileSync(f, t.replace(/^\n+/, ''));
}
// The links go once no record names them any more; folders they leave empty go with them, never the folder itself.
function unbridge(refs) {
  const left = [];
  for (const b of loadState().bridges || []) {
    let st;
    try { st = fs.lstatSync(b); } catch { continue; }
    const standIn = st.isDirectory() && !st.isSymbolicLink();
    if (refs.some(c => under(c, b)) || (!st.isSymbolicLink() && !standIn)) { left.push(b); continue; }
    if (standIn) { if (ls(b).some(e => !/^(\.DS_Store|desktop\.ini|Thumbs\.db)$/i.test(e.name))) continue; fs.rmSync(b, { recursive: true, force: true }); } // something written into it is content now, no stand-in
    else { try { fs.unlinkSync(b); } catch { try { fs.rmdirSync(b); } catch { left.push(b); continue; } } }
    for (let d = path.dirname(b); under(d, HOME) && fold(d) !== fold(ROOT) && fold(d) !== fold(HOME); d = path.dirname(d)) {
      if (ls(d).some(e => !/^(\.DS_Store|desktop\.ini|Thumbs\.db)$/i.test(e.name))) break;
      fs.rmSync(d, { recursive: true, force: true });
    }
  }
  saveState({ bridges: left.length ? left : undefined });
  excludeBridges();
  return left;
}
function rehome(scheduled) {
  if (scheduled && loadState().migration) return console.log('Erst nach dem Umzug.'); // a job left over waits until the move is done
  const pairs = loadState().chatMoves || [];
  if (!pairs.length) { if (scheduled) unschedule(); return console.log('Keine Chats umzuziehen.'); }
  if (appsRunning().length) {
    if (!scheduled && !loadState().scheduled) { try { schedule(); } catch {} }
    const apps = appsRunning(), them = `${apps.join(', ')} ${apps.length === 1 ? 'ist' : 'sind'}`;
    return console.log(WIN ? `Die Chats arbeiten über Verknüpfungen weiter; ihre Ordnerangaben räumt Atlas auf, sobald ${them} einmal ganz beendet.`
      : `Die Chats arbeiten über Verknüpfungen weiter. Zum Aufräumen einmal \`node "${process.argv[1]}" rehome\` im Terminal ausführen, während ${them} ganz beendet.`);
  }
  rehomeNow();
  if (!(loadState().chatMoves || []).length) unschedule();
}

function rehomeNow() {
  const pairs = loadState().chatMoves || [];
  if (!pairs.length) return console.log('Keine Chats umzuziehen.');
  const refs = chatRefs();
  const chain = chatChain(pairs, refs);
  const to = new Map(), alts = [];
  for (const [a, b] of chain) for (const s of spellings(a)) { to.set(fold(s), b); alts.push(s); }
  if (!alts.length) { saveState({ chatMoves: undefined }); return console.log('Keine Chats umzuziehen.'); }
  alts.sort((x, y) => y.length - x.length);
  const re = new RegExp(`(?:${alts.map(esc).join('|')})${END}`, WIN ? 'gi' : 'g');
  const swap = s => s.replace(re, seen => { const b = to.get(fold(seen)); return b === undefined ? seen : spellLike(b, seen); });
  const day = new Date().toISOString().slice(0, 10);
  const backup = path.join(HOME, `karabag-ai-Chats-Sicherung-${day}`); // one a day: a run that comes again keeps the first copy
  const keep = f => { const r = path.relative(HOME, f); const t = path.join(backup, r.startsWith('..') ? f.replace(/[:\\/]+/g, '_') : r); if (exists(t)) return; fs.mkdirSync(path.dirname(t), { recursive: true, mode: 0o700 }); fs.copyFileSync(f, t); };
  // Whole or not at all: a shutdown in the middle leaves the old file, never half of the new one.
  const put = (f, s) => writeWhole(f, s, fs.statSync(f).mode);
  // Two old folders may end in one: a settings entry for the new place that is already there is kept, never doubled.
  const swapFile = (f, s) => {
    if (path.basename(f) === '.claude.json') {
      const d = JSON.parse(s);
      if (d.projects && typeof d.projects === 'object') {
        const p = {};
        for (const [k, v] of Object.entries(d.projects)) if (swap(k) === k) p[k] = v;
        for (const [k, v] of Object.entries(d.projects)) { const n = swap(k); if (n !== k && !(n in p)) p[n] = v; }
        d.projects = p;
      }
      const deep = o => Array.isArray(o) ? o.map(deep) : o && typeof o === 'object' ? Object.fromEntries(Object.entries(o).map(([k, v]) => [k, deep(v)])) : typeof o === 'string' ? swap(o) : o;
      const out = JSON.stringify(deep(d), null, 2);
      return JSON.stringify(JSON.parse(s), null, 2) === out ? s : out;
    }
    if (path.basename(f) === 'config.toml') {
      const lines = s.split('\n'), have = new Set(lines.filter(l => /^\s*\[/.test(l)).map(l => l.trim()));
      const out = [];
      let drop = false;
      for (const l of lines) {
        if (/^\s*\[/.test(l)) { const n = swap(l); drop = n !== l && have.has(n.trim()); if (!drop) { have.add(n.trim()); out.push(n); } continue; }
        if (!drop) out.push(swap(l));
      }
      return out.join('\n');
    }
    return swap(s);
  };
  // Should an app start again meanwhile, the rest waits for the next time both are closed.
  let claude = 0, codex = 0, checked = 0;
  const stillClosed = () => !appsRunning().length;
  for (const f of chatFiles()) {
    if (++checked % 25 === 0 && !stillClosed()) return console.log(`Unterbrochen: ein Programm läuft wieder (${claude} Chats umgezogen).`);
    let s, n;
    try { s = fs.readFileSync(f, 'utf8'); n = swapFile(f, s); } catch { continue; } // a record being written right now: next time
    if (n === s) continue;
    keep(f);
    put(f, n);
    if (/claude-code-sessions/.test(f) && /local_[^\\/]*\.json$/.test(f)) claude++;
  }
  if (!stillClosed()) return console.log(`Unterbrochen: ein Programm läuft wieder (${claude} Chats umgezogen).`);
  // Codex lists its threads and projects from its database.
  for (const f of codexDbs()) {
    const { DatabaseSync } = createRequire(import.meta.url)('node:sqlite');
    const db = new DatabaseSync(f);
    try {
      const has = (t, c) => db.prepare(`SELECT 1 FROM pragma_table_info('${t}') WHERE name = ?`).get(c);
      const rows = [['threads', 'cwd'], ['project_roots', 'path']].filter(([t, c]) => has(t, c))
        .flatMap(([t, c]) => db.prepare(`SELECT rowid AS id, ${c} AS v FROM ${t}`).all().map(r => [t, c, r.id, r.v, swap(String(r.v ?? ''))]).filter(r => r[3] && r[4] !== r[3]));
      if (!rows.length) continue;
      for (const s of ['', '-wal', '-shm']) if (exists(f + s)) keep(f + s);
      db.exec('BEGIN');
      for (const [t, c, id, , v] of rows) db.prepare(`UPDATE ${t} SET ${c} = ? WHERE rowid = ?`).run(v, id);
      db.exec('COMMIT');
      codex += rows.filter(r => r[0] === 'threads').length;
    } finally { db.close(); }
  }
  // Should a record still name an old place (one that could not be read), everything stays as it is for the next run.
  const now = chatRefs();
  if (now.some(c => chain.some(([a]) => under(c, a)))) return console.log(JSON.stringify({ claude, codex, left: 'Einige Einträge nennen noch alte Orte; Verknüpfungen und Verläufe bleiben, der nächste Lauf versucht es wieder.' }, null, 2));
  // Claude Code finds a chat's transcript and memory by its folder.
  const conflicts = chain.flatMap(([a, b, k]) => [[a, b], ...(k === 'tree' ? refs.filter(c => under(c, a) && fold(c) !== fold(a)).map(c => [c, b + c.slice(a.length)]) : [])].flatMap(([x, y]) => moveMemory(x, y)));
  const kept = exists(backup) ? backup : null;
  if (kept) try { fs.chmodSync(kept, 0o700); } catch {}
  const bridges = unbridge(now);
  saveState({ chatMoves: undefined, ...(claude || codex || conflicts.length ? { chatsMoved: { at: Date.now(), claude, codex, backup: kept, conflicts } } : {}) });
  console.log(JSON.stringify({ claude, codex, backup: kept, memoryConflicts: conflicts, bridgesLeft: bridges }, null, 2));
}

function refs(old) {
  const inDir = (...d) => ls(path.join(HOME, ...d)).map(e => path.join(HOME, ...d, e.name));
  const files = [
    path.join(HOME, '.claude.json'), path.join(CLAUDE, 'settings.json'), path.join(CLAUDE, 'settings.local.json'),
    path.join(CLAUDE, 'CLAUDE.md'), path.join(CODEX, 'config.toml'), path.join(CODEX, 'AGENTS.md'),
    ...inDir('.claude', 'rules'),
    ...['.zshrc', '.zprofile', '.bashrc', '.bash_profile', '.profile'].map(f => path.join(HOME, f)),
    ...inDir('Library', 'LaunchAgents'), ...inDir('.local', 'bin'),
    ...inDir('Documents', 'WindowsPowerShell'), ...inDir('Documents', 'PowerShell'),
    ...inDir('AppData', 'Roaming', 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup'),
    ...codexMemoryFiles(),
    ...folderTexts(),
  ];
  const abs = path.resolve(old);
  const inFolder = under(abs, ROOT) && abs !== ROOT;
  // Inside the folder a path is often written relative to it (e.g. 40-Code/karabag-flows).
  const relSlash = path.relative(ROOT, abs).split(path.sep).join('/');
  const relAny = relSlash.split('/').map(esc).join('[\\\\/]'); // with / or \\
  const re = inFolder ? new RegExp(`${textRe(abs).source}|(?<![\\w/\\\\.-])${relAny}${TEXT_END}`, WIN ? 'gim' : 'gm') : textRe(abs);
  const hits = [];
  for (const f of files) {
    try {
      const st = fs.statSync(f);
      if (!st.isFile() || st.size > 20 * 1048576) continue;
      const n = (fs.readFileSync(f, 'utf8').match(re) || []).length;
      if (n) hits.push({ file: f, count: n });
    } catch {}
  }
  console.log(JSON.stringify(hits, null, 2));
}

// A history grown with copies cannot shrink without starting anew: the old .git moves whole beside
// the folder (rename it back to undo), a fresh one saves what is there now.
function history() {
  const day = new Date().toISOString().slice(0, 10);
  let old = path.join(HOME, `karabag-ai-Geschichte-${day}`);
  for (let i = 2; exists(old); i++) old = path.join(HOME, `karabag-ai-Geschichte-${day}-${i}`);
  fs.renameSync(path.join(ROOT, '.git'), old);
  ensureRoot();
  fs.cpSync(path.join(old, 'karabag-ai'), path.join(ROOT, '.git', 'karabag-ai'), { recursive: true }); // state and migration go on
  excludeBridges(); // the new history never takes the links in
  saveState({ migration: { ...migration(), oldHistory: old } });
  const said = saveAll(n => `Neubeginn der Geschichte (${n} Dateien)`);
  console.log(`Alte Geschichte: ${old}${said ? `\n${said}` : ''}`);
}

// The migration ends with one save of its own: a hook would run out of time on thousands of files.
function done() {
  const left = legacyLeft();
  if (left.length) throw new Error(`Noch nicht umgezogen: ${left.join(', ')}. Erst einordnen oder (leer) löschen, dann erneut done.`);
  // Sessions that ran during the migration wrote on under the old folder: mirror that too. Merged and let go only by
  // the clean-up, once no chat names the old place any more.
  for (const [a, b] of migration().moves || []) mirrorMemory(a, b);
  // The current ignore list, plus every own line of the old one (what sort kept excluded), never /40-Code/.
  const tpl = fs.readFileSync(path.join(PLUGIN, 'template', 'gitignore'), 'utf8');
  let old = '';
  try { old = fs.readFileSync(path.join(ROOT, '.gitignore'), 'utf8'); } catch {}
  const have = new Set(tpl.split(/\r?\n/).map(l => l.trim()));
  const own = old.split(/\r?\n/).filter(l => l.trim() && !have.has(l.trim()) && l.trim() !== '/40-Code/' && !/^# (Repos keep|Derived or packed|Temporary and system)/.test(l));
  fs.writeFileSync(path.join(ROOT, '.gitignore'), `${tpl.trimEnd()}\n${own.length ? `\n${own.join('\n')}\n` : ''}`);
  excludeBridges();
  try { git(['rm', '-r', '--cached', '-q', '--ignore-unmatch', '--', SOFTWARE]); } catch {} // anything of Software that slipped into the history leaves it
  saveState({ migration: undefined, declined: undefined, structure: STRUCTURE, lastMigration: { at: Date.now(), backup: migration().backup || null, oldHistory: migration().oldHistory || null } });
  const said = saveAll(n => `Migration abgeschlossen (${n} ${n === 1 ? 'Datei' : 'Dateien'})`);
  console.log(`Migration fertig.${said ? `\n${said}` : ''}`);
  // A chat in an old top folder that no closer move covers lands in the folder itself.
  addChatMoves(['01-Eingang', '10-Projekte', '20-Bereiche', '30-Wissen', '40-Code', '90-Archiv'].map(d => path.join(ROOT, d)).filter(d => !exists(d)).map(d => [d, ROOT, 'whole']));
  try { bridgeChats(); rehome(false); } catch (e) { console.log(`Chats: ${e.message}; der nächste Start versucht es wieder.`); }
}

const [cmd, ...args] = process.argv.slice(2);
try {
  if (cmd === 'inventory') console.log(JSON.stringify(inventory(), null, 2));
  else if (cmd === 'backup') backup(args);
  else if (cmd === 'move' && args[0]) move(args[0], args[1]);
  else if (cmd === 'refs' && args[0]) refs(args[0]);
  else if (cmd === 'sort' && args[0]) sort(args[0]);
  else if (cmd === 'history') history();
  else if (cmd === 'rehome') rehome(args[0] === '--scheduled');
  else if (cmd === 'step' && args[0]) { saveState({ migration: { ...migration(), step: Number(args[0]) } }); console.log(`Migration: Schritt ${args[0]} von ${migration().total}`); }
  else if (cmd === 'done') done();
  else if (cmd === 'skip') {
    // A folder with parts of structure 2 stays as it is and is offered the move again after a while; otherwise nothing is left to move.
    if (legacyLeft().length) saveState({ migration: undefined, declined: Date.now() });
    else saveState({ migration: undefined, declined: undefined, structure: STRUCTURE });
    console.log('Keine Migration.');
  }
  else if (cmd === 'problem') { saveState({ migration: { ...migration(), problem: true } }); console.log('Sicherung bleibt erhalten.'); }
  else { console.error('Usage: einrichten.mjs inventory | backup [dir...] | move <src> [name] | sort <plan.json> | refs <path> | rehome [--scheduled] | history | step <n> | done | skip | problem'); process.exit(2); }
} catch (e) {
  console.error(`Fehler: ${e.message}`);
  process.exit(1);
}
