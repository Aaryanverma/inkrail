import assert from 'node:assert/strict';
import test from 'node:test';
import {hearthShade} from '../ui/hearth.js';

test('Hearth glow fades over four flame frames, including the loop boundary', () => {
  // Two 6 Hz samples, each repeated in four ten-byte frame records.
  const edits = new Uint8Array(80);
  for (let frame = 0; frame < 8; frame++) edits[frame*10+9] = frame < 4 ? 12 : 4;
  const glow = Array.from({length:8}, (_,frame) => hearthShade(edits,frame));
  assert.deepEqual(glow, [.04, .06, .08, .10, .12, .10, .08, .06]);
});
