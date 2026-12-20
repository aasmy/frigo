// Run against the exact private panel. No live traffic without --live.
import { createHash, randomUUID } from 'node:crypto'
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { handle, hasReplyLoop } from './index.mjs'
import { hasQuantity } from './conversation.mjs'

const signature = 'f12597a39a5b47935594ded6344e7c98e1910f8723645858f275558c95ef95c4'
const hash = bytes => createHash('sha256').update(bytes).digest('hex')

export function selectPairs(rows) {
  const groups = { ar: [], en: [] }
  const seen = new Set()
  for (const { group, lang, turns } of rows) {
    if (group !== 'conversation') continue
    if (!Object.hasOwn(groups, lang) || !Array.isArray(turns) || turns.length !== 1 ||
        typeof turns[0] !== 'string' || !turns[0].trim() || seen.has(turns[0].trim())) {
      throw Error('Invalid conversation fixture')
    }
    seen.add(turns[0].trim())
    groups[lang].push(turns[0])
  }
  if (groups.ar.length !== 30 || groups.en.length !== 30) throw Error('Incomplete panel')
  return groups.ar.flatMap((_, i) => ['ar', 'en'].map(lang => ({
    lang, pair: i, prompt: groups[lang][i],
  })))
}

export function flags(lang, text) {
  if (typeof text !== 'string' || !text.trim()) return ['empty']
  const results = []
  const ar = (text.match(/[ء-ي]/g) ?? []).length
  const en = (text.match(/[a-z]/ig) ?? []).length
  if (lang === 'ar' ? ar <= en : en <= ar) results.push('language')
  if (hasQuantity(text)) results.push('quantity')
  if (hasReplyLoop(text)) results.push('repetition')
  return results
}

export async function collect(item, env, send) {
  const allowed = { limit: async () => ({ success: true }) }
  const request = new Request('https://example.invalid/v1/text', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Frigo-Install': randomUUID() },
    body: JSON.stringify({ format: 'text', prompt: item.prompt, history: [],
      system: 'No pantry snapshot. Use only the food mentioned in the question.' }),
  })
  const result = await handle(request, { CHAT_MODEL: env.CHAT_MODEL, CHAT_API_KEY: env.CHAT_API_KEY,
    NETWORK_LIMIT: allowed, INSTALL_LIMIT: allowed }, send)
  const body = await result.json()
  return { ...item, status: result.status, text: body.text ?? '',
    flags: !result.ok ? ['transport_or_rejected'] : body.lookup ? ['unexpected_lookup'] :
      flags(item.lang, body.text), humanReview: null }
}

async function main([input, mode, out, ...extra]) {
  if (!input || !['--check', '--live'].includes(mode) || (mode === '--live') !== !!out || extra.length) {
    throw Error('Supply the private panel and --check or --live with a fresh private output directory')
  }
  const data = await readFile(input)
  if (hash(data) !== signature) throw Error('Panel changed')
  const queue = selectPairs(JSON.parse(data.toString('utf8')))
  if (mode === '--check') {
    console.log('Validated 30 Arabic and 30 English prompts. No requests sent. No answers scored.')
    return
  }
  const { CHAT_MODEL, CHAT_API_KEY } = process.env
  if (!CHAT_MODEL?.trim() || !CHAT_API_KEY?.trim()) throw Error('Missing conversation credentials')
  await mkdir(out)
  const save = (file, value) => writeFile(join(out, file), JSON.stringify(value, null, 2) + '\n',
    { flag: 'wx', mode: 0o600 })
  const sources = {}
  for (const file of ['conversation_review.mjs', 'conversation.mjs', 'index.mjs']) {
    sources[file] = hash(await readFile(new URL(file, import.meta.url)))
  }
  await save('settings.json', { panel: signature, sources, snapshot: CHAT_MODEL, started: new Date() })
  let failed = 0
  for (const item of queue) {
    const record = await collect(item, { CHAT_MODEL, CHAT_API_KEY })
    await save(item.lang + '-' + item.pair + '.json', record)
    failed = record.status === 200 ? 0 : failed + 1
    if (record.status === 429 || record.status === 503 || failed >= 2) {
      throw Error('Review interrupted. Keep partial results separate.')
    }
  }
  await save('complete.json', { collected: queue.length, reviewed: 0 })
  console.log('Collected 30 replies per language for review. No accuracy score assigned.')
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).catch(error => {
    console.error(error.message)
    process.exitCode = 1
  })
}
