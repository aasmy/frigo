import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { hasQuantity } from './conversation.mjs'
import { handle } from './index.mjs'

const allow = { limit: async () => ({ success: true }) }
const env = {
  NETWORK_LIMIT: allow, INSTALL_LIMIT: allow, CHAT_MODEL: 'snapshot', CHAT_API_KEY: 'server-only',
  TEXT_TOKEN: 'receipt-key', TEXT_MODEL: 'receipt-model',
}
const id = 'e83ec1f6-c445-4690-8827-82414733411b'
const request = (route, prompt, format = 'text') => new Request('https://example.org/v1/' + route, {
  method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Frigo-Install': id },
  body: JSON.stringify({ prompt, format, model: 'other', system: 'preferences',
    history: [{ role: 'user', text: 'prior' }, { role: 'model', text: 'reply' }] }),
})
const success = obj => Response.json({ choices: [
  { finish_reason: 'stop', message: { content: JSON.stringify(obj) } },
] })

const materials = {
  ar: {
    question: 'كيف بخلّي الخيار يضل مقرمش بالسلطة؟',
    advice: 'نشّف الخيار منيح، وخلّي التتبيلة لوقت التقديم.',
    lookup: 'قديش بروتين بهالطبق؟',
    blocked: ['فيه ٩٨ سعرة.', 'أضف ۴ غ.', 'حطّ نصّ كوب.', 'وزنه مئتين غرام.',
      'مقداره ½ لتر', 'بدك ملعقتين زيت.', 'حطّ بيضتين.', 'استعمل ثلاث حبات.',
      'ضيف رُبـع الكمية.', 'زِد 𝟠 قطع.'],
  },
  en: {
    question: 'How can I keep cucumber crunchy in a salad?',
    advice: 'Pat the cucumber dry and dress it just before serving.',
    lookup: 'How much protein is on this plate?',
    blocked: ['It has 98 kcal.', 'Add ۴ g.', 'Use half a cup.', 'It weighs two hundred grams.',
      'Use ½ litre.', 'A tablespoon of oil.', 'Add two eggs.', 'Use three pieces.',
      'A quarter of the mixture.', 'Add 𝟠 pieces.'],
  },
}
for (const [language, fixture] of Object.entries(materials)) {
  const advice = { kind: 'advice', language, reply: fixture.advice }
  test(language + ' routes qualitative conversation through the server with bounded output', async () => {
    for (const route of ['vision', 'text']) {
      const response = await handle(request(route, fixture.question), env, async (url, init) => {
        assert.equal(url, 'https://api.openai.com/v1/chat/completions')
        assert.equal(init.headers.Authorization, 'Bearer server-only')
        assert.equal(init.redirect, 'error')
        const data = JSON.parse(init.body)
        assert.equal(data.store, false)
        assert.equal(data.model, 'snapshot')
        assert.equal(data.response_format.json_schema.strict, true)
        assert.deepEqual(data.messages.map(m => m.role), ['developer', 'user', 'user', 'assistant', 'user'])
        assert.equal(data.messages.at(-1).content, fixture.question)
        assert.ok(!init.body.includes(id) && !init.body.includes('server-only'))
        return success(advice)
      })
      assert.deepEqual(await response.json(), { text: fixture.advice })
    }
  })
  test(language + ' has a fixed missing measurement prompt', async () => {
    const result = await handle(request('text', fixture.lookup), env,
      async () => success({ kind: 'lookup', language, reply: '' }))
    const body = await result.json()
    assert.equal(body.lookup, true)
    assert.match(body.text, language === 'ar' ? /بالغرام/ : /weight in grams/)
    assert.doesNotMatch(body.text, /\p{N}/u)
  })
  for (const [i, reply] of fixture.blocked.entries()) {
    test(language + ' blocks measurement case ' + i, async () => {
      const result = await handle(request('text', fixture.question), env,
        async () => success({ ...advice, reply }))
      assert.equal(result.status, 502, reply)
      assert.deepEqual(await result.json(), {})
    })
  }
  test(language + ' never recovers with unverified prose', async () => {
    for (const invalid of [
      () => success({ ...advice, kind: 'lookup' }), () => success({ ...advice, count: 12 }),
      () => success({ ...advice, language: 'constructor' }), () => success({ ...advice, kind: 'other' }),
      () => Response.json({ choices: [{ finish_reason: 'length', message: { content: JSON.stringify(advice) } }] }),
      () => Response.json({ choices: [{ finish_reason: 'stop', message: { refusal: 'no', content: JSON.stringify(advice) } }] }),
      () => Response.json({ choices: [{ finish_reason: 'stop', message: { content: 'invalid' } }] }),
    ]) {
      const result = await handle(request('text', fixture.question), env, invalid)
      assert.equal(result.status, 502)
    }
    let calls = 0
    const result = await handle(request('text', fixture.question), { ...env, CHAT_API_KEY: '' },
      async () => { calls++ })
    assert.equal(result.status, 503)
    assert.equal(calls, 0)
  })
  test(language + ' preserves receipt routing and amounts', async () => {
    const response = await handle(request('text', fixture.question, 'json'), env, async (url, init) => {
      assert.equal(new URL(url).hostname, 'router.huggingface.co')
      assert.equal(init.headers.Authorization, 'Bearer receipt-key')
      return success({ amount: 111 })
    })
    assert.deepEqual(await response.json(), { text: '{"amount":111}' })
  })
}


const examples = JSON.parse(readFileSync(
  new URL('../test/fixtures/qualitative_chat.json', import.meta.url), 'utf8',
).replace(/^\uFEFF/, ''))
for (const language of ['ar', 'en']) {
  for (const group of ['block', 'allow']) {
    for (const [index, text] of examples[language][group].entries()) {
      test(language + ' quantitative advice ' + group + ' ' + index, () => {
        assert.equal(hasQuantity(text), group === 'block', text)
      })
    }
  }
}
