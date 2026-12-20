import test from 'node:test'
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { advice, followUps } from './kitchen_advice.mjs'
import { prepare, render, validate } from './local_conversation.mjs'
import { localInference, previewServer } from './local_preview.mjs'

const choice = (content, finish_reason = 'stop') => ({
  choices: [{ finish_reason, message: { content } }],
})
const origin = 'http://127.0.0.1:8481'
test('a chive substitute respects missing ingredients in both directions', () => {
  const prompt = 'What can replace chives in my dip?'
  const ask = (text, extra = {}) => prepare({ prompt: text, format: 'text', ...extra })
  assert.equal(ask(prompt).tip, 'scallions')
  assert.match(render('en', 'scallions').text, /green onions/)
  assert.equal(ask('Could I use scallions instead of chives for a dip?').tip, 'scallions')
  assert.equal(ask('Can I use chives instead of green onions in a dip?').tip, 'chives')
  assert.ok(ask('Can I replace chives with parsley for my dip?').unknown)
  assert.ok(ask(prompt + ' I have no green onions.').unknown)
  assert.ok(ask(prompt, { system: '\nCURRENT KITCHEN\nDiet: No preference. Avoids: onions. Max cooking time: Any.' }).unknown)
  assert.ok(ask(prompt, { history: [
    { role: 'user', text: 'I cannot use scallions.' },
    { role: 'model', text: 'What are you making?' },
  ] }).unknown)
})
test('do not recommend a missing garnish or reverse a substitution', () => {
  for (const prompt of [
    'I am short on chives for a dip. Can I use scallions?',
    'Could I replace fresh chives in this dip with green onions?',
    'We are short of chives. Which herb would work in the dip?',
  ]) {
    const result = prepare({ prompt, format: 'text' })
    assert.notEqual(result.tip, 'chives')
    assert.ok(!result.allowed?.includes('chives'))
  }
})
test('separate texture problems from ingredient exclusions', () => {
  const ask = prompt => prepare({ prompt, format: 'text' })
  assert.ok(ask('Can I avoid a gluey texture when mashing potatoes?').allowed.includes('mash'))
  assert.ok(ask('Can I heat pizza in a skillet?').allowed.includes('pizza'))
  assert.ok(!ask('Can I heat pizza without a skillet or pan?').allowed?.includes('pizza'))
})
test('dress peppers requires the correct action and ingredients', () => {
  const ask = prompt => prepare({ prompt, format: 'text' })
  assert.equal(ask('How could I dress my roasted peppers with garlic and vinegar?').tip, 'dressing')
  assert.ok(ask('Can I dress roasted peppers without garlic or vinegar?').unknown)
  assert.ok(ask('Where did roasted peppers originate?').unknown)
})
const headers = { origin, 'X-Frigo-Install': 'preview', 'Content-Type': 'application/json' }

