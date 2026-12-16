// HyperFrames reads audio from files, not from data: URLs. Before a render,
// this writes every embedded <audio> (voice, music) next to the composition
// and points src at the file. An embedded video becomes its still picture
// (as on a PDF page): its start depends on the presenter's clicks, HyperFrames
// needs it fixed. Used by render.sh and render.ps1 on a temp copy (FFmpeg is there).
// Usage: node media.mjs <index.html>
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const file = process.argv[2];
const dir = path.dirname(file);
let n = 0, v = 0;
const html = fs.readFileSync(file, 'utf8').replace(/(<audio\b[^>]*?\bid="([^"]+)"[^>]*?\bsrc=")data:audio\/mpeg;base64,([^"]+)"/g, (_, head, id, b64) => {
  fs.writeFileSync(path.join(dir, `${id}.mp3`), Buffer.from(b64, 'base64'));
  n++;
  return `${head}${id}.mp3"`;
}).replace(/<video src="data:video\/mp4;base64,([^"]+)">[\s\S]*?<\/video>/g, (_, b64) => {
  const name = `kp-video-${++v}`, mp4 = path.join(dir, `${name}.mp4`), png = path.join(dir, `${name}.png`);
  fs.writeFileSync(mp4, Buffer.from(b64, 'base64'));
  // The still the presenter shows on entering: 1.5 s in, the middle of shorter videos.
  const dur = Number(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', mp4]).toString()) || 0;
  execFileSync('ffmpeg', ['-v', 'error', '-y', '-ss', String(Math.min(1.5, dur / 2)), '-i', mp4, '-frames:v', '1', png]);
  fs.rmSync(mp4);
  return `<img class="kp-vstill" src="${name}.png" alt="">`;
});
fs.writeFileSync(file, html);
if (n) console.log(`${n} Tonspur(en) für HyperFrames abgelegt.`);
if (v) console.log(`${v} Video(s) als Standbild für HyperFrames (im Browser-Export laufen sie mit Ton).`);
