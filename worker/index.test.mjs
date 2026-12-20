import test from 'node:test'
import assert from 'node:assert/strict'
import { handle } from './index.mjs'

const id = '705656e8-81f4-44d0-8f41-787b11f4f7aa'
const allowed = { limit: async () => ({ success: true }) }
const env = {
  INSTALL_LIMIT: allowed, NETWORK_LIMIT: allowed,
  VISION_KEY: 'test-key', VISION_MODEL: 'vision',
  TEXT_TOKEN: 'test-token', TEXT_MODEL: 'text',
}
const receipt = { prompt: 'eggs 2.50', format: 'json' }
const image = { image: 'YWJj', mime: 'image/jpeg' }
function request(path, input, install = id) {
  return new Request('https://example.org/v1/' + path, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json', 'X-Frigo-Install': install,
      'CF-Connecting-IP': '192.0.2.1',
    },
    body: JSON.stringify(input),
  })
}

test('sends only selected fields, with the secret in the upstream header', async () => {
  for (const photo of [{}, image]) {
    let sent
    const result = await handle(request('vision', {
      ...receipt, ...photo, url: 'https://other.example', tools: ['search'],
    }), env, async (url, options) => {
      sent = { url, ...options }
      return Response.json({ candidates: [{ content: { parts: [{ text: '{}' }] } }] })
    })
    assert.deepEqual(await result.json(), { text: '{}' })
    assert.equal(new URL(sent.url).hostname, 'generativelanguage.googleapis.com')
    assert.equal(sent.headers['x-goog-api-key'], env.VISION_KEY)
    assert.equal(sent.redirect, 'error')
    assert.ok(!sent.url.includes(env.VISION_KEY))
    assert.ok(!JSON.stringify(sent).includes(id))
    const data = JSON.parse(sent.body)
    assert.equal(data.tools, undefined)
    const parts = data.contents[0].parts
    assert.equal(parts.length, photo.image ? 2 : 1)
    assert.equal(parts[1]?.inline_data.data, photo.image)
  }
})

test('forwards chat turns and system context to the text provider', async () => {
  const chat = { format: 'text', prompt: 'more', system: 'kitchen',
    history: [{ role: 'user', text: 'hi' }, { role: 'model', text: 'hello' }] }
  let sent
  const result = await handle(request('text', chat), env, async (_, options) => {
    sent = options
    return Response.json({ choices: [{ message: { content: 'answer' } }] })
  })
  assert.equal(sent.headers.Authorization, 'Bearer ' + env.TEXT_TOKEN)
  assert.deepEqual(JSON.parse(sent.body).messages.map(m => m.role),
    ['system', 'user', 'assistant', 'user'])
  assert.deepEqual(await result.json(), { text: 'answer' })
})

test('rejects unsupported routes, bodies, installation IDs and disabled providers', async () => {
  let calls = 0
  const send = () => { calls++ }
  for (const [req, status] of [
    [request('other', receipt), 404],
    [request('vision', receipt, 'new'), 400],
    [request('vision', { ...receipt, prompt: 'x'.repeat(65537) }), 400],
    [request('text', { ...receipt, ...image }), 400],
    [request('vision', { ...receipt, ...image, mime: 'text/html' }), 400],
    [request('vision', { ...receipt, history: [{ role: 'system', text: 'x' }] }), 400],
    [request('vision', null), 400],
  ]) {
    assert.equal((await handle(req, env, send)).status, status)
  }
  assert.equal((await handle(request('vision', receipt), {}, send)).status, 503)
  assert.equal(calls, 0)
})

test('both providers share burst limits and neither can call upstream when blocked', async () => {
  for (const [binding, key] of [['INSTALL_LIMIT', id], ['NETWORK_LIMIT', '192.0.2.1']]) {
    const deny = { limit: async args => {
      assert.equal(args.key, key)
      return { success: false }
    } }
    for (const path of ['vision', 'text']) {
      const result = await handle(request(path, receipt), { ...env, [binding]: deny },
        () => { throw Error('unexpected request') })
      assert.equal(result.status, 429)
    }
  }
})

test('upstream error bodies and failures stay private', async () => {
  for (const status of [200, 403, 429, 500]) {
    const result = await handle(request('vision', receipt), env,
      async () => new Response('private upstream error', { status }))
    assert.equal(result.status, status === 429 ? 429 : 502)
    assert.equal(await result.text(), '{}')
    assert.equal(result.headers.get('Cache-Control'), 'no-store')
  }
})


const report = {
  platform: 'android', build: 42, category: 'state', source: 'unhandled',
  frames: ['features/scan/scan_screen.dart:35', 'main.dart:12'],
}

