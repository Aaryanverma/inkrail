// GitHub Pages publishes docs/ only. Copy the desktop renderer, stock art,
// licensed fonts and sound intact. No letters or user data go into this build.
import {copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync} from 'node:fs';

const root = new URL('../', import.meta.url);
const check = process.argv.includes('--check');
const output = new URL('docs/reader/', root);
const ui = new URL('packaging/windows/ui/', root);
const resources = new URL('Sources/Inkrail/Resources/', root);

function sync(source, name) {
  const target = new URL(name, output);
  if (existsSync(target) && readFileSync(source).equals(readFileSync(target))) return;
  if (check) throw new Error(`Outdated reader file: ${name}. Run node scripts/sync-letter-reader.mjs`);
  copyFileSync(source, target);
}

if (!check) {
  mkdirSync(new URL('assets/', output), {recursive:true});
  mkdirSync(new URL('vendor/uqr/', output), {recursive:true});
}
for (const name of ['defaults', 'emboss', 'handwriting', 'writing-fonts', 'letter-images', 'letter-template', 'seal-lettering', 'share', 'qr-card', 'qr-data', 'vendor/uqr/uqr']) {
  sync(new URL(name + '.js', ui), name + '.js');
}
sync(new URL('vendor/uqr/LICENSE.txt', ui), 'vendor/uqr/LICENSE.txt');
const files = ['InteractiveLetter.html', 'ProtectedInteractiveLetter.html', 'paper-grain.webp', 'maker-mark.png', 'letter-opening.mp3',
  'ReaderCard-direct.png', 'ReaderCard-file.png'];
for (const name of readdirSync(resources)) {
  if (/^(?:LetterEffect-[a-zA-Z]+\.html|letter-seal-[a-z]+-[a-z]+\.png|[\w-]+(?:-OFL\.txt|\.woff2))$/.test(name)) {
    files.push(name);
  }
}
for (const name of files) sync(new URL(name, resources), 'assets/' + name);
