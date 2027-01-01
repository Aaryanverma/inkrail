// Run with Node.js 22.7 or later, or with --experimental-default-type=module.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {exportMarkdown, importMarkdown, importPlainText, joinSheets, letterSheets, shortcutAt} from '../ui/markdown.js';
import {hasLetterContent, maximumCount, normalizePolaroids} from '../ui/polaroid.js';

const seal = {text:'A', shape:'round', color:'oxblood'};
for (const text of ['Dear [Name],', '[Name]:', 'Dear [unfinished Name', '    Yours, Name', '\tName',
                    '👋\r\n\t**literal** & Name', '    [Name]']) {
  const original = {text, formatting:[{location:text.indexOf('Name'),length:4,emphasis:5}], seal};
  assert.deepEqual(importMarkdown(exportMarkdown(original)), original);
}
const raw = '[**link**](path_(x)) ![*alt*](image.png) [*text*][ref]\n    **example**\n\t*literal*\n~~~\n    **literal**\n~~~';
assert.deepEqual(importMarkdown(raw), {text:raw, formatting:[]});
assert.equal(exportMarkdown({text:raw}), raw);
// A closing style tag beside '*' changes how multiplication is parsed. A
// style inside a Markdown link would normally be read as literal source.
for (const [text, selection] of [
  ['10*20*30','10'], ['# 10*20*30','20'], ['Size 10*20*30','30'],
  ['Dear [friend](https://example.com)','friend'], ['![friend](photo.png)','friend'],
  ['[friend][ref]','friend'], ['[friend]: notes','friend'],
  ['[link](notes_(friend))','friend'], ['🖋\r\n> [a friend](notes)','friend']
]) {
  for (const emphasis of [1,2,4,8,16,3]) {
    const original = {text, formatting:[{location:text.indexOf(selection),length:selection.length,emphasis}]};
    const markdown = exportMarkdown(original);
    assert.deepEqual(importMarkdown(markdown), original, markdown);
  }
}
for (const text of ['Hello `Name`', 'Use ``a ` Name b``', 'Folder \\Name', 'C:\\notes\\Name', '👋 `first` then `Name`',
                    'Name [**link**](file) `code` \\path', '👋 _really_ ~~old~~ <em>text</em> & Name',
                    'An unfinished <em before Name']) {
  const original = {text, formatting:[{location:text.indexOf('Name'),length:4,emphasis:1}]};
  assert.deepEqual(importMarkdown(exportMarkdown(original)), original);
}
// The importer leaves Markdown inside link labels alone.
const links = '[`source`](notes) Name [**link**](file) \\path';
const linked = {text:links, formatting:[{location:links.indexOf('Name'),length:4,emphasis:1}]};
assert.equal(exportMarkdown(linked), '[`source`](notes) **Name** [**link**](file) \\path');
assert.deepEqual(importMarkdown(exportMarkdown(linked)), linked);

// Literal backticks and an actual code style must survive as distinct letters.
const literalCode = {text:'`code`', formatting:[]};
const styledCode = {text:'code', formatting:[{location:0,length:4,emphasis:16}]};
assert.deepEqual(importMarkdown(exportMarkdown(literalCode)), literalCode);
assert.equal(exportMarkdown(styledCode), '`code`');
assert.deepEqual(importMarkdown(exportMarkdown(styledCode)), styledCode);