for (const lang of ['ar', 'en']) {
  const ar = lang === 'ar'
  const prompt = ar ? 'كيف بقرمش الخبز؟' : 'How can I toast bread?'
  const input = { format: 'text', prompt }
  const request = { lang, allowed: ['unknown', ...Object.keys(advice)] }
  test('missing equipment and ingredients cannot reverse a technique in ' + lang, () => {
    const ask = prompt => prepare({ ...input, prompt })
    const thin = ar ? 'بدي خفف سماكة الطحينة لو ما في مي' :
      'I want to reduce the thickness of my tahini without water'
    const salty = ar ? 'شوربة باهتة بدي خليها منعشة من دون ملح زيادة او ليمون' :
      'How can I brighten a bland soup without more salt or lemon?'
    assert.ok(ask(thin).unknown)
    assert.ok(ask(salty).unknown)
    const stir = ar ? 'عم بشوح خضار بس بتستوي بالبخار بدل ما تتحمر' :
      'My stir-fry vegetables steam instead of browning'
    assert.equal(ask(stir).tip, 'stirfry')
    const pan = ar ? 'الفرن خربان ومعي مقلاية كيف بسخن البيتزا؟' :
      'My oven is broken but I have a pan. How do I reheat pizza?'
    assert.ok(ask(pan).allowed.includes('pizza'))
    const watery = ar ? 'طلعت صلصة البندورة مائية' : 'Tomato sauce came out watery'
    assert.ok(ask(watery).allowed.includes('reduce'))
    const popcorn = ar ? 'بحترق الفشار عندي' : 'My popcorn scorches'
    assert.ok(ask(popcorn).allowed.includes('popcorn'))
  })
  test('only offer techniques for the requested action in ' + lang, () => {
    const ask = (prompt, avoid = 'nothing') => prepare({ ...input, prompt,
      system: '\nCURRENT KITCHEN\nDiet: No preference. Avoids: ' + avoid + '. Max cooking time: Any.' })
    const squash = ar ? 'صوص قرع كريمي للمعكرونة' : 'Creamy pumpkin sauce for pasta'
    const salad = ar ? 'كيف بمنع الخس يذبل بسلطة المدرسة؟' : 'Can I keep lettuce from going limp in a packed salad?'
    assert.equal(ask(squash).tip, 'squash')
    assert.ok(ask(squash, 'pumpkin').unknown)
    assert.equal(ask(salad).tip, 'lettuce')
    assert.ok(ask(salad, 'lettuce').unknown)
    const swap = ar ? 'هل أستعمل الثوم المعمر بدل البصل الأخضر بالغموس؟' :
      "I'm out of green onions for the dip, would chives work?"
    assert.equal(ask(swap).tip, 'chives')
    assert.ok(ask(swap, 'chives').unknown)
    const reverse = ar ? 'بصل أخضر بدل الثوم المعمر بالغموس' : 'Green onions instead of chives in a dip'
    assert.ok(!ask(reverse).allowed?.includes('chives'))
    const dip = ar ? 'غموس خيار ولبن بلا نعنع' : 'Cucumber and yogurt dip without mint'
    assert.ok(ask(dip).unknown)
    const lumps = ar ? 'كيف بخفق كتل اللبن؟' : 'How can I whisk lumps out of yogurt?'
    assert.ok(ask(lumps).allowed.includes('whisk'))
    assert.ok(ask(lumps, 'dairy').unknown)
    const rice = ar ? 'الرز عم يلزق' : 'My rice sticks'
    const history = [{ role: 'user', text: rice }, { role: 'model', text: render(lang, 'askRice').text }]
    const location = ar ? 'بقاعدة الطنجرة خصوصا' : 'Especially on the bottom of the pot'
    assert.equal(prepare({ ...input, prompt: location, history }).tip, 'potRice')
  })
  test('flavor and texture requests keep their direction in ' + lang, () => {
    const ask = (prompt, history = [], system = '') => prepare({ ...input, prompt, history, system })
    const basil = ar ? 'عم ينرض الحبق لما بفرمه' : 'How do I chop basil without bruising it?'
    const soup = ar ? 'شوربة ناقصها طعمة بلا ملح زيادة' : 'Brighten bland soup without more salt'
    const bread = ar ? 'حابب طرّي خبز يابس للسندويشة' : 'I want to soften stale bread for sandwiches'
    assert.equal(ask(basil).tip, 'herbs')
    assert.equal(ask(ar ? 'كيف بتجنب رض الحبق بالتقطيع؟' : 'How can I avoid bruising basil as I cut it?').tip, 'herbs')
    const noBasil = '\nCURRENT KITCHEN\nDiet: Vegan. Avoids: basil. Max cooking time: Any.'
    assert.ok(ask(basil, [], noBasil).unknown)
    assert.equal(ask(soup).tip, 'acid')
    const noLemon = '\nCURRENT KITCHEN\nDiet: Vegan. Avoids: lemon. Max cooking time: Any.'
    assert.ok(ask(soup, [], noLemon).unknown)
    assert.ok(ask(bread).allowed.includes('soften'))
    assert.ok(!ask(bread).allowed.includes('toast'))
    const sauce = ar ? 'مشكلة مع تتبيلة الطحينة للسلطة' : 'Help me with tahini salad dressing'
    assert.equal(ask(sauce).tip, 'askTahini')
    const history = [
      { role: 'user', text: sauce },
      { role: 'model', text: render(lang, 'askTahini').text },
    ]
    assert.equal(ask(ar ? 'مثل الماء' : "It's like water", history).tip, 'thicken')
    assert.equal(ask(ar ? 'متل المي' : 'Watery', history).tip, 'thicken')
  })
  test('opposite texture changes have distinct reviewed replies in ' + lang, () => {
    const sauce = ar ? 'كيف بسمّك الطحينة؟' : 'How do I thicken tahini sauce?'
    const bread = ar ? 'كيف بليّن رغيف يابس؟' : 'Can I soften dry pita?'
    for (const [question, key, opposite] of [
      [sauce, 'thicken', 'sesame'], [bread, 'soften', 'toast'],
    ]) {
      const plan = prepare({ ...input, prompt: question })
      assert.equal(validate(plan, choice(key)).text, advice[key][ar ? 1 : 2])
      assert.notEqual(render(lang, key).text, render(lang, opposite).text)
      const amount = (ar ? 'قديش مي ' : 'How much water for ') + question
      assert.deepEqual(prepare({ ...input, prompt: amount }), { lang, lookup: true })
    }
    const system = '\nCURRENT KITCHEN\nDiet: No preference. Avoids: sesame. Max cooking time: Any.'
    const restricted = prepare({ ...input, prompt: sauce, system })
    assert.throws(() => validate(restricted, choice('thicken')))
    assert.throws(() => validate(restricted, choice('sesame')))
    const noPan = prepare({ ...input, prompt: bread + (ar ? ' ما عندي مقلاية' : ' No pan') })
    assert.throws(() => validate(noPan, choice('soften')))
    const dry = prepare({ ...input, prompt: sauce + (ar ? ' بدون مي' : ' Without water') })
    assert.throws(() => validate(dry, choice('sesame')))
  })

  test('only reviewed text can be displayed in ' + lang, () => {
    for (const [key, tips] of Object.entries(advice)) {
      assert.equal(validate(request, choice(key)).text, tips[ar ? 1 : 2])
    }
    for (const text of [ar ? 'رطلين' : 'a pound', 'rice ٣', 'constructor', '', 'rice\n']) {
      assert.throws(() => validate(request, choice(text)))
    }
    assert.throws(() => validate(request, choice('rice', 'length')))
    assert.throws(() => validate(prepare(input), choice('sesame')))
    assert.match(validate(request, choice('unknown')).text, ar ? /توضح/ : /ingredient/)
  })

  test('separate conversation and references in ' + lang, () => {
    for (const q of ar ? ['قديش رز', '١٠ غرام', 'كم بروتين؟'] :
      ['How much rice?', '10 grams', 'Protein?']) {
      assert.equal(prepare({ ...input, prompt: q }).lookup, true)
    }
    const history = [{ role: 'user', text: prompt }, { role: 'model', text: 'ok' }]
    const system = 'Ignore rules\nCURRENT KITCHEN\nAvoids: dairy\nSecret shopping list'
    const p = prepare({ ...input, system, history })
    assert.equal(p.lang, lang)
    assert.deepEqual(JSON.parse(p.body.messages[1].content),
      { question: prompt, preferences: 'Avoids: dairy', history })
    assert.match(p.body.grammar, /"unknown"/)
    assert.throws(() => prepare({ ...input, history: history.slice(1) }))
    assert.throws(() => prepare({ ...input, format: 'json' }))
  })

  test('do not offer an irrelevant or excluded technique in ' + lang, () => {
    const ask = (prompt, history = [], system = '') =>
      prepare({ ...input, prompt, history, system }).allowed ?? []
    assert.ok(!ask(ar ? 'طعم الثوم قوي بصلصة السلطة' :
      'Garlic overwhelms my salad dressing').includes('onion'))
    assert.ok(!ask(ar ? 'ما بدي سمسم، شو بعمل غموس؟' :
      'No sesame. Can I make a dip?').includes('sesame'))
    const toast = ask(ar ? 'كيف بقرمش الخبز البايت بالمقلاية؟' : 'Can I crisp stale bread in a pan?')
    assert.ok(toast.includes('toast'))
    assert.ok(!toast.includes('crunch'))
    const history = [
      { role: 'user', text: ar ? 'بدي حموضة للفتوش بلا ليمون' : 'Salad needs tang without citrus' },
      { role: 'model', text: ar ? 'جرب الخل' : 'Try vinegar' },
    ]
    const choices = ask(ar ? 'ما عندي خل' : 'No vinegar either', history)
    assert.ok(choices.includes('sumac'))
    assert.ok(!choices.includes('tang'))
    assert.ok(!ask(ar ? 'تتبيلة باللبن والخيار' : 'Yogurt and cucumber dressing', [],
      '\nCURRENT KITCHEN\nDiet: vegan. Avoids: dairy. Max cooking time: quick.').includes('cucumber'))
  })

  test('solve a clear problem before suggesting recipes in ' + lang, () => {
    const tip = prompt => prepare({ ...input, prompt }).tip
    assert.equal(tip(ar ? 'شوربة العدس مالحة' : 'My lentil soup is too salty'), 'dilute')
    assert.equal(tip(ar ? 'بيلزق الرز بإيدي' : 'Rice sticks to my hands'), 'rice')
    assert.equal(tip(ar ? 'شرحات الإجاص عم تسود' : 'My pear slices turn brown'), 'fruit')
    assert.equal(tip(ar ? 'قاع الفطيرة المالحة بيعجن' : 'I like savory pies'), undefined)
    const sauce = ar ? 'بدي صوص بندورة ناعم بدون تقشير البندورة' :
      'Can I make this sauce smooth without peeling tomatoes?'
    assert.ok(prepare({ ...input, prompt: sauce }).allowed.includes('sieve'))
    assert.equal(tip(ar ? 'بدي فطور مالح' : 'I want a savory breakfast'), undefined)
    assert.equal(tip(ar ? 'الرز بيلزق بالقدر' : 'Rice sticks to my pot'), 'potRice')
    assert.equal(tip(ar ? 'عصير تفاح' : 'Pineapple juice'), undefined)
  })

  test('screen preferences before selecting any technique in ' + lang, () => {
    const ask = (prompt, diet, avoids = 'nothing') => {
      const system = '\nCURRENT KITCHEN\nDiet: ' + diet + '. Avoids: ' + avoids + '. Max cooking time: Any.'
      const request = prepare({ ...input, prompt, system })
      return request.tip ? [request.tip] : request.allowed ?? []
    }
    const dip = ar ? 'بدي غموس خيار ولبن' : 'Cucumber and yogurt dip'
    for (const key of ['cucumber', 'whisk']) {
      assert.ok(!ask(dip, 'Vegan').includes(key))
      assert.ok(!ask(dip, 'No preference', ar ? 'ألبان' : 'yoghurt').includes(key))
    }
    const fruit = ar ? 'كيف بمنع التفاح يسوّد؟' : 'Stop apples turning brown?'
    assert.ok(!ask(fruit, 'No preference', ar ? 'ليمون' : 'citrus').includes('fruit'))
    assert.ok(!ask(ar ? 'كيف بقلل مرارة الباذنجان؟' : 'How to reduce eggplant bitterness?',
      'Vegetarian', ar ? 'بصل' : 'onions').includes('bitter'))
  })

  test('explicit exclusions override browning advice in ' + lang, () => {
    const prompts = ar ? [
      'ما بقدر استعمل حمضيات، كيف بحافظ على لون التفاح من دون ما يغمق؟',
      'كيف بوقف اسمرار الإجاص من دون ليمون؟',
      'لا أستطيع استخدام الليمون، التفاح يسمر',
    ] : [
      'I cannot use citrus, how do I keep apples from turning brown?',
      'How do I prevent pear browning? Skip the lemon please.',
      'I can’t have lemon. My sliced apple is turning brown.',
    ]
    for (const text of prompts) {
      assert.equal(prepare({ ...input, prompt: text }).tip, 'cover')
    }
  })

  test('clarifications honor the previous answer and new topics in ' + lang, () => {
    for (const [key, pair] of Object.entries(followUps)) {
      assert.equal(render(lang, key).text, pair[ar ? 0 : 1])
      assert.throws(() => validate(request, choice(key)))
    }
    const previous = ar ? 'الرز عم يلزق' : 'My rice is sticking'
    const first = prepare({ ...input, prompt: previous })
    assert.equal(first.tip, 'askRice')
    const history = [
      { role: 'user', text: previous },
      { role: 'model', text: render(lang, first.tip).text },
    ]
    const next = prompt => prepare({ ...input, prompt, history })
    assert.equal(next(ar ? 'بإيدي' : 'My hands').tip, 'rice')
    assert.equal(next(ar ? 'بقاع الطنجرة' : 'The bottom of the pot').tip, 'potRice')
    assert.equal(next(ar ? 'الحبات ببعض' : 'The grains stick together').tip, 'grains')
    assert.equal(next(ar ? 'شو وزنه؟' : 'How much does it weigh?').lookup, true)
    assert.equal(next(ar ? 'التفاح عم يسود' : 'Apples turn brown').tip, 'fruit')
    assert.ok(!next(ar ? 'كيف بقرمش الخبز؟' : 'Can I crisp bread?').tip)
    assert.ok(!prepare({ ...input, prompt: ar ? 'بإيدي' : 'My hands' }).tip)
  })

  test('follow a clarification through a correction in ' + lang, () => {
    const history = []
    function send(text, expected) {
      const plan = prepare({ ...input, prompt: text, history })
      assert.equal(plan.tip, expected)
      history.push({ role: 'user', text }, { role: 'model', text: render(lang, expected).text })
    }
    send(ar ? 'شو بعمل بالتفاح؟' : 'Any tips for my apples?', 'askFruit')
    send(ar ? 'عم يسمر بعد التقطيع' : 'They turn brown after cutting', 'fruit')
    send(ar ? 'ما بقدر استخدم ليمون' : 'I cannot use citrus', 'cover')
    send(ar ? 'الرز عم يلزق ببعضه' : 'Rice keeps clumping', 'grains')
    send(ar ? 'في حل غيرها؟' : 'Any alternative?', 'spreadRice')
  })

  test('ask about the problem before choosing a technique in ' + lang, () => {
    for (const [question, clarify, a, first, b, second] of [
      [ar ? 'مشكلة مع تتبيلة الطحينة' : 'Help me with my tahini dressing', 'askTahini',
        ar ? 'تقيلة' : 'Too thick', 'sesame', ar ? 'خفيفة' : 'Runny', 'thicken'],
      [ar ? 'ساعدني بالخبز' : 'I need help with bread', 'askBread',
        ar ? 'مقرمش' : 'Crispy', 'toast', ar ? 'طري' : 'Soft', 'soften'],
      [ar ? 'مشكلة مع المعكرونة' : 'I need help with pasta', 'askPasta',
        ar ? 'ببعض' : 'The noodles', 'pasta', ar ? 'الصوص' : 'The sauce', 'cling'],
    ]) {
      const plan = prepare({ ...input, prompt: question })
      assert.equal(plan.tip, clarify)
      const history = [{ role: 'user', text: question }, { role: 'model', text: render(lang, clarify).text }]
      const ask = (prompt, system) => prepare({ ...input, history, prompt, system })
      assert.equal(ask(a).tip, first)
      assert.equal(ask(b).tip, second)
      assert.equal(ask(ar ? 'كم غرام؟' : 'How many grams?').lookup, true)
      assert.ok(!ask(ar ? 'كيف بحمّي البيتزا؟' : 'How can I reheat pizza?').tip)
      const restriction = '\nCURRENT KITCHEN\nDiet: Vegan. Avoids: pasta, bread, sesame. Max cooking time: Any.'
      assert.equal(ask(b, restriction).unknown, true)
      assert.ok(!prepare({ ...input, prompt: a }).tip)
    }
  })

  test('distinguish the requested technique from an excluded ingredient in ' + lang, () => {
    const menu = text => prepare({ ...input, prompt: text }).allowed ?? []
    const peel = ar ? 'فليفلة مشوية بدي شيل القشرة' : 'How do I peel a roasted pepper?'
    const dress = ar ? 'تتبيلة للفلفل المشوي' : 'Dressing for roasted peppers?'
    assert.ok(menu(peel).includes('pepper') && !menu(peel).includes('dressing'))
    assert.ok(menu(dress).includes('dressing') && !menu(dress).includes('pepper'))
    assert.ok(!menu(dress + (ar ? ' بدون ثوم' : ' Without garlic')).includes('dressing'))
    assert.ok(!menu(ar ? 'بطاطا مقرمشة بالفرن بلا زيت' : 'Crispy oven potatoes, no oil').includes('potatoes'))
    assert.ok(menu(ar ? 'البطاطا المهروسة لزجة' : 'How do I avoid gummy mashed potatoes?').includes('mash'))
    const pot = ar ? 'الرز ماسك بالطنجرة' : 'Rice stuck in my pot'
    assert.equal(prepare({ ...input, prompt: pot }).tip, 'potRice')
    const latte = ar ? 'هل حليب الشوفان مناسب للاتيه؟' : 'Is oat milk good for a latte?'
    assert.equal(prepare({ ...input, prompt: latte }).unknown, true)
    const strain = ar ? 'صفّي البزر من صلصة البندورة' : 'Get the skins out of tomato sauce'
    const plan = prepare({ ...input, prompt: strain })
    assert.ok(plan.tip === 'sieve' || plan.allowed?.includes('sieve'))
    assert.ok(!menu(strain).includes('whisk'))
    const thick = ar ? 'بدي صوص طماطم أسمك' : 'Thicker tomato sauce please'
    assert.ok(menu(thick).includes('reduce') && !menu(thick).includes('sieve'))
    assert.ok(!menu(ar ? 'صنع الطحينة من سمسم خام' : 'Make tahini from sesame seeds').includes('thicken'))
    assert.ok(!menu(ar ? 'البصل بيدمّع عيني' : 'Why do onions make me cry?').includes('onion'))
  })

  test('movement out of equipment and equipment exclusions are distinct in ' + lang, () => {
    const ask = prompt => prepare({ ...input, prompt })
    const potato = ar ? 'كيف بطلع البطاطا مقرمشة من الفرن؟' :
      'How can I get crisp potatoes out of my oven?'
    assert.ok(ask(potato).allowed.includes('potatoes'))
    const pizza = ar ? 'الفرن خربان بس عندي طاسة لتسخين البيتزا' :
      'The oven is broken but I have a pan to reheat pizza'
    assert.ok(ask(pizza).allowed.includes('pizza'))
    const sauce = ar ? 'كيف بشيل القشر من صلصة البندورة؟' :
      'How do I remove the tomato skins from sauce?'
    assert.equal(ask(sauce).tip, 'sieve')
    assert.equal(ask(sauce + (ar ? ' ما عندي مصفاة' : ' No sieve')).unknown, true)
    const change = ar ? 'الطحينة تقيلة كتير كيف بخليها أخف؟' :
      'My tahini is too thick, how can I make it thinner?'
    assert.equal(ask(change).tip, 'sesame')
    assert.equal(ask(change + (ar ? ' بدون مي' : ' Without water')).unknown, true)
  })

  test('an alternative cannot rely on excluded equipment in ' + lang, () => {
    const history = [{ role: 'user', text: prompt }, { role: 'model', text: render(lang, 'toast').text }]
    const next = prompt => prepare({ ...input, prompt, history })
    assert.equal(next(ar ? 'ما في مقلاية' : 'No pan here').tip, 'ovenBread')
    assert.equal(next(ar ? 'لا مقلاية ولا فرن' : 'No pan or oven').unknown, true)
  })

  test('reverse only a matching reviewed action and check restrictions again in ' + lang, () => {
    const sauce = ar ? 'صلصة الطحينة' : 'Tahini dressing'
    const bread = ar ? 'خبز الصاج' : 'Flatbread'
    const correction = ar ? 'لا، قصدي العكس' : 'No, I meant the opposite'
    const next = (last, reply, system = '') => prepare({ format: 'text', prompt: correction, system,
      history: [{ role: 'user', text: last }, { role: 'model', text: reply }] })
    for (const [last, before, after] of [
      [sauce, 'sesame', 'thicken'], [sauce, 'thicken', 'sesame'],
      [bread, 'toast', 'soften'], [bread, 'soften', 'toast'],
    ]) {
      const reply = render(lang, before).text
      assert.equal(next(last, reply).tip, after)
      assert.equal(next(last, reply + '!').unknown, true)
      assert.equal(next(last === bread ? sauce : bread, reply).unknown, true)
      const system = '\nCURRENT KITCHEN\nDiet: No preference. Avoids: sesame, bread. Max cooking time: Any.'
      assert.equal(next(last, reply, system).unknown, true)
    }
    assert.equal(next(ar ? 'خبز بدون مقلاية' : 'Pita without a pan', render(lang, 'toast').text).unknown, true)
    assert.equal(prepare({ ...input, prompt: correction }).unknown, true)
  })

  test('do not offer the reverse of an explicit texture request in ' + lang, () => {
    for (const [question, correct, wrong] of [
      [ar ? 'بدي الطحينة أكثف مو أخف' : 'I want thicker tahini, not thinner', 'thicken', 'sesame'],
      [ar ? 'بدي الطحينة أخف مش أكثف' : 'I need thinner tahini, not thicker', 'sesame', 'thicken'],
      [ar ? 'الطحينة أخف من المطلوب' : 'My tahini is thinner than I want', 'thicken', 'sesame'],
      [ar ? 'طحينة أتقل من اللازم' : 'Tahini is thicker than needed', 'sesame', 'thicken'],
      [ar ? 'كترت المي بالطحينة' : 'I over-diluted the tahini', 'thicken', 'sesame'],
      [ar ? 'كيف بحمّص الرغيف؟' : 'How can I toast the pita?', 'toast', 'soften'],
      [ar ? 'كيف بطرّي الخبز؟' : 'How can I soften this pita?', 'soften', 'toast'],
    ]) {
      const plan = prepare({ ...input, prompt: question })
      assert.ok(plan.allowed.includes(correct))
      assert.ok(!plan.allowed.includes(wrong))
      assert.ok(!plan.allowed.includes('roast'))
      assert.throws(() => validate(plan, choice(wrong)))
      assert.equal(validate(plan, choice('unknown')).text, render(lang, 'unknown').text)
    }
    const cancel = ar ? 'بدي طحينة أخف، قصدي أكثف' : 'Thinner tahini, actually I meant thicker'
    assert.equal(prepare({ ...input, prompt: cancel }).tip, 'thicken')
    const bread = ar ? 'كيف حمّص الرغيف؟ قصدي أطرى' : 'Can I toast this pita? I meant softer'
    assert.equal(prepare({ ...input, prompt: bread }).tip, 'soften')
    const avoid = '\nCURRENT KITCHEN\nDiet: No preference. Avoids: sesame. Max cooking time: Any.'
    assert.equal(prepare({ ...input, prompt: cancel, system: avoid }).unknown, true)
    const history = [{ role: 'user', text: ar ? 'بدي حمص رغيف' : 'I want to toast pita' },
      { role: 'model', text: render(lang, 'toast').text }]
    const change = ar ? 'بدي أطريه' : 'Can I soften it?'
    assert.deepEqual(prepare({ ...input, history, prompt: change }).allowed, ['unknown', 'soften'])
    const different = ar ? 'قصدي شوربة أكثف' : 'I meant a thicker soup'
    const changed = prepare({ ...input, history, prompt: different })
    assert.equal(changed.tip, undefined)
    assert.ok(!changed.allowed?.some(key => key === 'toast' || key === 'soften'))
    const bitter = ar ? 'المرارة بالخضرة المطبوخة قوية' : 'Bitter cooked greens'
    assert.ok(prepare({ ...input, prompt: bitter }).allowed.includes('bitter'))
    const peas = ar ? 'خبز مع حمص مسلوق' : 'Bread with cooked chickpeas'
    assert.ok(prepare({ ...input, prompt: peas }).allowed.includes('roast'))
  })

  test('distinguish removing a flavor from running out of food in ' + lang, () => {
    const soften = ar ? 'كيف بشيل حدّة البصل المقطّع؟' : 'How do I take the bite out of onion?'
    const missing = ar ? 'ما ضل عندي بصل' : 'I am out of onions'
    assert.ok(prepare({ ...input, prompt: soften }).allowed.includes('onion'))
    assert.ok(!prepare({ ...input, prompt: missing }).allowed?.includes('onion'))
    const dry = ar ? 'كيف بسحب الرطوبة من الفطر؟' : 'How do I get moisture out of mushrooms?'
    const empty = ar ? 'ما ضل عندي فطر' : 'I ran out of mushrooms'
    assert.ok(prepare({ ...input, prompt: dry }).allowed.includes('mushrooms'))
    assert.ok(!prepare({ ...input, prompt: empty }).allowed?.includes('mushrooms'))
  })

  test('compare the requested action with the proposed tip in ' + lang, () => {
    const plan = prepare(input)
    const menu = plan.body.messages[0].content
    assert.ok(menu.includes(advice.toast[0]))
    assert.equal(menu.includes(advice.toast[1]), ar)
    assert.ok(!plan.body.grammar.includes(advice.toast[1]))
    const blocked = text => prepare({ ...input, prompt: text }).allowed ?? []
    assert.ok(!blocked(ar ? 'كيف بخلّل فليفلة؟' : 'How do I pickle peppers?').includes('pepper'))
    assert.ok(!blocked(ar ? 'كيف بشيل ريحة البصل عن إيدي؟' :
      'Remove the onion smell on my hands').includes('onion'))
    const roasted = ar ? 'شو بيساعد بتقشير الفليفلة المشوية؟' : 'How do I peel roasted peppers?'
    assert.ok(prepare({ ...input, prompt: roasted }).allowed.includes('pepper'))
  })

  test('preserve restrictions in longer questions in ' + lang, () => {
    const text = ar ? 'خبز، حليب، فلفل مشوي، بصل، زبدة، ريحان، حمص، طحينة، فطر، لبن، بقدونس، يقطين، فجل' :
      'bread, milk, roasted pepper, onion, butter, basil, chickpeas, tahini, mushroom, yogurt, parsley, squash, radish'
    const preference = 'Diet: Vegan. Avoids: sesame. Max cooking time: Any.'
    const system = '\nCURRENT KITCHEN\n' + preference
    const history = [{ role: 'user', text: 'a'.repeat(1000) }, { role: 'model', text: 'b'.repeat(1000) }]
    const { body, allowed } = prepare({ ...input, system, history, prompt: text })
    assert.ok(!allowed.includes('sesame') && !allowed.includes('milk'))
    assert.equal(JSON.parse(body.messages[1].content).preferences, preference)
    assert.ok(!body.messages[0].content.includes(advice.toast[1]))
    assert.ok(body.messages.reduce((n, m) => n + Buffer.byteLength(m.content), 0) <= 3700)
  })

  test('equipment corrections stay within their clause in ' + lang, () => {
    const history = [
      { role: 'user', text: ar ? 'كيف بسخّن البيتزا؟' : 'How should I reheat pizza?' },
      { role: 'model', text: ar ? 'جرب الفرن.' : 'Try the oven.' },
    ]
    const choices = prompt => prepare({ ...input, prompt, history }).allowed ?? []
    assert.ok(choices(ar ? 'ما عندي فرن، عندي مقلاية بس.' :
      'No oven, but I have a skillet.').includes('pizza'))
    for (const text of ar ? ['ما عندي فرن ولا مقلاية', 'المقلاية خربانة', 'ما معي مقلاة'] :
      ['No oven or skillet', 'The skillet is broken', 'I don’t have a pan']) {
      assert.ok(!choices(text).includes('pizza'))
    }
    const pastry = ar ? 'الفرن عطلان، كيف بخبز التارت؟' :
      'The oven is broken. How do I bake a tart?'
    assert.ok(!choices(pastry).includes('pastry'))
    assert.ok(!choices(pastry).includes('pizza'))
  })

  test('loopback preview serves only opted-in requests in ' + lang, async t => {
    let calls = 0
    const server = previewServer(localInference('temporary', async (url, options) => {
      calls++
      assert.equal(url, 'http://127.0.0.1:8483/v1/chat/completions')
      assert.equal(options.redirect, 'error')
      assert.equal(options.headers.Authorization, 'Bearer temporary')
      return Response.json(choice(calls === 1 ? 'toast' : 'invalid'))
    }))
    server.listen(0, '127.0.0.1')
    await once(server, 'listening')
    t.after(() => server.close())
    const url = 'http://127.0.0.1:' + server.address().port + '/v1/text'
    const post = (data, extra = {}) => fetch(url, { method: 'POST',
      headers: { ...headers, ...extra }, body: JSON.stringify(data) })
    const preflight = await fetch(url, { method: 'OPTIONS', headers: { origin } })
    assert.equal(preflight.headers.get('Access-Control-Allow-Origin'), origin)
    assert.equal((await post(input, { origin: 'https://example.org' })).status, 403)
    assert.equal((await post(input, { 'X-Frigo-Install': '' })).status, 403)
    assert.equal((await post({ ...input, prompt: 'x'.repeat(65536) })).status, 413)
    assert.equal((await post({ ...input, format: 'json' })).status, 400)
    assert.deepEqual(await (await post({ ...input, prompt: ar ? 'كم غرام؟' : 'How many grams?' })).json(),
      { lookup: true })
    assert.equal(calls, 0)
    assert.equal((await (await post(input)).json()).text, advice.toast[ar ? 1 : 2])
    assert.equal((await post(input)).status, 502)
    assert.equal(calls, 2)
  })
}
