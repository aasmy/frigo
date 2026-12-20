import { conversationRequest, hasQuantity, lookupHelp } from './conversation.mjs'
import { language, prepare, render, validate } from './local_conversation.mjs'
import { hasReplyLoop } from './reply_loop.mjs'
import { recipes } from './recipes.mjs'
import { scanMetrics } from './scan_metrics.mjs'
import { diagnostics } from './diagnostics.mjs'
import { subscription } from './subscriptions.mjs'

export { hasReplyLoop }

const maxImage = 8 * 1024 * 1024 // 6 MiB after base64 decoding
const maxText = 64 * 1024
const installId = /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/

function reply(status, data = {}) {
  return Response.json(data, { status, headers: { 'Cache-Control': 'no-store' } })
}

async function readInput(request, vision) {
  const max = maxText + (vision ? maxImage : 0)
  if (!request.body || Number(request.headers.get('content-length')) > max) return
  let size = 0
  let raw = ''
  const decoder = new TextDecoder()
  for await (const chunk of request.body) {
    size += chunk.byteLength
    if (size > max) return
    raw += decoder.decode(chunk, { stream: true })
  }
  return JSON.parse(raw + decoder.decode())
}

function inferenceInput(data, vision) {
  const { prompt, format, system = '', history = [], image, mime } = data
  if (!['json', 'text'].includes(format) || typeof prompt !== 'string' ||
      !prompt.trim() || typeof system !== 'string') return
  if (!Array.isArray(history) || history.length > 20 ||
      !history.every(h => ['user', 'model'].includes(h?.role) && typeof h.text === 'string')) return
  if (prompt.length + system.length + history.reduce((n, h) => n + h.text.length, 0) > maxText) return
  if (image !== undefined && (!vision || format !== 'json' ||
      !['image/jpeg', 'image/png', 'image/webp'].includes(mime) ||
      typeof image !== 'string' || image.length > maxImage ||
      !image.length || image.length % 4 || /[^A-Za-z0-9+/=]/.test(image))) return
  return { prompt, system, history, image, mime, json: format === 'json' }
}

function visionRequest({ prompt, system, history, image, mime, json }, env) {
  const parts = [{ text: prompt }]
  if (image) parts.push({ inline_data: { mime_type: mime, data: image } })
  return {
    url: 'https://generativelanguage.googleapis.com/v1beta/models/' +
      encodeURIComponent(env.VISION_MODEL) + ':generateContent',
    headers: { 'x-goog-api-key': env.VISION_KEY },
    body: {
      contents: [
        ...history.map(({ role, text }) => ({ role, parts: [{ text }] })),
        { role: 'user', parts },
      ],
      ...(system && { systemInstruction: { parts: [{ text: system }] } }),
      generationConfig: {
        temperature: json ? 0.2 : 0.6,
        maxOutputTokens: json ? 8192 : 2048,
        ...(json && { responseMimeType: 'application/json' }),
      },
    },
    extract: data => {
      const candidate = data.candidates?.[0]
      if (candidate?.finishReason !== undefined && candidate.finishReason !== 'STOP') return
      return candidate?.content?.parts?.filter(p => !p.thought).map(p => p.text).join('')
    },
  }
}

function textRequest({ prompt, system, history, json }, env) {
  return {
    url: 'https://router.huggingface.co/v1/chat/completions',
    headers: { Authorization: 'Bearer ' + env.TEXT_TOKEN },
    body: {
      model: env.TEXT_MODEL,
      messages: [
        ...(system ? [{ role: 'system', content: system }] : []),
        ...history.map(h => ({
          role: h.role === 'model' ? 'assistant' : 'user', content: h.text,
        })),
        { role: 'user', content: prompt },
      ],
      temperature: json ? 0.1 : 0.6,
      max_tokens: json ? 4096 : 2048,
      ...(json && { response_format: { type: 'json_object' } }),
    },
    extract: data => {
      const choice = data.choices?.[0]
      if (choice?.finish_reason !== undefined && choice.finish_reason !== 'stop') return
      return choice?.message?.content
    },
  }
}

