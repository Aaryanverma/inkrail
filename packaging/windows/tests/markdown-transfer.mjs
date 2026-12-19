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
for (const text of ['Hello `Name`', 'Use ``a ` Name b``', 'Folder \\Name', 'C:\\notes\\Name', '👋 `first` then `Name`']) {
  const original = {text, formatting:[{location:text.indexOf('Name'),length:4,emphasis:1}]};
  assert.deepEqual(importMarkdown(exportMarkdown(original)), original);
}
const untouched = {text:'Name [**link**](file) `code` \\path', formatting:[{location:0,length:4,emphasis:1}]};
assert.equal(exportMarkdown(untouched), '**Name** [**link**](file) `code` \\path');
assert.equal(importMarkdown('`code`').formatting[0].emphasis, 16);
for (const text of ['6*7*8', 'Size 123*45.5*7', 'A *literal* word', '# **literal**', '* *literal*',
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
