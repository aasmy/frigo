import { advice } from './kitchen_advice.mjs'

// Screen the topic separately from the model. A related ingredient alone
// is insufficient when two tips concern different uses of the same food.
const topics = {
  separate: /beet|شمندر|بنجر/,
  herbs: /basil|bruise|حبق|ريحان/,
  toast: /bread|pita|خبز|رغيف/,
  sesame: /tahini|طحين[ةه]/,
  bitter: /bitter|مر[هة]|مرار|مر(?:$|\s)/,
  chives: /chives?|ثوم معمر|ثوم المعمر/,
  store: /herbs?|parsley|cilantro|اعشاب|بقدونس|كزبر/,
  pastry: /tart|pie|pastry|تارت|فطير/,
  acid: /soup|stew|شورب|حساء|يخن/,
  squash: /pumpkin|squash|قرع|يقطين/,
  depth: /stew|يخن/,
  drain: /sandwich|سندوي|ساندوي/,
  roast: /chickpeas?|garbanz|حمص/,
  tang: /salad|slaw|سلط|فتوش/,
  rice: /\brice\b|رز/,
  pepper: /peppers?|فلفل|فليفل/,
  onion: /onions?|بصل(?!ص)/,
  greens: /radish|فجل/,
  sieve: /tomato|بندور|طماطم/,
  patties: /patt(y|ies)|burger|اقراص|برغر/,
  mushrooms: /mushroom|فطر|مشروم/,
  butter: /butter|زبد/,
  whisk: /yogu?rt|yoghurt|لبن|زبادي/,
  dilute: /strong|overpower|salty|excess|too much|طاغ|مالح|ملح زايد|قوي/,
  stalks: /parsley|بقدونس/,
  oats: /\boats?\b|oatmeal|شوفان/,
  popcorn: /popcorn|فشار|بوشار/,
  beans: /beans?|dip|dressing|فاصول|غموس|تتبيل|صوص/,
  crunch: /crunch|crisp|soggy|قرمش|تطري|تطرى/,
  fruit: /apple|pear|تفاح|اجاص|كمثر/,
  milk: /milk|حليب/,
  cucumber: /cucumber|خيار/,
  mint: /mint|نعن/,
  pizza: /pizza|بيتزا/,
  sumac: /salad|slaw|fattoush|سلط|فتوش/,
}

const pan = /\b(?:skillets?|pans?|frying pans?)\b|مقلا|مقلي|طاس[ةه]/
const oven = /\bovens?\b|فرن/
const needs = {
  acid: /lemon|citrus|ليمون|حمضيات/, tang: /vinegar|خل(?![\p{L}])/u,
  sesame: /sesame|tahini|سمسم|طحين[ةه]/, roast: oven,
  toast: pan, pizza: pan,
  beans: /bean|lemon|citrus|فاصول|ليمون|حمضيات/,
  sumac: /sumac|سماق/, depth: /mushroom|فطر/,
  bitter: /onion|بصل/, fruit: /lemon|citrus|ليمون|حمضيات/,
  cucumber: /yogurt|dairy|mint|لبن|نعن|حليب/,
  whisk: /yogurt|dairy|لبن|حليب/, butter: /butter|dairy|زبد/,
  milk: /milk|dairy|حليب/, mint: /tomato|cucumber|بندور|خيار|طماطم/,
  mushrooms: pan, pastry: oven,
}
const normalize = value => value.toLowerCase().replaceAll('’', "'").normalize('NFKD').replace(/[\p{M}ـ]/gu, '')
const deny = /\b(?:no|without|out of|avoid|allergic|don't have|do not have)\b|بلا|بدون|من غير|ما عندي|ما معي|ما في|ما بدي|ما بقي|ما ضل|حساسي/g

const broken = /\b(?:broken|unavailable|not working|doesn't work)\b|خربان|عطلان|معطل|ما بيشتغل|مش شغال/
const boundary = /[.!?؟؛;]|(?:,|،)?\s+(?=but\b|i (?:have|can|found|do)\b|بس |وعندي |معي |عندي )/
// Scope negation to a clause, preserving coordinated exclusions such as
// "no oven or pan". Never infer availability from an assistant suggestion.
function exclusions(line) {
  const result = []
  for (const match of line.matchAll(deny)) {
    const tail = line.slice(match.index + match[0].length)
    result.push(tail.split(boundary, 1)[0])
  }
  for (const clause of line.split(/[.!?؟؛;،,]/)) {
    if (broken.test(clause)) {
      if (oven.test(clause)) result.push('oven')
      if (pan.test(clause)) result.push('pan')
    }
  }
  return result
}

export function equipmentFollowUp(prompt) {
  const text = normalize(prompt)
  return (pan.test(text) || oven.test(text)) &&
    (broken.test(text) || text.search(deny) !== -1 || /\bhave\b|عندي|معي/.test(text))
}

export function candidates(prompt, history, preferences) {
  const latest = normalize(prompt)
  const last = normalize(history.at(-2)?.text ?? '')
  const context = equipmentFollowUp(prompt) && Object.values(topics).some(pattern => pattern.test(latest))
    ? latest
    : latest + ' ' + last
  const restrictions = [latest, ...history.filter(m => m.role === 'user')
    .map(m => normalize(m.text))].flatMap(exclusions)
  const avoids = preferences?.match(/Avoids: (.*?)\. Max cooking time:/)?.[1]
  if (avoids && avoids !== 'nothing') restrictions.push(normalize(avoids))
  return Object.keys(advice).filter(key => {
    if (!topics[key].test(context)) return false
    if (needs[key] && restrictions.some(r => needs[key].test(r))) return false
    if ((key === 'tang' || key === 'sumac') &&
        !/tang|bright|acid|lemon|citrus|vinegar|حموض|حمض|ليمون|حامض|خل /.test(context)) return false
    if (key === 'crunch' &&
        !/topping|garnish|nut|soup|porridge|oat|crouton|وجه|اضاف|مكسرات|شورب|حساء|شوفان/.test(context)) return false
    if (key === 'pizza' && !/warm|reheat|heat up|سخن|تسخين|حمي/.test(context)) return false
    if (key === 'rice' && !/hand|shap|ايد|يد|شكل/.test(context)) return false
    if (key === 'stalks' && !/stem|stalk|عيدان|سيقان/.test(context)) return false
    if (key === 'mint' && !/tomato|بندور|طماطم/.test(context)) return false
    return true
  })
}
