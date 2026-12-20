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
  fruit: /\b(?:apples?|pears?)\b|تفاح|اجاص|كمثر/,
  milk: /milk|حليب/,
  cucumber: /cucumber|خيار/,
  mint: /mint|نعن/,
  pizza: /pizza|بيتزا/,
  sumac: /salad|slaw|fattoush|سلط|فتوش/,
}

const pan = /\b(?:skillets?|pans?|frying pans?)\b|مقلا|مقلي|طاس[ةه]/
const oven = /\bovens?\b|فرن/
const dairy = /dairy|yogh?urt|milk|butter|البان|حليب|لبن|زبادي|زبد[هة]/
const citrus = /lemon|citrus|ليمون|حمضيات/
const oil = /olive oil|\boil\b|زيت/
const mushroom = /mushroom|فطر|مشروم/
const needs = {
  acid: [citrus], tang: [/vinegar|خل(?![\p{L}])/u],
  sesame: [/sesame|tahini|سمسم|طحين[ةه]/], roast: [oven, topics.roast],
  toast: [pan, topics.toast], pizza: [pan], beans: [/bean|فاصول/, citrus, oil],
  sumac: [/sumac|سماق/], depth: [mushroom], bitter: [topics.onion],
  fruit: [citrus], cucumber: [dairy, topics.mint, topics.cucumber],
  whisk: [dairy], butter: [dairy], milk: [dairy],
  mint: [topics.sieve, topics.cucumber, topics.mint, oil],
  mushrooms: [pan, mushroom], pastry: [oven],
  stalks: [topics.stalks, oil], chives: [topics.chives],
  oats: [topics.oats, /pepper|فلفل/], onion: [topics.onion],
  rice: [topics.rice], pepper: [topics.pepper], greens: [topics.greens],
  sieve: [topics.sieve], squash: [topics.squash, /pasta|معكرون|باستا/],
}
const normalize = value => value.toLowerCase().replaceAll('’', "'").normalize('NFKD').replace(/[\p{M}ـ]/gu, '')
const deny = /\b(?:no|without|out of|avoid|allergic|(?:don't|do not|can't|cannot|won't|can not) (?:have|use|eat|add|tolerate)|skip|excluding)\b|بلا|بدون|من (?:غير|دون)|ما (?:عندي|معي|في|بدي|بقي|ضل|باكل|بستخدم|بقدر|فيني|اقدر|بستعمل)|لا (?:استطيع|اتناول|اريد|استخدم)|حساسي|ممنوع/g

const broken = /\b(?:broken|unavailable|not working|doesn't work)\b|خربان|عطلان|معطل|ما بيشتغل|مش شغال/
const boundary = /[.!?؟؛;]|(?:,|،)?\s+(?=but\b|i (?:have|can|found|do)\b|بس |وعندي |معي |عندي )/
// Scope negation to a clause, preserving coordinated exclusions such as
// "no oven or pan". Never infer availability from an assistant suggestion.
function exclusions(line) {
  const result = []
  if (/\b(?:lemon|citrus)[- ]free\b/.test(line)) result.push('citrus')
  if (/\b(?:vegan|dairy[- ]free)\b|نباتي (?:صرف|بالكامل)|خال[ي]? من (?:ال)?البان/.test(line)) result.push('dairy')
  for (const match of line.matchAll(deny)) {
    const tail = line.slice(match.index + match[0].length)
    // "Without peeling tomatoes" excludes the operation, not the tomatoes.
    if (/^\s*(?:peel(?:ing)?\b|ما (?:ا|ن)?قشر|تقشير)/.test(tail)) continue
    result.push(tail.split(boundary, 1)[0].split(/[,،]\s*(?=شو|كيف|ممكن|فيك|can |how |what )/i, 1)[0])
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

// A specific problem takes precedence over a recipe for the same food.
// These shortcuts can only select a reviewed tip after checking exclusions.
const hands = /\b(?:hands?|palms?|fingers?|fingertips?)\b|ايد|يدي|يداي|اصابع|كفي/
const sticks = /stick|cling|glue|لزق|لصق|التصاق|عالق|علق/
const browning = /\bbrown(?:s|ing)?\b|darken|discolou?r|turn dark|اسمرار|سمر|سود|سواد|غمق|غميق|اغماق|تغير لون/
const salty = /\b(?:too salty|over[ -]?salt\w*|excess salt|too much salt)\b|مالح[ةه]? (?:كتير|زيادة|بزيادة|جدا)|(?:طلع|صار)[ت]? مالح|ملح(?:ه[ا]?|تي)? (?:زا[ئي]د|كتير|زيادة)|(?:زدت|كترت|زودت) (?:ال)?ملح|ملوح[ةه] (?:عالي|زا)/
function specificProblem(text) {
  if ((salty.test(text) || /(?:شورب|يخن|سلط)\S* .{0,15}مالح/.test(text)) &&
      !/not too salty|(?:مش|مو|فطور|تارت|سناك|بدي شي) مالح|avoid|اتجنب|حتى ما/.test(text)) {
    return 'dilute'
  }
  if (topics.pastry.test(text) && /soggy|wet base|بتعجن|معجن|مبلل/.test(text) &&
      /bottom|base|underneath|قاع|من تحت/.test(text)) return 'pastry'
  if (topics.rice.test(text) && hands.test(text) && sticks.test(text) &&
      !/\b(?:pan|pot|spoon)\b|طنجر|قدر|مقلا|ملعق/.test(text)) return 'rice'
  if (topics.fruit.test(text) && browning.test(text) &&
      !/oven|roast|bake|pie\b|stove|carameli|فرن|شوي|تارت|كرمل/.test(text)) return 'fruit'
}

export function matchAdvice(prompt, history, preferences) {
  const latest = normalize(prompt)
  const last = normalize(history.at(-2)?.text ?? '')
  const context = equipmentFollowUp(prompt) && Object.values(topics).some(pattern => pattern.test(latest))
    ? latest
    : latest + ' ' + last
  const restrictions = [latest, ...history.filter(m => m.role === 'user')
    .map(m => normalize(m.text))].flatMap(exclusions)
  const avoids = preferences?.match(/Avoids: (.*?)\. Max cooking time:/)?.[1]
  if (avoids && avoids !== 'nothing') restrictions.push(normalize(avoids))
  if (/^Diet: vegan\./i.test(preferences ?? '')) restrictions.push('dairy')
  const blocked = key => needs[key]?.some(rule => restrictions.some(r => rule.test(r)))
  const problem = specificProblem(latest)
  if (problem) return blocked(problem) ? { choices: [] } : { tip: problem }
  const choices = Object.keys(advice).filter(key => {
    if (!topics[key].test(context)) return false
    if (blocked(key)) return false
    if (key === 'fruit' && !browning.test(context)) return false
    if (key === 'cucumber' && !topics.whisk.test(context)) return false
    if ((key === 'tang' || key === 'sumac') &&
        !/tang|bright|acid|lemon|citrus|vinegar|حموض|حمض|ليمون|حامض|خل /.test(context)) return false
    if (key === 'crunch' &&
        !/topping|garnish|nut|soup|porridge|oat|crouton|وجه|اضاف|مكسرات|شورب|حساء|شوفان/.test(context)) return false
    if (key === 'pizza' && !/warm|reheat|heat up|سخن|تسخين|حمي/.test(context)) return false
    if (key === 'rice' && !hands.test(context)) return false
    if (key === 'stalks' && !/stem|stalk|عيدان|سيقان/.test(context)) return false
    if (key === 'mint' && !/tomato|بندور|طماطم/.test(context)) return false
    return true
  })
  return { choices }
}
