import { advice, followUps } from './kitchen_advice.mjs'

const noodles = /\b(?:pasta|linguine|penne|spaghetti|noodles?|macaroni)\b|معكرون|مكرون|سباغيتي|نودلز|باستا/
const potato = /\bpotato(?:es)?\b|بطاط/
const tomato = /tomato|بندور|طماطم/
const peppers = /peppers?|فلفل|فليفل/
const soup = /\bsoups?\b|شورب|حساء/
const garlic = /\bgarlic\b|(?:ثوم|(?:^|\s)(?:ال)?توم)(?! (?:ال)?معمر)/
const vinegar = /vinegar|خل(?![\p{L}])/u

// Screen the topic separately from the model. A related ingredient alone
// is insufficient when two tips concern different uses of the same food.
const topics = {
  pasta: noodles, cling: noodles, reduce: tomato, tart: tomato, garlic,
  vinaigrette: /vinaigrette|dressing|تتبيل|فينغريت/,
  lettuce: /lettuce|salad greens|leafy salad|salad leaves|خس|سلط[هة] (?:خضر|ورق)/,
  potatoes: potato, mash: potato,
  stirfry: /stir[- ]?fr|vegetables?|veggies|تشويح|خضر[هة]|خضار/,
  breading: /bread(?:ing|ed|crumbs)|crumb coating|بقسماط|كعك مطحون/,
  pancakes: /pancakes?|بان ?كيك/,
  soup, dressing: peppers,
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
  pepper: peppers,
  onion: /onions?|بصل(?!ص)/,
  greens: /radish|فجل/,
  sieve: tomato,
  patties: /patt(y|ies)|burger|اقراص|برغر/,
  mushrooms: /mushroom|فطر|مشروم/,
  butter: /butter|زبد/,
  whisk: /yogu?rt|yoghurt|لبن(?!د)|زبادي/,
  dilute: /strong|overpower|salty|excess|too much|طاغ|مالح|ملح زايد|قوي/,
  stalks: /parsley|بقدونس/,
  oats: /\boats?\b|oatmeal|شوفان/,
  popcorn: /popcorn|فشار|بوشار/,
  beans: /beans?|dip|dressing|فاصول|غموس|تتبيل|(?<!خ)صوص/,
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
const dairy = /dairy|yogh?urt|milk|butter|البان|حليب|لبن(?!د)|زبادي|زبد[هة]/
const citrus = /lemon|citrus|ليمون|حمضيات/
const oil = /olive oil|\boil\b|زيت/
const mushroom = /mushroom|فطر|مشروم/
const needs = {
  askPasta: [noodles], askTahini: [sesame], askBread: [topics.toast],
  pasta: [noodles], cling: [noodles, pan], reduce: [tomato, pan], tart: [tomato, topics.onion],
  garlic: [garlic, pan], vinaigrette: [vinegar, oil], lettuce: [topics.lettuce],
  potatoes: [potato, oven, oil], mash: [potato], stirfry: [pan],
  breading: [pan, topics.breading], pancakes: [topics.pancakes], soup: [soup],
  dressing: [peppers, garlic, vinegar, oil],
  acid: [citrus], tang: [vinegar], herbs: [/basil|حبق|ريحان/],
  sesame: [sesame, water], thicken: [sesame], soften: [pan, topics.toast, water],
  roast: [oven, topics.roast],
  ovenBread: [oven, topics.toast], toast: [pan, topics.toast], pizza: [pan], beans: [/bean|فاصول/, citrus, oil],
  sumac: [/sumac|سماق/], depth: [mushroom], bitter: [topics.onion],
  fruit: [citrus], cucumber: [dairy, topics.mint, topics.cucumber],
  whisk: [dairy], butter: [dairy], milk: [dairy],
  mint: [topics.sieve, topics.cucumber, topics.mint, oil],
  mushrooms: [pan, mushroom], pastry: [oven],
  stalks: [topics.stalks, oil], chives: [topics.chives],
  scallions: [/\b(?:onions?|scallions?|alliums?)\b/],
  oats: [topics.oats, /pepper|فلفل/], onion: [topics.onion],
  spreadRice: [topics.rice], askRice: [topics.rice], grains: [topics.rice], potRice: [topics.rice],
  rice: [topics.rice], pepper: [peppers], greens: [topics.greens],
  sieve: [topics.sieve, /sieve|strainer|مصفا/], squash: [topics.squash, noodles, water],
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
    if (match[0] === 'out of' && /\b(?:sting|bite|heat|sharpness|bitterness|edge|burn|water|moisture|liquid|juice|seeds?|skins?|peels?|lumps?|clumps?)\s*$/
      .test(line.slice(0, match.index))) continue
    const tail = line.slice(match.index + match[0].length).trimStart()
    if (match[0] === 'out of' && /^(?:the |my )?(?:oven|pan|skillet)\b/.test(tail) &&
        /\b(?:get|take|pull|lift|straight|fresh|coming|come)\b/.test(line.slice(0, match.index))) continue
    // Avoiding a cooking problem differs from avoiding an ingredient.
    if (match[0] === 'avoid' && /^(?:an? )?(?:gluey|gummy|sticky|soggy|burning|bruising|scorching|burnt|watery|overcooking|undercooking)\b/.test(tail)) continue
    // "Without peeling tomatoes" excludes the operation, not the tomatoes.
    if (/^\s*(?:peel(?:ing)?\b|ما (?:ا|ن)?قشر|تقشير)/.test(tail)) continue
    result.push(tail.split(boundary, 1)[0].split(/[,،]\s*(?=شو|كيف|ممكن|فيك|بينفع|فيني|(?:can|could|would|will|how|what) )/i, 1)[0])
  }
  for (const clause of line.split(/[.!?؟؛;،,]|\s+(?:while|because|since|if|when|but|بس|لان|اذا|بما ان|لو)\s+|\s+(?=وعندي |ومعي |والفرن عندي|والمقلاية عندي|and my (?:oven|pan))/)) {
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
const sticks = /stick|stuck|cling|glue|لزق|لصق|التصاق|عالق|علق|ماسك ب/
const browning = /\bbrown(?:s|ing)?\b|darken|discolou?r|turn dark|اسمرار|سمر|سود|سواد|غمق|غميق|اغماق|تغير (?:ال)?لون/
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
  soften: /\b(?:soften|softer|pliable|flexible|rollable|easier to fold)\b|[باتن]طر[يى]|[باتن]لين|طراو|ليون[هة]|مرون[هة]|سهل اللف|(?:^|\s)(?:طري|لين) (?:ال)?(?:خبز|رغيف)/,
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
    if (/^(?:(?:it's |it is )?(?:watery|runny|like water)|م(?:ت|ث)ل (?:ال)?(?:مي|ماء))$/.test(clause.trim())) blocked.add('sesame')
    if (/\b(?:too stiff to pour|won't pour|won't flow)\b|عكس التكثيف|اكشطها|ما عم تنصب/.test(clause)) blocked.add('thicken')
    if (/بخفف|كيف (?:ارقق|اخفف)|سميك[ةه] (?:كتير|زيادة)/.test(clause)) blocked.add('thicken')
    if (/(?:خفف|تخفيف|قلل|تقليل) (?:ال)?سماك|(?:reduce|decrease) (?:the )?thickness/.test(clause)) blocked.add('thicken')
  }
  return blocked
}

// Shared ingredients can lead to unrelated advice. Require evidence of the
// problem as well as the food before offering a technique to the selector.
const burn = /burn|scorch|char|blacken|smok|حرق|احتر|يحتر|حترق|شياط|شيط|يسود|مسود|يلسع/
const thin = /\bthin\b|thicken|thicker|watery|runny|soupy|too loose|more body|كثف|اتقل|تقل|سميك|اسمك|سمكها|سايل|سائل|خفيف|ما[ئي]ي|مثل المي|متل المي/
const crispy = /crisp|crunch|قرمش/
const sauces = /sauce|(?<!خ)صوص|صلص/
const action = {
  pasta: /stick|stuck|clump|glue|لزق|لصق|معجن|ببعض|تكتل/,
  cling: /coat|cling|pool|slide|slip|sauce.*stick|يمسك|تمسك|يلزق|تلزق|ينزلق|تزحلق|بقاع/,
  reduce: thin, tart: /too (?:sour|acidic|sharp|tart)|acidit|acidity|sourness|حامض|حموض/,
  garlic: burn,
  vinaigrette: /separat|split|emulsif|broken|blend back|فصل|يفرط|فرط|تمتزج|يتجانس/,
  lettuce: /wilt|soggy|limp|crisp|wet|dressing|تدبل|تذبل|يدبل|يذبل|تطرى|يطرى|قرمش|تتبيل/,
  potatoes: crispy,
  mash: /glue|gummy|sticky|pasty|rubbery|لزج|مطاط|معجن|لاصق/,
  stirfry: /steam|brown|soggy|watery|mushy|بخار|تسلق|بتنزل مي|تحمير|تحمر/,
  breading: /fall|stick|adhere|slip|توقع|يوقع|تلزق|يلزق|تفصل|يفصل|تثبت|يثبت/,
  pancakes: /fluff|dense|flat|airy|heavy|light|هش|منفوش|ينفش|تقيل|ثقيل|مسطح/,
  soup: thin,
  dressing: /marinad|marinat|\bdress(?:ing)?\b|seasoning|تتبيل|بتبل|اتبل/,
  popcorn: burn,
  whisk: /lump|clump|smooth|whisk|تكتل|كتل|ناعم|نعمها|خفق/,
}

function matchesAction(key, text) {
  if (action[key] && !action[key].test(text)) return false
  switch (key) {
    case 'pasta': return !sauces.test(text) || /together|each other|ببعض/.test(text)
    case 'cling': return sauces.test(text)
    case 'tart': case 'reduce': return sauces.test(text)
    case 'stirfry': return /pan\b|wok|skillet|stir[- ]?fr|مقلا|طاس[هة]|تشويح|بشوح/.test(text)
    case 'breading': return /veg|zucchini|eggplant|cauliflower|خض|كوسا|باذنجان|زهر[هة]/.test(text)
    case 'potatoes': return /roast|oven|bak[ei]|فرن|مشوي/.test(text)
    case 'mash': return /mash|puree|مهروس|هرس|هريس/.test(text)
    case 'milk': return burn.test(text) || sticks.test(text) || /catch|residue|coat|قاع|قعر|يشيط/.test(text)
    case 'oats': return /savo[u]?ry|greens|chard|spinach|kale|not sweet|مالح|خضرة|خضار|ورق|سلق|سبانخ/.test(text)
    case 'dressing': return /roast|charred|grilled|مشوي|شوي|بالفرن/.test(text)
    case 'beans': return /beans?|creamy|dairy[- ]free|فاصول|كريمي|بلا البان/.test(text)
    case 'sieve': return /strain|smooth|peel|skin|seed|sieve|قشر|بذر|بذور|بزر|صفي|ناعم/.test(text)
    case 'pepper': return /peel|skin|papery|قشر|تقشير/.test(text)
    case 'onion': return !/smell|odou?r|tear|cry|eyes?|ريح[هة]|رائح|ابكي|دمع/.test(text)
    case 'sesame': case 'thicken':
      return !/sesame seeds?|from scratch|grind|بذور السمسم|طحن السمسم|سمسم خام/.test(text)
    case 'store': return !/marinad|pair|flavo[u]?r|planting|grow|تتبيل|زراع/.test(text)
    default: return true
  }
}

// Resolve only the immediately preceding reviewed reply. A free-form answer
// or a new food topic must not silently continue a different conversation.
function continuation(text, last, answer, blocked) {
  if (!answer) return
  const replied = key => (followUps[key] ?? advice[key].slice(1)).includes(answer)
  const short = text.replace(/[؟?!.]+$/, '').trim()
  if (replied('askPasta') && noodles.test(last)) {
    if (/^(?:the )?(?:noodles|pasta|sticking together|they stick together|عم تلزق ببعضها|ببعض|المعكرونة)$/.test(short)) return 'pasta'
    if (/^(?:(?:the |my )?sauce(?: slides off| won't stick)?|sliding off|الصوص|الصلصة|ما عم يمسك)$/.test(short)) return 'cling'
  }
  if (replied('askTahini') && topics.sesame.test(last)) {
    if (/^(?:(?:it's |it is )?(?:too |very )?(?:thick|stiff)|(?:سميك|تقيل)[هة]?(?: كتير)?|ما عم تنصب)$/.test(short)) return 'sesame'
    if (/^(?:(?:it's |it is )?(?:too |very )?(?:runny|thin|watery|like water)|(?:خفيف|سايل)[هة]?(?: كتير)?|م(?:ت|ث)ل (?:ال)?(?:مي|ماء))$/.test(short)) return 'thicken'
  }
  if (replied('askBread') && topics.toast.test(last)) {
    if (/^(?:crispy?|crunchy|for topping|مقرمش|يقرمش|للفتوش)$/.test(short)) return 'toast'
    if (/^(?:soft|softer|for wrap(?:s|ping)?|to wrap|طري|يلين|للف|للسندويش)$/.test(short)) return 'soften'
  }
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
  const help = /(?:need help with|help me (?:with|fix)|trouble with|texture is (?:off|wrong)|fix my|(?:ساعدني|مساعدة) (?:مع|ب)|مشكلة (?:مع|ب)|قوام.{0,20}(?:غلط|مو زابط))/.test(text)
  if (help && noodles.test(text) && !action.pasta.test(text) && !action.cling.test(text) &&
      !otherFood(text, ['pasta', 'cling'])) return 'askPasta'
  if (help && topics.sesame.test(text) && !/thick|runny|thin|watery|stiff|سميك|خفيف|تقيل|مائي|سايل/.test(text) &&
      !conflicts(text).size &&
      !otherFood(text, ['sesame', 'beans', 'vinaigrette', 'tang', 'sumac'])) return 'askTahini'
  if (help && topics.toast.test(text) && !/dough|baking|عجين|تخمير/.test(text) &&
      !otherFood(text, ['toast']) && !conflicts(text).size) return 'askBread'
  if (topics.lettuce.test(text) && /limp|wilt|soggy|تذبل|يذبل|يدبل|تدبل/.test(text) &&
      /lunch|pack|salad|دوام|مدرس|سلط/.test(text) &&
      !/already|revive|restore|صار|دبلان|ذابل/.test(text)) return 'lettuce'
  if (topics.squash.test(text) && noodles.test(text) && sauces.test(text) &&
      /creamy|puree|mashed|مهروس|كريمي|ناعمة/.test(text) &&
      !/too thick|too thin|watery|split|انفصل|مائي/.test(text)) return 'squash'
  if (topics.chives.test(text) && /dip|غموس/.test(text) &&
      /out of (?:green onions?|scallions?)|chives (?:instead of|in place of) (?:green onions?|scallions?)|معمر بدل (?:ال)?بصل (?:ال)?اخضر/.test(text)) return 'chives'
  if (/basil|حبق|ريحان/.test(text) && /chop|cut|slice|قطي?ع|فرم/.test(text) &&
      /bruis|crush|رض|هرس|سود/.test(text)) return 'herbs'
  if (topics.stirfry.test(text) && /stir[- ]?fr|wok|بشوح|تشويح/.test(text) &&
      /steam|بخار/.test(text) && /instead of brown|rather than brown|بدل ما تتحمر/.test(text)) return 'stirfry'
  if (topics.dressing.test(text) && action.dressing.test(text) && /roast|مشوي|بالفرن/.test(text) &&
      garlic.test(text) && vinegar.test(text)) return 'dressing'
  if (topics.acid.test(text) && /bright|bland|flat|more flavo[u]?r|انتعاش|منعش|باهت|نكهة|ناقص.{0,8}طعم/.test(text) &&
      /(?:without|no) (?:any )?(?:adding )?(?:extra |more )?salt|(?:بلا|بدون|من دون|من غير) (?:اضافة )?ملح/.test(text)) return 'acid'
  if ((salty.test(text) || /(?:شورب|يخن|سلط)\S* .{0,15}مالح/.test(text)) &&
      !/not too salty|(?:مش|مو|فطور|تارت|سناك|بدي شي) مالح|avoid|اتجنب|حتى ما|(?:بلا|بدون|من دون|من غير) (?:اضافة )?ملح/.test(text)) {
    return 'dilute'
  }
  if (topics.pastry.test(text) && /soggy|wet base|بتعجن|معجن|مبلل/.test(text) &&
      /bottom|base|underneath|قاع|من تحت/.test(text)) return 'pastry'
  if (tomato.test(text) && sauces.test(text) && /remove|strain|filter|صفي|شيل|طلع/.test(text) &&
      /skins?|seeds?|قشر|بذر|بذور|بزر/.test(text) &&
      !/\b(?:before|keep|leave|don't|not|without)\b|قبل|بلا|بدون|ما بدي/.test(text)) return 'sieve'
  if (topics.sesame.test(text) && /(?:تقيل|سميك)[هة]? (?:زيادة|كتير)|too thick/.test(text) &&
      /(?:كيف|بدي).{0,18}اخف|\b(?:loosen|make it thinner)\b/.test(text) &&
      !conflicts(text).has('sesame')) return 'sesame'
  if (topics.drain.test(text) && /tomato|lettuce|cucumber|vegetable|بندور|طماطم|خس|خيار|خضار/.test(text) &&
      /soak|soggy|damp|wet|تبلل|بتبل|بتعجن|مبلل/.test(text)) return 'drain'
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
  const resetTopic = newTopic && (equipmentFollowUp(prompt) || wasFollowUp || correction.test(latest) ||
    Object.values(topics).some(rule => rule.test(latest) && !rule.test(last)))
  const context = resetTopic ? latest : latest + ' ' + last
  const restrictions = [latest, ...history.filter(m => m.role === 'user')
    .map(m => normalize(m.text))].flatMap(exclusions)
  const avoids = preferences?.match(/Avoids: (.*?)\. Max cooking time:/)?.[1]
  if (avoids && avoids !== 'nothing') restrictions.push(normalize(avoids))
  if (/^Diet: vegan\./i.test(preferences ?? '')) restrictions.push('dairy')
  const blocked = key => needs[key]?.some(rule => restrictions.some(r => rule.test(r)))
  if (/\bchives?\b/.test(latest) && /\bdips?\b/.test(latest) &&
      /\b(?:short (?:on|of)|instead of|in place of|out of|replace|swap out) (?:fresh )?chives?\b/.test(latest)) {
    // A named substitute requires its own evidence. Do not change a question
    // about parsley into advice about scallions, or reverse the substitution.
    const generic = /\bwhat (?:can|could|would) (?:i use to )?replace (?:fresh )?chives?\b/.test(latest)
    const named = /\b(?:scallions?|green onions?)\b/.test(latest)
    if ((!generic && !named) || blocked('scallions') ||
        /\b(?:instead of|out of|short (?:on|of)|in place of|no|without) (?:green onions?|scallions?)\b/.test(latest)) {
      return { choices: [] }
    }
    return { tip: 'scallions' }
  }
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
    if (key === 'chives' && /(?:instead of|in place of|short on|short of|ran out of|replace|swap out) (?:fresh )?chives|بدل (?:ال)?ثوم (?:ال)?معمر/.test(context)) return false
    // The verb حمّص and the chickpea noun share the same unvowelled spelling.
    if (key === 'roast' && topics.toast.test(context) &&
        !/chickpeas?|garbanz|(?:^|\s)(?:ال)?حمص(?!\p{L}|\s+(?:ال)?(?:رغيف|خبز))/u.test(context)) return false
    if (key === 'fruit' && !browning.test(context)) return false
    if (!matchesAction(key, context)) return false
    if (key === 'cucumber' && !topics.whisk.test(context)) return false
    if ((key === 'tang' || key === 'sumac') &&
        !/tang|bright|acid|lemon|citrus|vinegar|حموض|حمض|ليمون|حامض|خل /.test(context)) return false
    if (key === 'crunch' &&
        !/topping|garnish|nut|soup|porridge|oat|crouton|وجه|اضاف|مكسرات|شورب|حساء|شوفان/.test(context)) return false
    if (key === 'pizza' && !/warm|reheat|\bheat\b|سخن|تسخين|حمي/.test(context)) return false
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
