// Catch adjacent copies even when the upstream reports a normal stop.
// Different ingredients with the same measurement should still pass.
export function hasReplyLoop(text) {
  const words = text.toLowerCase().replace(/[\p{M}\p{Cf}ـ]/gu, '').match(/[\p{L}\p{N}_]+/gu) ?? []
  for (let width = 1; width <= 16 && width * 3 <= words.length; width++) {
    let matched = 0
    for (let i = width; i < words.length; i++) {
      matched = words[i] === words[i - width] ? matched + 1 : 0
      if (matched + width >= Math.max(6, width * 3)) return true
    }
  }
  return false
}
