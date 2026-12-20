// Private web preview. No upstream configuration is read from the browser.
import { createServer } from 'node:http'
import { prepare, render, validate } from './local_conversation.mjs'

const origin = 'http://127.0.0.1:8481'
const limit = 64 * 1024

export function localInference(key, send = fetch) {
  if (!key?.trim()) throw Error('Missing local session')
  return async body => {
    const response = await send('http://127.0.0.1:8483/v1/chat/completions', {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(35000),
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + key },
      body: JSON.stringify(body),
    })
    if (!response.ok) throw Error('Local completion unavailable')
    return response.json()
  }
}

export function previewServer(infer) {
  let pending = false
  return createServer({ requestTimeout: 10000, headersTimeout: 5000 }, async (req, res) => {
    const finish = (status, result) => {
      res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' })
      res.end(result ? JSON.stringify(result) : undefined)
    }
    const h = req.headers
    if (h.host !== '127.0.0.1:' + req.socket.localPort || h.origin !== origin ||
        req.url !== '/v1/text') return finish(403)
    res.setHeader('Access-Control-Allow-Origin', origin)
    if (req.method === 'OPTIONS') {
      res.setHeader('Access-Control-Allow-Headers', 'Content-Type, X-Frigo-Install')
      res.setHeader('Access-Control-Allow-Methods', 'POST')
      return finish(204)
    }
    if (req.method !== 'POST' || h['x-frigo-install'] !== 'preview' ||
        !/^application\/json(?:;|$)/i.test(h['content-type'] ?? '')) return finish(403)
    let request
    try {
      const chunks = []
      let size = 0
      for await (const chunk of req) {
        size += chunk.length
        if (size > limit) return finish(413)
        chunks.push(chunk)
      }
      request = prepare(JSON.parse(Buffer.concat(chunks).toString('utf8')))
    } catch {
      return finish(400)
    }
    if (request.lookup) return finish(200, { lookup: true })
    if (request.tip || request.unknown) return finish(200, render(request.lang, request.tip ?? 'unknown'))
    if (pending) return finish(429)
    pending = true
    try {
      finish(200, validate(request, await infer(request.body)))
    } catch {
      finish(502)
    } finally {
      pending = false
    }
  })
}
