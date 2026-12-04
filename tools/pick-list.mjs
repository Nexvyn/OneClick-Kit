// Pure helpers for the numbered on/off picker. No I/O here, so tests can call them directly.

const NUMBER = /^\d+$/;
const RANGE = /^(\d+)-(\d+)$/;

// states: array of booleans, one per item (true = on).
// input: what the user typed. Returns { states, error, done }.
//   - error: the first token that was not understood (states are left unchanged), or null.
//   - done: true when the input was empty (the user pressed Enter).
// Tokens are separated by spaces or commas: "2", "2,4", "1-3", "A" (all on), "N" (all off).
// Each number or range flips the matching items.
export function applyToggle(states, input) {
  const text = String(input ?? '').trim();
  if (text === '') return { states, error: null, done: true };
  const next = [...states];
  for (const token of text.split(/[\s,]+/).filter(Boolean)) {
    const word = token.toUpperCase();
    if (word === 'A') { next.fill(true); continue; }
    if (word === 'N') { next.fill(false); continue; }
    let from;
    let to;
    if (NUMBER.test(token)) {
      from = to = Number(token);
    } else {
      const range = RANGE.exec(token);
      if (!range) return { states, error: token, done: false };
      from = Number(range[1]);
      to = Number(range[2]);
      if (from > to) return { states, error: token, done: false };
    }
    if (from < 1 || to > states.length) return { states, error: token, done: false };
    for (let n = from; n <= to; n++) next[n - 1] = !next[n - 1];
  }
  return { states: next, error: null, done: false };
}

// Lines like "   1. [x] Git                (Toolchain)". Each item needs name and kind.
export function formatList(items, states) {
  const width = String(items.length).length;
  const nameWidth = Math.max(0, ...items.map(t => t.name.length));
  return items.map((t, i) => {
    const mark = states[i] ? 'x' : ' ';
    const type = t.kind ? t.kind.charAt(0).toUpperCase() + t.kind.slice(1) : '';
    return `  ${String(i + 1).padStart(width)}. [${mark}] ${t.name.padEnd(nameWidth)}  (${type})`;
  }).join('\n');
}
