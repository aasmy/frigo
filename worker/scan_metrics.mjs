export function scanMetrics(data, env, reply) {
  if (!env.SCAN_METRICS) return reply(503)
  const { build, platform, source, outcome, reader, edited } = data
  const reviewed = ['discarded', 'retried', 'saved'].includes(outcome)
  if (!Number.isSafeInteger(build) || build < 1 || build > 2147483647 ||
      !['android', 'ios'].includes(platform) ||
      !['camera', 'gallery'].includes(source) ||
      (!reviewed && !['quota', 'cancelled', 'pickerError', 'unreadable', 'readError', 'interrupted'].includes(outcome)) ||
      !(reviewed ? ['hosted', 'local', 'fallback'].includes(reader) : reader === 'none') ||
      typeof edited !== 'boolean' || (edited && !reviewed) ||
      Object.keys(data).length !== 6) return reply(400)
  try {
    env.SCAN_METRICS.writeDataPoint({
      indexes: [platform],
      blobs: [platform, source, outcome, reader],
      doubles: [build, Number(edited)],
    })
    return reply(200)
  } catch {
    return reply(503)
  }
}