function kitchenRequest({ prompt, history, system }, env) {
  const token = env.KITCHEN_CHAT_TOKEN
  if (typeof token !== 'string' || token.trim().length < 32) return
  let url
  try {
    url = new URL(env.KITCHEN_CHAT_URL)
  } catch {
    return
  }
  if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash) return
  const headers = { Authorization: 'Bearer ' + token }
  const turns = history.map(({ role, text }) => ({ role, text }))
  if (url.pathname === '/v1/chat/completions') {
    const plan = prepare({ format: 'text', prompt, system, history: turns })
    if (plan.lookup) return { local: { lookup: true, text: lookupHelp(plan.lang) } }
    if (!plan.body) return { local: { text: render(plan.lang, plan.tip ?? 'unknown').text, unmetered: true } }
    return {
      url: url.href, headers, body: plan.body,
      extract: data => {
        const { text } = validate(plan, data)
        // Only the gateway decides whether a reply used an allowance.
        return data.choices[0].message.content === 'unknown' ? { text, unmetered: true } : text
      },
    }
  }
  if (url.pathname !== '/v1/text') return
  return {
    url: url.href,
    headers,
    body: { format: 'text', prompt, system, history: turns },
    extract: data => data.complete === false ? undefined
      : data.lookup === true ? { lookup: language(prompt, system.includes('use Arabic') ? 'ar' : 'en') }
        : typeof data.text === 'string' ? data.text : undefined,
  }
}

export async function handle(request, env, send = fetch) {
  const { pathname } = new URL(request.url)
  const vision = pathname === '/v1/vision'
  const library = pathname === '/v1/recipes'
  const purchase = pathname === '/v1/subscription'
  const metrics = pathname === '/v1/scan-metrics'
  const report = metrics || pathname === '/v1/diagnostics'
  if (!library && !report && !purchase && !vision && pathname !== '/v1/text') return reply(404)
  if (request.method !== 'POST') return reply(405)
  if (request.headers.get('content-type')?.split(';')[0] !== 'application/json') return reply(415)
  const id = request.headers.get('x-frigo-install')
  if (!installId.test(id)) return reply(400)
  const hosted = env.CHAT_API_KEY !== undefined || env.CHAT_MODEL !== undefined
  const kitchen = !!(env.KITCHEN_CHAT_URL || env.KITCHEN_CHAT_TOKEN)
  const providerReady = vision ? env.VISION_KEY && env.VISION_MODEL : env.TEXT_TOKEN && env.TEXT_MODEL
  if (!library && !report && !purchase && !hosted && !kitchen && !providerReady) {
    return reply(503)
  }

  // The installation ID can be reset. Also limit bursts from the same network.
  const address = request.headers.get('CF-Connecting-IP') || 'unknown'
  const network = report ? 'reports:' + address : address
  if (library) {
    if (!env.RECIPE_LIMIT) return reply(503)
    if (!(await env.RECIPE_LIMIT.limit({ key: 'network:' + address })).success ||
        !(await env.RECIPE_LIMIT.limit({ key: 'install:' + id })).success) return reply(429)
  } else if (!(await env.NETWORK_LIMIT.limit({ key: network })).success ||
      !(await env.INSTALL_LIMIT.limit({ key: id })).success) return reply(429)

  let input
  try {
    const data = await readInput(request, vision)
    if (!data) return reply(400)
    if (library) return recipes(data, env, send, reply)
    if (metrics) return scanMetrics(data, env, reply)
    if (report) return diagnostics(data, env, reply)
    if (purchase) return subscription(data, env, send, reply)
    input = inferenceInput(data, vision)
  } catch {
    return reply(400)
  }
  if (!input) return reply(400)
  const chat = (hosted || kitchen) && !input.json
  if (!chat && !providerReady) return reply(503)
  if (chat && hosted && kitchen) return reply(503)
  let upstream
  try {
    upstream = chat ? (hosted ? conversationRequest(input, env) : kitchenRequest(input, env))
      : vision ? visionRequest(input, env) : textRequest(input, env)
  } catch {
    return reply(400)
  }
  if (!upstream) return reply(503)
  if (upstream.local) return reply(200, upstream.local)
  try {
    const response = await send(upstream.url, {
      method: 'POST',
      redirect: 'error',
      headers: { ...upstream.headers, 'Content-Type': 'application/json' },
      body: JSON.stringify(upstream.body),
      signal: AbortSignal.timeout(input.image ? 115000 : 38000),
    })
    if (!response.ok) return reply(response.status === 429 ? 429 : 502)
    const text = upstream.extract(await response.json())
    if (chat && text?.lookup) {
      return reply(200, { text: lookupHelp(text.lookup), lookup: true })
    }
    if (chat && kitchen && text?.unmetered === true) return reply(200, text)
    if (typeof text !== 'string' || !text.trim()) return reply(502)
    if (!input.json && (hasReplyLoop(text) || hasQuantity(text))) return reply(502)
    return reply(200, { text })
  } catch {
    return reply(502)
  }
}

export default {
  fetch(request, env) {
    return handle(request, env)
  },
}
