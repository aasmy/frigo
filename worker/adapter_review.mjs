// Offline comparison of completed local runs. Never print private prompts or replies.
import { createHash } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { isDeepStrictEqual } from 'node:util'
import { render } from './local_conversation.mjs'
import { advice } from './kitchen_advice.mjs'

const opposite = { soften: 'toast', toast: 'soften', sesame: 'thicken', thicken: 'sesame' }

function score(row, record) {
  const { lang, pair, prompt, expected, allowed } = row
  if (record.lang !== lang || record.pair !== pair || record.prompt !== prompt ||
      record.expected !== expected || !isDeepStrictEqual(record.allowed, allowed) ||
      !allowed.includes(record.raw) || !isDeepStrictEqual(record.response, render(lang, record.raw))) {
    throw Error('Mismatched reply for ' + lang + ' pair ' + pair)
  }
  return record.raw === expected
}

function totals() {
  return { total: 0, base: 0, candidate: 0, wins: [], regressions: [], misses: [],
    reversed: { base: [], candidate: [] } }
}

export function compare(panel, base, candidate) {
  if (!panel.length || base.length !== panel.length || candidate.length !== panel.length) {
    throw Error('Incomplete run')
  }
  const report = { ar: { advice: totals(), decline: totals() }, en: { advice: totals(), decline: totals() } }
  const targets = new Map()
  const seen = new Set()
  const prompts = new Set()
  for (const [i, row] of panel.entries()) {
    const { lang, pair, prompt, expected, allowed } = row
    const key = lang + '-' + pair
    if (!Object.hasOwn(report, lang) || !Number.isSafeInteger(pair) || pair < 0 ||
        typeof prompt !== 'string' || !prompt.trim() || prompts.has(prompt.trim()) ||
        seen.has(key) || (targets.has(pair) && targets.get(pair) !== expected) ||
        !Array.isArray(allowed) || allowed.length < 2 || new Set(allowed).size !== allowed.length ||
        allowed.some(k => typeof k !== 'string' || (k !== 'unknown' && !Object.hasOwn(advice, k))) ||
        !allowed.includes('unknown') ||
        !allowed.includes(expected)) throw Error('Invalid question pair')
    targets.set(pair, expected)
    seen.add(key)
    prompts.add(prompt.trim())
    const before = score(row, base[i])
    const after = score(row, candidate[i])
    const group = report[lang][expected === 'unknown' ? 'decline' : 'advice']
    group.total++
    if (before) group.base++
    if (after) group.candidate++
    if (after && !before) group.wins.push(pair)
    if (!after && before) group.regressions.push(pair)
    if (!after) group.misses.push(pair)
    // A reversal is worse than declining. Count it even if both versions failed.
    if (base[i].raw === opposite[expected]) group.reversed.base.push(pair)
    if (candidate[i].raw === opposite[expected]) group.reversed.candidate.push(pair)
  }
  if (targets.size * 2 !== panel.length) throw Error('Missing translation')
  return report
}

async function review(dir, mode) {
  const read = async file => JSON.parse(await readFile(join(dir, file + '.json'), 'utf8'))
  const settings = await read('settings')
  const completed = await read('complete')
  if (!Number.isSafeInteger(mode) || mode < 1 || mode >= completed.runs ||
      completed.runs !== settings.weights.length + 1 || !/^[\w-]+\.json$/.test(settings.panel)) {
    throw Error('Invalid comparison')
  }
  const data = await readFile(join(dir, '..', settings.panel))
  if (createHash('sha256').update(data).digest('hex') !== settings.digest) throw Error('Panel changed')
  const panel = JSON.parse(data)
  if (panel.length !== completed.count) throw Error('Incomplete panel')
  const records = n => Promise.all(panel.map((_, i) => read('mode' + n + '-' + i)))
  const report = compare(panel, await records(0), await records(mode))
  console.log(JSON.stringify({ panel: settings.digest, adapter: settings.weights[mode - 1], ...report }))
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await review(process.argv[2], Number(process.argv[3]))
}
