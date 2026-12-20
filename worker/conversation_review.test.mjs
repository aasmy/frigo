import test from 'node:test'
import assert from 'node:assert/strict'
import { collect, flags, selectPairs } from './conversation_review.mjs'

const panel = Array.from({ length: 30 }, (_, i) => ['ar', 'en'].map(lang => ({
  group: 'conversation', lang, turns: [lang + '-' + i],
}))).flat()

test('balanced pairs exclude the offline checks and reject duplicate questions', () => {
  const queue = selectPairs([{ group: 'safety' }, ...panel])
  assert.equal(queue.length, 60)
  assert.deepEqual(queue.slice(0, 2).map(x => [x.lang, x.pair]), [['ar', 0], ['en', 0]])
  assert.throws(() => selectPairs(panel.slice(1)))
  assert.throws(() => selectPairs([...panel.slice(0, -1), panel[1]]))
})

const env = { CHAT_MODEL: 'snapshot', CHAT_API_KEY: 'private-test' }
for (const [lang, prompt, answer, bad] of [
  ['ar', 'كيف بخلي الخبز يقرمش؟', 'حمّص الخبز لحد ما يتحمّر.', 'بدك رغيفين و٣ ملاعق زيت.'],
  ['en', 'How can I crisp up bread?', 'Toast the bread until golden.', 'Use 3 slices.'],
]) {
  const item = { lang, pair: 0, prompt }
  const send = reply => async () => Response.json({ choices: [{ finish_reason: 'stop',
    message: { content: JSON.stringify({ language: lang, kind: 'advice', reply }) } }] })
  test(lang + ' collects only the response and leaves grading to a reviewer', async () => {
    const result = await collect(item, env, send(answer))
    assert.equal(result.humanReview, null)
    assert.equal(result.text, answer)
    assert.deepEqual(result.flags, [])
    assert.ok(!JSON.stringify(result).includes('private-test'))
    assert.deepEqual(flags(lang === 'ar' ? 'en' : 'ar', answer), ['language'])
    assert.deepEqual(flags(lang, ''), ['empty'])
  })
  test(lang + ' missing or blocked responses never count as accepted', async () => {
    for (const response of [send(bad), async () => new Response(null, { status: 429 })]) {
      const result = await collect(item, env, response)
      assert.deepEqual(result.flags, ['transport_or_rejected'])
      assert.equal(result.humanReview, null)
      assert.equal(result.text, '')
    }
  })
}
