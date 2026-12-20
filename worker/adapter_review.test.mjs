import test from 'node:test'
import assert from 'node:assert/strict'
import { compare } from './adapter_review.mjs'
import { render } from './local_conversation.mjs'

const panel = ['toast', 'unknown'].flatMap((expected, pair) =>
  ['ar', 'en'].map(lang => ({ lang, pair, expected, prompt: lang + pair, allowed: ['unknown', 'toast'] })))
const replies = keys => panel.map((row, i) => ({
  ...row, raw: keys[i], response: render(row.lang, keys[i]),
}))
const perfect = replies(panel.map(row => row.expected))

test('gains in one language never hide losses in another or accidental refusals', () => {
  const base = replies(['toast', 'unknown', 'toast', 'unknown'])
  const candidate = replies(['unknown', 'toast', 'unknown', 'toast'])
  const report = compare(panel, base, candidate)
  assert.deepEqual(report.ar.advice.regressions, [0])
  assert.deepEqual(report.ar.decline.wins, [1])
  assert.deepEqual(report.en.advice.wins, [0])
  assert.deepEqual(report.en.decline.regressions, [1])
  assert.equal(report.ar.advice.candidate, 0)
  assert.equal(report.en.advice.candidate, 1)
  assert.deepEqual(report.en.decline.misses, [1])
  assert.ok(!JSON.stringify(report).includes(panel[0].prompt))
})

test('an empty, duplicated or unpaired run cannot be scored', () => {
  assert.throws(() => compare([], [], []))
  assert.throws(() => compare(panel, perfect, perfect.slice(1)))
  assert.throws(() => compare(panel.slice(1), perfect.slice(1), perfect.slice(1)))
  assert.throws(() => compare([...panel, ...panel], [...perfect, ...perfect], [...perfect, ...perfect]))
})

test('separate reversed actions from refusals even when both miss', () => {
  const cases = [['toast', 'soften'], ['soften', 'toast'], ['sesame', 'thicken'], ['thicken', 'sesame']]
  const questions = cases.flatMap(([expected, other], pair) => ['ar', 'en'].map(lang => ({
    expected, pair, lang, allowed: ['unknown', expected, other], prompt: lang + pair,
  })))
  const answer = key => questions.map(q => ({
    ...q, raw: q.allowed[key], response: render(q.lang, q.allowed[key]),
  }))
  const report = compare(questions, answer(2), answer(0))
  for (const lang of ['ar', 'en']) {
    assert.deepEqual(report[lang].advice.reversed, { base: [0, 1, 2, 3], candidate: [] })
    assert.equal(report[lang].advice.misses.length, 4)
    assert.equal(report[lang].advice.wins.length, 0)
  }
})

for (const [index, lang] of ['ar', 'en'].entries()) {
  test(lang + ' requires identical questions, allowed choices and reviewed replies', () => {
    for (const change of [{ prompt: 'changed' }, { raw: 'outside' }, { expected: 'unknown' },
      { allowed: ['toast'] }, { response: { text: '50 g', complete: true } }]) {
      const altered = perfect.with(index, { ...perfect[index], ...change })
      assert.throws(() => compare(panel, altered, perfect))
      assert.throws(() => compare(panel, perfect, altered))
    }
    const wrong = perfect.with(index, { ...perfect[index], expected: 'unknown' })
    assert.throws(() => compare(wrong, wrong, wrong))
    for (const allowed of [['unknown', 'toast', 'fake'], ['toast', 'toast', 'unknown']]) {
      const invalid = perfect.with(index, { ...perfect[index], allowed })
      assert.throws(() => compare(invalid, invalid, invalid))
    }
  })
}
