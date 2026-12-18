const frame = /^(?:[a-z0-9_]+\/){0,6}[a-z0-9_]+\.dart:\d{1,7}$/

export function diagnostics(data, env, reply) {
  if (!env.DIAGNOSTICS) return reply(503)
  const { build, platform, source, category, frames } = data
  if (!Number.isSafeInteger(build) || build < 1 || build > 2147483647 ||
      !['android', 'ios'].includes(platform) ||
      !['framework', 'unhandled'].includes(source) ||
      !['state', 'format', 'range', 'type', 'argument', 'timeout', 'framework', 'other'].includes(category) ||
      !Array.isArray(frames) || frames.length > 5 ||
      !frames.every(f => typeof f === 'string' && f.length <= 140 && frame.test(f)) ||
      Object.keys(data).length !== 5) return reply(400)
  try {
    env.DIAGNOSTICS.writeDataPoint({
      indexes: [platform],
      blobs: [platform, source, category, frames[0] || 'unknown', frames.join(' ')],
      doubles: [build],
    })
    return reply(200)
  } catch {
    return reply(503)
  }
}
