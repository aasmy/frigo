// Only the three public recipe operations used by the kitchen can reach the library.
const query = /^(?:random\.php|lookup\.php\?i=[0-9]{1,12}|filter\.php\?i=[a-z]{3,40}(?:_[a-z]{3,40})?)$/

export async function recipes(data, env, send, reply) {
  if (typeof data.query !== 'string' || !query.test(data.query)) return reply(400)
  if (!env.MEALDB_KEY || env.MEALDB_KEY === '1') return reply(503)
  try {
    const url = 'https://www.themealdb.com/api/json/v1/' +
      encodeURIComponent(env.MEALDB_KEY) + '/' + data.query
    const response = await send(url, {
      redirect: 'error',
      signal: AbortSignal.timeout(4500),
    })
    if (!response.ok) return reply(response.status === 429 ? 429 : 502)
    const { meals } = await response.json()
    if (meals !== null && !Array.isArray(meals)) return reply(502)
    return reply(200, { meals })
  } catch {
    return reply(502)
  }
}