test('records only structured failure details with inference disabled', async () => {
  const rows = []
  const target = { INSTALL_LIMIT: allowed, NETWORK_LIMIT: allowed,
    DIAGNOSTICS: { writeDataPoint: row => rows.push(row) } }
  const res = await handle(request('diagnostics', report), target, () => assert.fail())
  assert.equal(res.status, 200)
  assert.deepEqual(rows, [{
    indexes: ['android'], doubles: [42],
    blobs: ['android', 'unhandled', 'state', report.frames[0], report.frames.join(' ')],
  }])
  assert.equal((await handle(request('diagnostics', report), env)).status, 503)
  target.NETWORK_LIMIT = { limit: async () => ({success: false}) }
  assert.equal((await handle(request('diagnostics', report), target)).status, 429)
  assert.equal(rows.length, 1)
})

test('rejects messages, raw stacks, invalid builds and extra fields', async () => {
  const target = {...env, DIAGNOSTICS: { writeDataPoint: () => assert.fail() }}
  for (const change of [{message:'private'}, {frames:['file:///local/receipt.jpg']},
    {frames:Array(6).fill('main.dart:1')}, {category:'unknown input'},
    {build:1.5}, {source:'other'}, {platform:'my phone'}]) {
    assert.equal((await handle(request('diagnostics', {...report, ...change}), target)).status, 400)
  }
})

const scan = {
  platform: 'ios', build: 8, source: 'gallery',
  outcome: 'saved', reader: 'fallback', edited: true,
}

test('scan metrics are optional, rate limited and independent of inference', async () => {
  const rows = []
  const target = { INSTALL_LIMIT: allowed, NETWORK_LIMIT: allowed,
    SCAN_METRICS: { writeDataPoint: row => rows.push(row) } }
  const send = () => handle(request('scan-metrics', scan), target, () => assert.fail())
  assert.equal((await handle(request('scan-metrics', scan), env)).status, 503)
  assert.equal((await send()).status, 200)
  target.NETWORK_LIMIT = { limit: async () => ({success: false}) }
  assert.equal((await send()).status, 429)
  assert.deepEqual(rows, [{
    indexes: ['ios'], doubles: [8, 1],
    blobs: ['ios', 'gallery', 'saved', 'fallback'],
  }])
})

test('scan metrics reject free text and inconsistent outcomes', async () => {
  const target = {...env, SCAN_METRICS: { writeDataPoint: () => assert.fail() }}
  for (const change of [{merchant:'private'}, {outcome:'Milk'}, {source:'demo'},
    {platform:'tablet'}, {build:0}, {reader:'none'}, {edited:1},
    {outcome:'cancelled'}, {outcome:'quota', reader:'none'}]) {
    assert.equal((await handle(request('scan-metrics', {...scan, ...change}), target)).status, 400)
  }
})

test('recipe traffic uses a separate limit and never sends private request fields upstream', async () => {
  const limits = []
  const library = {
    MEALDB_KEY: 'example', RECIPE_LIMIT: { limit: async ({key}) => {
      limits.push(key)
      return {success:true}
    } },
  }
  for (const query of ['filter.php?i=chicken_breast', 'random.php', 'lookup.php?i=123']) {
    const result = await handle(request('recipes', { query, prompt: 'private' }), library, async (url, options) => {
      assert.equal(url, 'https://www.themealdb.com/api/json/v1/example/' + query)
      assert.equal(options.redirect, 'error')
      assert.equal(options.body, undefined)
      assert.equal(options.headers, undefined)
      return Response.json({meals: null, private: true})
    })
    assert.deepEqual(await result.json(), {meals:null})
  }
  assert.equal(limits.length, 6)
})

test('recipe proxy rejects unrecognized operations, missing credentials and bad feeds', async () => {
  const library = {MEALDB_KEY:'example', RECIPE_LIMIT:allowed}
  let calls = 0
  const send = async () => {calls++; return Response.json({error:'bad feed'})}
  for (const query of ['unknown.php', 'lookup.php?i=x', 'filter.php?i=milk&other=1', '../test', null]) {
    assert.equal((await handle(request('recipes',{query}),library,send)).status,400)
  }
  const valid = () => request('recipes', {query:'random.php'})
  for (const key of [undefined,'1']) {
    assert.equal((await handle(valid(),{...library, MEALDB_KEY:key},send)).status,503)
  }
  assert.equal((await handle(valid(),{...library, RECIPE_LIMIT:{limit:async()=>({success:false})}},send)).status,429)
  assert.equal(calls,0)
  assert.equal((await handle(valid(),library,send)).status,502)
})

