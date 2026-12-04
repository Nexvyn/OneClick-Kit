import { test } from 'node:test';
import assert from 'node:assert/strict';
import { applyToggle, formatList } from '../tools/pick-list.mjs';

const ALL_ON = [true, true, true, true];

test('a number flips one item', () => {
  assert.deepEqual(applyToggle(ALL_ON, '2'), { states: [true, false, true, true], error: null, done: false });
});

test('a range flips every item in it', () => {
  assert.deepEqual(applyToggle(ALL_ON, '1-3').states, [false, false, false, true]);
});

test('N switches everything off and A switches everything on', () => {
  assert.deepEqual(applyToggle(ALL_ON, 'N').states, [false, false, false, false]);
  assert.deepEqual(applyToggle([false, true, false, false], 'a').states, [true, true, true, true]);
});

test('empty input leaves the states alone and signals done', () => {
  assert.deepEqual(applyToggle(ALL_ON, ''), { states: ALL_ON, error: null, done: true });
  assert.deepEqual(applyToggle(ALL_ON, '   '), { states: ALL_ON, error: null, done: true });
});

test('a number outside the list is an error with that token', () => {
  const r = applyToggle(ALL_ON, '9');
  assert.equal(r.error, '9');
  assert.deepEqual(r.states, ALL_ON);
});

test('non-numeric input is an error', () => {
  const r = applyToggle(ALL_ON, 'x');
  assert.equal(r.error, 'x');
  assert.deepEqual(r.states, ALL_ON);
});

test('a backwards range is an error', () => {
  const r = applyToggle(ALL_ON, '3-1');
  assert.equal(r.error, '3-1');
  assert.deepEqual(r.states, ALL_ON);
});

test('comma-separated numbers both flip', () => {
  assert.deepEqual(applyToggle(ALL_ON, '2,4').states, [true, false, true, false]);
});

test('a bad token anywhere leaves every state unchanged', () => {
  const r = applyToggle(ALL_ON, '1 9');
  assert.equal(r.error, '9');
  assert.deepEqual(r.states, ALL_ON);
});

test('formatList ticks on items, numbers them and lines up the type column', () => {
  const items = [
    { name: 'Git', kind: 'toolchain' },
    { name: 'Node.js', kind: 'toolchain' },
    { name: 'Cursor', kind: 'application' },
  ];
  const lines = formatList(items, [true, false, true]).split('\n');
  assert.equal(lines[0], '  1. [x] Git      (Toolchain)');
  assert.equal(lines[1], '  2. [ ] Node.js  (Toolchain)');
  assert.equal(lines[2], '  3. [x] Cursor   (Application)');
});
