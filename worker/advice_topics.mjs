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

const needs = {
  acid: /lemon|citrus|ليمون|حمضيات/, tang: /vinegar|خل(?![\p{L}])/u,
  sesame: /sesame|tahini|سمسم|طحين[ةه]/, roast: /oven|فرن/,
  toast: /skillet|pan|مقلا|مقلي/, pizza: /skillet|pan|مقلا|مقلي/,
  beans: /bean|lemon|citrus|فاصول|ليمون|حمضيات/,
  sumac: /sumac|سماق/, depth: /mushroom|فطر/,
  bitter: /onion|بصل/, fruit: /lemon|citrus|ليمون|حمضيات/,
  cucumber: /yogurt|dairy|mint|لبن|نعن|حليب/,
  whisk: /yogurt|dairy|لبن|حليب/, butter: /butter|dairy|زبد/,
  milk: /milk|dairy|حليب/, mint: /tomato|cucumber|بندور|خيار|طماطم/,
  mushrooms: /skillet|pan|مقلا|مقلي/, pastry: /oven|فرن/,
}
const normalize = value => value.toLowerCase().normalize('NFKD').replace(/[\p{M}ـ]/gu, '')
const deny = /\b(?:no|without|out of|avoid|allergic|don't have|do not have)\b|بلا|بدون|من غير|ما عندي|ما في|ما بدي|ما بقي|ما ضل|حساسي/g

export function candidates(prompt, history, preferences) {
  const latest = normalize(prompt)
  const last = normalize(history.at(-2)?.text ?? '')
  const context = latest + ' ' + last
  const restrictions = [latest, ...history.filter(m => m.role === 'user').map(m => normalize(m.text))].flatMap(line =>
    [...line.matchAll(deny)].map(m => line.slice(m.index, m.index + 38)))
  const avoids = preferences?.match(/Avoids: (.*?)\. Max cooking time:/)?.[1]
  if (avoids && avoids !== 'nothing') restrictions.push(normalize(avoids))
  return Object.keys(advice).filter(key => {
    if (!topics[key].test(context)) return false
    if (needs[key] && restrictions.some(r => needs[key].test(r))) return false
    if ((key === 'tang' || key === 'sumac') &&
        !/tang|bright|acid|lemon|citrus|vinegar|حموض|حمض|ليمون|حامض|خل /.test(context)) return false
    if (key === 'crunch' &&
        !/topping|garnish|nut|soup|porridge|oat|crouton|وجه|اضاف|مكسرات|شورب|حساء|شوفان/.test(context)) return false
    if (key === 'rice' && !/hand|shap|ايد|يد|شكل/.test(context)) return false
    if (key === 'stalks' && !/stem|stalk|عيدان|سيقان/.test(context)) return false
    if (key === 'mint' && !/tomato|بندور|طماطم/.test(context)) return false
    return true
  })
}