test('private chat forwards validated exchanges only, leaving structured calls alone', async () => {
  const settings = { ...env, KITCHEN_CHAT_URL: 'https://kitchen.example/v1/text', KITCHEN_CHAT_TOKEN: 'k'.repeat(32) }
  for (const route of ['vision', 'text']) {
    const dialog = { prompt: 'any other way?', system: 'Stock: carrots', format: 'text',
      history: [{ role: 'user', text: 'lunch?' }, { role: 'model', text: 'soup' }] }
    const result = await handle(request(route, {
      ...dialog, history: dialog.history.map(t => ({ ...t, extra: id })), url: 'https://other.example',
    }), { ...settings, TEXT_TOKEN: undefined, VISION_KEY: undefined }, async (url, options) => {
      assert.equal(url, settings.KITCHEN_CHAT_URL)
      assert.equal(options.headers.Authorization, 'Bearer ' + settings.KITCHEN_CHAT_TOKEN)
      assert.deepEqual(JSON.parse(options.body), dialog)
      assert.ok(!JSON.stringify(options).includes(id))
      assert.equal(options.redirect, 'error')
      return Response.json({ text: 'roast them' })
    })
    assert.deepEqual(await result.json(), { text: 'roast them' })
    let target
    await handle(request(route, receipt), settings, async url => {
      target = url
      return new Response('', { status: 503 })
    })
    assert.ok(target && target !== settings.KITCHEN_CHAT_URL)
  }
})

test('broken private chat configuration and upstream failure never switch providers', async () => {
  const chat = request('text', { format: 'text', prompt: 'hello' })
  const settings = { ...env, KITCHEN_CHAT_TOKEN: 'x'.repeat(32) }
  let calls = 0
  const failed = async () => { calls++; throw Error('offline') }
  for (const url of [undefined, 'http://host/v1/text', 'https://host/v1/text?secret', 'broken']) {
    assert.equal((await handle(chat.clone(), { ...settings, KITCHEN_CHAT_URL: url }, failed)).status, 503)
  }
  assert.equal(calls, 0)
  const configured = { ...settings, KITCHEN_CHAT_URL: 'https://host/v1/text' }
  assert.equal((await handle(chat, configured, failed)).status, 502)
  assert.equal(calls, 1)
})


test('rejects looping chat replies without filtering receipt lines', async () => {
  const chat = { format: 'text', prompt: 'How do I finish it?' }
  for (const [text, expected] of [
    ['Mix well. Mix well! MIX WELL', 502],
    ['حرّك شوي، حرّك شوي، حرك شوي', 502],
    ['1.5–1.5–1.5–1.5', 502],
    ['1 cup milk, 1 cup flour, 1 cup sugar', 502],
    ['Stir again. Stir again.', 200],
  ]) {
    for (const [route, settings, body] of [
      ['vision', env, { candidates: [{ finishReason: 'STOP', content: { parts: [{ text }] } }] }],
      ['text', env, { choices: [{ finish_reason: 'stop', message: { content: text } }] }],
      ['text', { ...env, KITCHEN_CHAT_URL: 'https://example.org/v1/text',
        KITCHEN_CHAT_TOKEN: 'x'.repeat(32) }, { text, complete: true }],
    ]) {
      const result = await handle(request(route, chat), settings, async () => Response.json(body))
      assert.equal(result.status, expected)
      assert.deepEqual(await result.json(), expected === 200 ? { text } : {})
    }
  }
  const items = JSON.stringify(['1 cup milk', '1 cup milk', '1 cup milk'])
  const result = await handle(request('text', receipt), env, async () =>
    Response.json({ choices: [{ message: { content: items } }] }))
  assert.deepEqual(await result.json(), { text: items })
})

test('never forwards partial or filtered text as a completed reply', async () => {
  const chat = { format: 'text', prompt: 'What comes next?' }
  for (const [route, settings, body, status] of [
    ...['STOP', 'MAX_TOKENS', 'SAFETY', null].map(finishReason => [
      'vision', env, { candidates: [{ finishReason, content: { parts: [{ text: 'Add' }] } }] },
      finishReason === 'STOP' ? 200 : 502,
    ]),
    ...['stop', 'length', 'content_filter', 'tool_calls', null].map(finish_reason => [
      'text', env, { choices: [{ finish_reason, message: { content: 'Add' } }] },
      finish_reason === 'stop' ? 200 : 502,
    ]),
    ['text', { ...env, KITCHEN_CHAT_URL: 'https://example.org/v1/text',
      KITCHEN_CHAT_TOKEN: 'x'.repeat(32) }, { text: 'Add', complete: false }, 502],
  ]) {
    const result = await handle(request(route, chat), settings, async () => Response.json(body))
    assert.equal(result.status, status)
    assert.deepEqual(await result.json(), status === 200 ? { text: 'Add' } : {})
  }
})
