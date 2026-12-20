import { advice, followUps } from './kitchen_advice.mjs'

// Screen the topic separately from the model. A related ingredient alone
// is insufficient when two tips concern different uses of the same food.
const topics = {
  separate: /beet|شمندر|بنجر/,
  herbs: /basil|bruise|حبق|ريحان/,
  toast: /bread|pita|خبز|رغيف/,
  sesame: /tahini|طحين[ةه]/,
  bitter: /bitter|(?:^|[^\p{L}])(?:مر[هة]?|(?:ال)?مرار[هة]?)(?!\p{L})/u,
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
const water = /\bwater\b|(?:^|\s)(?:ال)?(?:مي|ماء|مي[هة])(?!\p{L})/u
const sesame = /sesame|tahini|سمسم|طحين[ةه]/
const oven = /\bovens?\b|فرن/
const dairy = /dairy|yogh?urt|milk|butter|البان|حليب|لبن|زبادي|زبد[هة]/
const citrus = /lemon|citrus|ليمون|حمضيات/
const oil = /olive oil|\boil\b|زيت/
const mushroom = /mushroom|فطر|مشروم/
const needs = {
  acid: [citrus], tang: [/vinegar|خل(?![\p{L}])/u],
  sesame: [sesame, water], thicken: [sesame], soften: [pan, topics.toast, water],
  roast: [oven, topics.roast],
  ovenBread: [oven, topics.toast], toast: [pan, topics.toast], pizza: [pan], beans: [/bean|فاصول/, citrus, oil],
  sumac: [/sumac|سماق/], depth: [mushroom], bitter: [topics.onion],
  fruit: [citrus], cucumber: [dairy, topics.mint, topics.cucumber],
  whisk: [dairy], butter: [dairy], milk: [dairy],
  mint: [topics.sieve, topics.cucumber, topics.mint, oil],
  mushrooms: [pan, mushroom], pastry: [oven],
  stalks: [topics.stalks, oil], chives: [topics.chives],
  oats: [topics.oats, /pepper|فلفل/], onion: [topics.onion],
  spreadRice: [topics.rice], askRice: [topics.rice], grains: [topics.rice], potRice: [topics.rice],
  rice: [topics.rice], pepper: [topics.pepper], greens: [topics.greens],
  sieve: [topics.sieve], squash: [topics.squash, /pasta|معكرون|باستا/],
}
const normalize = value => value.toLowerCase().replaceAll('’', "'").normalize('NFKD').replace(/[\p{M}ـ]/gu, '')
const deny = /\b(?:no|without|out of|avoid|allergic|(?:don't|do not|can't|cannot|won't|can not) (?:have|use|eat|add|tolerate)|skip|excluding)\b|بلا|بدون|من (?:غير|دون)|(?:^|\s)لا (?=مقلا|طاس|فرن)|ما (?:عندي|معي|في|بدي|بقي|ضل|باكل|بستخدم|بقدر|فيني|اقدر|بستعمل)|لا (?:استطيع|اتناول|اريد|استخدم)|حساسي|ممنوع/g

const broken = /\b(?:broken|unavailable|not working|doesn't work)\b|خربان|عطلان|معطل|ما بيشتغل|مش شغال|مش موجود|مو موجود/
const boundary = /[.!?؟؛;]|(?:,|،)?\s+(?=but\b|i (?:have|can|found|do)\b|بس |وعندي |معي |عندي )/
// Scope negation to a clause, preserving coordinated exclusions such as
// "no oven or pan". Never infer availability from an assistant suggestion.
function exclusions(line) {
  const result = []
  if (/\b(?:lemon|citrus)[- ]free\b/.test(line)) result.push('citrus')
  if (/\b(?:vegan|dairy[- ]free)\b|نباتي (?:صرف|بالكامل)|خال[ي]? من (?:ال)?البان/.test(line)) result.push('dairy')
  for (const match of line.matchAll(deny)) {
    // Removing moisture or flavor from food does not mean the ingredient ran out.
    if (match[0] === 'out of' && /\b(?:sting|bite|heat|sharpness|bitterness|edge|burn|water|moisture|liquid|juice)\s*$/
      .test(line.slice(0, match.index))) continue
    const tail = line.slice(match.index + match[0].length).trimStart()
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
const pot = /\b(?:pot|pan|bottom|base|saucepan)\b|قاع|قعر|طنجر|القدر|الحل[ةه]/
const grains = /\b(?:itself|each other|together|clump\w*|grains?)\b|ببعض|بعضها|مع بعض|معجن|كتل/
const alternate = /another (?:way|option|idea)|alternative|what else|instead\??$|غير هال|طريقة تاني|طريق[هة] ثاني|بديل|غيرها/
const openFruit = /any (?:ideas|tips)|can you help|what can i do|شو (?:بعمل|اعمل|ممكن)|شو بتنصح|محتاج مساعد/
const riceIssue = /sticky|sticking|sticks?|clings?|clump\w*|يلزق|بلزق|يلصق|التصاق|ملزق|معجن/
const otherFood = (text, except) =>
  Object.entries(topics).some(([key, pattern]) => !except.includes(key) && pattern.test(text))

function riceTarget(text) {
  if (pot.test(text)) return 'potRice'
  if (hands.test(text)) return 'rice'
  if (grains.test(text)) return 'grains'
}

const reverse = { toast: 'soften', soften: 'toast', sesame: 'thicken', thicken: 'sesame' }
const opposite = /^(?:(?:no|لا)[،, ]+)?(?:i (?:meant|want) (?:the )?opposite|the opposite|(?:انا )?(?:قصدي |بدي |اقصد )?العكس(?: تماما)?)[.!?؟ ]*$/
const correction = /\b(?:i meant|actually|instead i want)\b|قصدي|اقصد/
const desired = {
  thicken: /\b(?:thicken|thicker|too thin|too runny|too watery)\b|[بتان]سمكها|[بتان]كثف|اكثف|اتقل|اسمك|خفيف[هة] (?:زيادة|كتير)/,
  sesame: /\b(?:loosen|thinner|too thick|thin (?:out|my|the|this|it)|more fluid)\b|[بتان]رقق|برخي|اخف|[اب]خففها|(?:^|\s)ارق(?!\p{L})|تقيل[هة]? (?:زيادة|كتير)|بدي يطلع سائل/u,
  soften: /\b(?:soften|softer|pliable|flexible|rollable|easier to fold)\b|[باتن]طر[يى]|[باتن]لين|طراو|ليون[هة]|مرون[هة]|سهل اللف/,
  toast: /\b(?:crisp up|crispier|crunchier|lost its crunch|make it crisp|make it crunchy|toast (?:my|the|this))\b|[باتني]قرمش|قرمش[هة]|بحمص|احمص|تحميص|(?:^|\s)حمص\s+(?:ال)?(?:رغيف|خبز)/,
}

// Only remove incompatible choices. The selector can still decline, especially
// when a request mentions both directions or has other dietary constraints.
function conflicts(target) {
  const blocked = new Set()
  for (const clause of target.split(/[,،.!?؟]|\s+(?=but |بس |مو |مش |not )/)) {
    const negated = /\b(?:not|(?:don't|do not)(?! know)|avoid)\b|(?:^|\s)(?:مو|مش|ما بدي|لا اريد) /.test(clause)
    // "Thinner than I need" describes the problem, not the requested change.
    const excessive = /(?:اخف|اتقل|اكثف|اسمك) (?:من اللازم|من المطلوب|زيادة)|\b(?:thinner|thicker) than (?:needed|i (?:need|want))/.test(clause)
    for (const [key, pattern] of Object.entries(desired)) {
      const excess = excessive && (key === 'thicken' || key === 'sesame')
      if (pattern.test(clause)) blocked.add(negated !== excess ? key : reverse[key])
    }
    if (/\b(?:over-?diluted|diluted (?:too|until|so much)|too much water)\b|عكس التخفيف|كترت (?:ال)?مي/.test(clause)) blocked.add('sesame')
    if (/\b(?:too stiff to pour|won't pour|won't flow)\b|عكس التكثيف|اكشطها|ما عم تنصب/.test(clause)) blocked.add('thicken')
  }
  return blocked
}

// Resolve only the immediately preceding reviewed reply. A free-form answer
// or a new food topic must not silently continue a different conversation.
function continuation(text, last, answer, blocked) {
  if (!answer) return
  const replied = key => (followUps[key] ?? advice[key].slice(1)).includes(answer)
  if (['askRice', 'rice', 'grains', 'potRice'].some(replied) && !otherFood(text, ['rice'])) {
    const target = riceTarget(text)
    if (replied('grains') && (target === 'grains' || alternate.test(text))) return 'spreadRice'
    if (target && !replied(target)) return target
  }
  if (replied('askFruit') && topics.fruit.test(last) && browning.test(text) &&
      !otherFood(text, ['fruit'])) return 'fruit'
  if (replied('fruit') && !otherFood(text, ['fruit']) &&
      (blocked('fruit') || alternate.test(text))) return 'cover'
  if (replied('toast') && !otherFood(text, ['toast']) &&
      (blocked('toast') || alternate.test(text))) return 'ovenBread'
}

function specificProblem(text) {
  if ((salty.test(text) || /(?:شورب|يخن|سلط)\S* .{0,15}مالح/.test(text)) &&
      !/not too salty|(?:مش|مو|فطور|تارت|سناك|بدي شي) مالح|avoid|اتجنب|حتى ما/.test(text)) {
    return 'dilute'
  }
  if (topics.pastry.test(text) && /soggy|wet base|بتعجن|معجن|مبلل/.test(text) &&
      /bottom|base|underneath|قاع|من تحت/.test(text)) return 'pastry'
  if (topics.rice.test(text) && (sticks.test(text) || riceIssue.test(text)) &&
      !/\b(?:spoon|recipe|mango|noodles?|paper|flour|cake|pudding)\b|ملعق|وصف[هة]|مانجو|نودلز|ورق الارز|طحين الرز/.test(text)) {
    return riceTarget(text) ?? 'askRice'
  }
  if (topics.fruit.test(text) && browning.test(text) &&
      !/oven|roast|bake|pie\b|stove|carameli|فرن|شوي|تارت|كرمل/.test(text)) return 'fruit'
  if (topics.fruit.test(text) && openFruit.test(text) && !otherFood(text, ['fruit'])) return 'askFruit'
}

export function matchAdvice(prompt, history, preferences) {
  const latest = normalize(prompt)
  const last = normalize(history.at(-2)?.text ?? '')
  const previousAnswer = history.at(-1)?.text
  const wasFollowUp = Object.values(followUps).some(pair => pair.includes(previousAnswer))
  const newTopic = Object.values(topics).some(pattern => pattern.test(latest))
  const resetTopic = newTopic && (equipmentFollowUp(prompt) || wasFollowUp || correction.test(latest))
  const context = resetTopic ? latest : latest + ' ' + last
  const restrictions = [latest, ...history.filter(m => m.role === 'user')
    .map(m => normalize(m.text))].flatMap(exclusions)
  const avoids = preferences?.match(/Avoids: (.*?)\. Max cooking time:/)?.[1]
  if (avoids && avoids !== 'nothing') restrictions.push(normalize(avoids))
  if (/^Diet: vegan\./i.test(preferences ?? '')) restrictions.push('dairy')
  const blocked = key => needs[key]?.some(rule => restrictions.some(r => rule.test(r)))
  if (opposite.test(latest.trim())) {
    const key = Object.keys(reverse).find(k => advice[k].slice(1).includes(previousAnswer))
    const topic = key === 'toast' || key === 'soften' ? topics.toast : topics.sesame
    if (!key || !topic.test(last) || blocked(reverse[key])) return { choices: [] }
    return { tip: reverse[key] }
  }
  const clauses = latest.split(correction)
  const target = clauses.at(-1).trim()
  const incompatible = conflicts(target)
  const problem = specificProblem(latest) ?? continuation(latest, last, previousAnswer, blocked)
  if (problem === 'ovenBread' && incompatible.has('toast')) return { choices: [] }
  if (problem === 'fruit' && blocked('fruit')) return { tip: 'cover' }
  if (problem) return blocked(problem) ? { choices: [] } : { tip: problem }
  const choices = Object.keys(advice).filter(key => {
    const topic = key === 'thicken' ? 'sesame' : key === 'soften' ? 'toast' : key
    if (!topics[topic].test(context)) return false
    if (blocked(key) || incompatible.has(key)) return false
    // The verb حمّص and the chickpea noun share the same unvowelled spelling.
    if (key === 'roast' && topics.toast.test(context) &&
        !/chickpeas?|garbanz|(?:^|\s)(?:ال)?حمص(?!\p{L}|\s+(?:ال)?(?:رغيف|خبز))/u.test(context)) return false
    if (key === 'fruit' && !browning.test(context)) return false
    if (key === 'pepper' && !/peel|skin|roast|charred|قشر|تقشير|شوي|شوا/.test(context)) return false
    if (key === 'onion' && /smell|odou?r|ريح[هة]|رائح/.test(context)) return false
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
  // A short correction such as "I meant thinner" can replace an explicit
  // earlier direction. Never infer a new ingredient from the old answer.
  if (clauses.length > 1 && choices.length === 1 && incompatible.size === 1) {
    const [key] = choices
    const prior = reverse[key]
    const fragment = /^(?:(?:it |a little |a bit |much )?(?:thinner|thicker|softer|crispier|crunchier)|(?:كيف (?:بخليها|اخليها) |قوام |بدي ياها )?(?:اخف|اكثف|اتقل|اسمك|اطرى|اقرمش))(?:[.!?؟ ]*| (?:so |لحتى ).+)$/
    if (prior && incompatible.has(prior) && fragment.test(target) &&
        (desired[prior].test(clauses[0]) || advice[prior].slice(1).includes(previousAnswer))) {
      return { tip: key }
    }
  }
  return { choices }
}
