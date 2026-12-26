// Run with Node.js 22.7 or later, or with --experimental-default-type=module.
import assert from 'node:assert/strict';
import {exportMarkdown, importMarkdown, importPlainText, letterSheets, shortcutAt} from '../ui/markdown.js';

const seal = {text:'A', shape:'round', color:'oxblood'};
for (const text of ['Dear [Name],', '[Name]:', 'Dear [unfinished Name', '    Yours, Name', '\tName',
                    '👋\r\n\t**literal** & Name', '    [Name]']) {
  const original = {text, formatting:[{location:text.indexOf('Name'),length:4,emphasis:5}], seal};
  assert.deepEqual(importMarkdown(exportMarkdown(original)), original);
}
const raw = '[**link**](path_(x)) ![*alt*](image.png) [*text*][ref]\n    **example**\n\t*literal*\n~~~\n    **literal**\n~~~';
assert.deepEqual(importMarkdown(raw), {text:raw, formatting:[]});
assert.equal(exportMarkdown({text:raw}), raw);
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
