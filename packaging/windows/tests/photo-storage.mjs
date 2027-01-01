import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {exportMarkdown, joinSheets, letterSheets} from '../ui/markdown.js';
import {createLetterSaver, hasLetterContent} from '../ui/polaroid.js';

const {polaroid:photo} = JSON.parse(readFileSync(new URL('../../../scripts/fixtures/interactive-letter.json', import.meta.url)));
const letter = {id:'first', text:'Hello', polaroids:[photo]};
const hash = jpeg => createHash('sha256').update(jpeg, 'base64').digest('hex');
const sha256 = hash(photo.jpeg);

test('Prints awaiting sync keep their sheets, slots, and seal when writing and inserting pages', async () => {
  const seal = {text:'May', shape:'round', color:'navy'};
  const partial = {...letter, text:'\f\f', polaroids:[{...photo,sheet:1}], unavailablePhotoSheets:[0,0,2], seal};
  const sheets = letterSheets(partial);
  assert.deepEqual(sheets.map(p=>p.unavailablePhotoSheets), [[0,0],undefined,[0]]);
  assert.ok(sheets.every(hasLetterContent));
  sheets.splice(1,0,{text:''});
  sheets[0] = {...sheets[0], text:'before\fafter'};
  const updated = joinSheets(partial,sheets);
  assert.deepEqual(updated.unavailablePhotoSheets,[1,1,4]);
  assert.equal(updated.polaroids[0].sheet,3);
  assert.deepEqual(updated.seal,seal);
  assert.equal(hasLetterContent(letterSheets(updated)[2]),false);
  const sent = [];
  const save = createLetterSaver(page => { sent.push(page); return [sha256]; });
  await save(updated);
  await save({...updated, text:updated.text+'!'});
  assert.deepEqual(sent[1].unavailablePhotoSheets,[1,1,4]);
  assert.equal(sent[1].polaroids[0].sha256,sha256);
  const hiddenOnly = {text:'',unavailablePhotoSheets:[0],seal};
  assert.deepEqual(joinSheets(hiddenOnly,letterSheets(hiddenOnly)).seal,seal);
});

test('Autosaves send only new JPEGs, preserving captions, order and export data', async () => {
  const sent = [];
  const save = createLetterSaver(page => {
    sent.push(page);
    return page.polaroids?.map(p => p.sha256 ?? hash(p.jpeg));
  });
  await save(letter);
  const bytes = Buffer.from(photo.jpeg, 'base64');
  bytes[15] = 2; // A second JPEG with a different JFIF density.
  const added = {...photo, jpeg:bytes.toString('base64')};
  const edited = {...letter, text:'Hello\fagain', polaroids:[added, {...photo, sheet:1, caption:'New'}, {...photo, sheet:1}]};
  await save(edited);
  assert.deepEqual(sent[0], letter);
  assert.deepEqual(sent[1].polaroids, [added, {sheet:1, sha256, caption:'New'}, {sheet:1, sha256, caption:photo.caption}]);
  await save({...edited, text:'Hello\fagain!'});
  assert.deepEqual(sent[2].polaroids.map(p => p.sha256), [hash(added.jpeg), sha256, sha256]);
  assert.ok(sent[2].polaroids.every(p => !('jpeg' in p)));
  assert.ok(exportMarkdown(edited).includes(photo.jpeg));
  await save({id:letter.id, text:'No photos'});
  await save(letter);
  assert.deepEqual(sent[4], letter);
  const copy = {...letter, id:'copy'};
  await save(copy);
  assert.deepEqual(sent[5], copy);
});

test('Only a missing photo request retries with the original bytes', async () => {
  const sent = [];
  const save = createLetterSaver(page => {
    sent.push(page);
    if (sent.length === 2) return {needPhotoData:true};
    if (sent.length === 4) throw Error('Changed on disk');
    return [sha256];
  });
  await save(letter);
  const edit = {...letter, text:'Hello again'};
  await save(edit);
  assert.equal(sent[1].polaroids[0].sha256, sha256);
  assert.deepEqual(sent[2], edit);
  await assert.rejects(save(edit), /Changed on disk/);
  assert.equal(sent.length, 4);
});

test('Hosts without a hash reply keep receiving complete letters', async () => {
  for (const reply of [null, true, [], ['bad']]) {
    const save = createLetterSaver(page => { assert.deepEqual(page, letter); return reply; });
    await save(letter);
    await save(letter);
  }
});