const stray = "It's ` not ' and I mean it";
for (const [markup, emphasis] of [['**mean**',1], ['<u>mean</u>',4]]) {
  const original = {text:stray, formatting:[{location:stray.indexOf('mean'),length:4,emphasis}]};
  const oldExport = stray.replace('mean', markup);
  assert.deepEqual(importMarkdown(oldExport), original);
  assert.deepEqual(importMarkdown(exportMarkdown(original)), original);
  assert.deepEqual(importMarkdown(exportMarkdown({text:oldExport})), {text:oldExport, formatting:[]});
}
const mixed = importMarkdown('a ` then ``**raw**`` and *word*');
assert.equal(mixed.text, 'a ` then **raw** and word');
assert.deepEqual(mixed.formatting.map(run=>run.emphasis), [16,2]);
assert.equal(shortcutAt('`**literal**', '`**literal**'.length), null);
for (const [markdown, emphasis] of [['__word__',1], ['_word_',2], ['~~word~~',8], ['<em>word</em>',2]]) {
  assert.deepEqual(importMarkdown(markdown), {text:'word', formatting:[{location:0,length:4,emphasis}]});
}
for (const text of ['6*7*8', 'Size 123*45.5*7', 'A *literal* word', '# **literal**', '* *literal*',
                    'def __init__(self):', 'I _really_ mean it', '~~old~~', '<em>text</em>',
                    '> <strong>bold</strong> <u>underline</u> <del>strike</del>', '___literal___\f``a ` b``',
                    'A *literal* & [name]\fB', '<!--inkrail-inline-->\t**example**']) {
  assert.deepEqual(importMarkdown(exportMarkdown({text})), {text, formatting:[]});
}
assert.equal(shortcutAt('6*7*',4), null);
assert.equal(shortcutAt('*7*',3).emphasis, 2);
assert.equal(importMarkdown('*7*').text, '7');
assert.equal(importMarkdown('**bold**').formatting[0].emphasis, 1);
for (const newline of ['\n', '\r\n', '\r']) {
  const pageBreak = newline + '\f' + newline;
  const plain = 'one' + newline + pageBreak + pageBreak + newline + 'two';
  assert.deepEqual(letterSheets(importPlainText(plain)).map(p => p.text), ['one' + newline, '', newline + 'two']);
}

const {polaroid:photo} = JSON.parse(readFileSync(new URL('../../../scripts/fixtures/interactive-letter.json', import.meta.url)));
const second = {...photo, caption:'A "day" & <night>'};
const letter = {text:'👋 Hi\n~~~\nraw\f\fbye', formatting:[{location:3, length:2, emphasis:1}], seal,
  polaroids:[photo, second, {...photo, sheet:1}]};
assert.ok(exportMarkdown(letter).includes('alt="A &quot;day&quot; &amp; &lt;night&gt;"'));
assert.deepEqual(importMarkdown(exportMarkdown(letter)), letter);
const pages = letterSheets(letter);
assert.deepEqual(pages.map(p => p.polaroids), [[photo,second], [photo], undefined]);
pages.splice(1, 0, {text:''});
pages[0].text = 'Before\fafter';
assert.deepEqual(joinSheets(letter, pages).polaroids.map(p => p.sheet), [1,1,3]);

const photoLetter = {text:'', formatting:[], polaroids:[photo], seal};
assert.ok(hasLetterContent(photoLetter));
assert.deepEqual(importMarkdown(exportMarkdown(photoLetter)), photoLetter);
assert.deepEqual(joinSheets(photoLetter, [{text:''}]), {text:'', formatting:[]});
const markup = exportMarkdown({text:'', polaroids:[photo]});
for (const text of ['~~~\n\n' + markup, markup.replace(photo.jpeg, 'bad')]) {
  assert.deepEqual(importMarkdown(text), {text, formatting:[]});
}
const oversized = Buffer.from(photo.jpeg, 'base64');
const frame = oversized.indexOf(Buffer.from([0xff,0xc0]));
assert.ok(frame > 0);
oversized[frame + 5] = oversized[frame + 7] = 3;
const bad = [null, {sheet:0}, {...photo, sheet:1}, {...photo, sheet:-1}, {...photo, jpeg:photo.jpeg.slice(0,-4)},
  {...photo, jpeg:oversized.toString('base64')}, {...photo, jpeg:'" onclick="alert()'}];
assert.deepEqual(normalizePolaroids([...bad, photo], 1), [photo]);
assert.ok(!hasLetterContent({text:'', polaroids:bad}));
assert.equal(normalizePolaroids(Array(10).fill(photo)).length, maximumCount);
assert.equal(normalizePolaroids([{...photo, caption:'👨‍👩‍👧'.repeat(40)}])[0].caption, '👨‍👩‍👧'.repeat(32));
