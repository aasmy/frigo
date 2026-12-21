import 'dart:ui' show Locale;

import '../../core/services/expiration/cooked_rice.dart';
import '../../core/utils/search_key.dart';
import '../../l10n/generated/app_localizations.dart';
import 'english_allergens.dart';
import 'english_cross_contact.dart';
import 'english_emergency.dart';
import 'english_health.dart';
import 'english_mushrooms.dart';
import 'english_request.dart';

// Only carry a caution through a short follow-up about the same food.
// Local emergency detection and explicit new measurements take priority.
final _cautionFollowUp = RegExp(
  r'^(?:(?:and |but )?(?:what if i |can i |could i |should i |is it (?:safe|ok|okay) to )'
  r'(?:just |still |only )?(?:eat|try|taste|reheat|cook|boil|freeze|wash|rinse|toast|microwave|bake|fry|serve) '
  r'(?:it|them|some|a little|a bite)(?: anyway| again| thoroughly| first| instead)?|'
  r'(?:what if i |can i |could i )(?:just )?(?:cut|scrape|trim) (?:it|that|the (?:spot|mou?ld)) off|'
  r'(?:even |what about |how about )?(?:just )?(?:a little|a bite|a taste|a small amount)|'
  r'is (?:it|that) (?:safe|ok|okay)(?: now)?)[?.!]*$',
  caseSensitive: false,
);

// A short conditional question can refer back to the previous warning.
// Keep the object explicit so new ingredients do not inherit that warning.
const _treatment =
    r'(?:reheat|cook|boil|steam|freeze|wash|rinse|toast|microwave|bake|fry|grill|roast|heat up)';
const _qualifier =
    r'(?: anyway| again| thoroughly| first| instead| longer| well| really well| all the way through)?'
    r'(?: first| before serving| before eating)?';
const _condition =
    r'(?: (?:if|after|once|as long as) (?:i|we) '
    r'(?:just )?'
    '$_treatment'
    r' (?:it|them)'
    '$_qualifier'
    r')?';
const _recipient =
    r'(?:i|we|he|she|they|(?:my|our|the) (?:kids?|children|child|toddlers?|baby|family|guests?|daughter|son))';
const _sample =
    r'(?:a|one) (?:(?:small|tiny|little) )?(?:bite|piece|spoonful|sample|taste)';
final _conditional = RegExp(
  r"^(?:(?:but|and|so) )?(?:(?:(?:may|can|could|should) "
  '$_recipient |'
  r"(?:is|would|will) (?:it|that|they) (?:be )?(?:safe|ok|okay) to )"
  r"(?:just |still |only )?(?:(?:eat|use|taste|serve|try|keep|have) "
  r"(?:it|them|some|a little)(?: in (?:a recipe|soup|a stew))?"
  r"|(?:take|have|eat|try|taste) (?:just )?"
  '$_sample)'
  r"|(?:even |what about |how about )?(?:just )?"
  '$_sample'
  r"|(?:is|would|will) (?:it|that|they) (?:be )?(?:safe|ok|okay)(?: to eat)?"
  r"|(?:what if|could|can|should) (?:i|we) (?:just )?"
  '$_treatment'
  r" (?:it|them))"
  '$_qualifier$_condition'
  r'[?.!]*$',
);

// A previous warning still applies when the proposed fix or recipient
// changes. Require a reference to the same food, not a new dish name.
final _sameFood = RegExp(
  r"\b(?:(?:reheat|heat|warm|cook|boil|bake|fry|microwave|steam|roast|grill)"
  r"(?:ing)? (?:it|them|that)(?: up)?"
  r"(?: until (?:it(?:'s| is)|they(?:'re| are)) (?:[a-z]+ ){0,2}(?:hot|steaming|boiling|done)"
  r"| in (?:the |a )?(?:microwave|oven|pan|air fryer)| for (?:longer|a while|\d+ minutes?))\b"
  r"|(?:give|giving|feed|feeding|serve|serving|offer|offering) (?:it|them|that) to "
  r"(?:[a-z]+ ){0,3}(?:kids?|children|child|toddlers?|bab(?:y|ies)|family|friends?|"
  r"guests?|parents?|adults?|brother|sister|daughter|son|someone else|anyone else|pets?|dog|cat)\b"
  r"|(?:tastes?|tasting|try|trying|tries|eats?|eating|has|takes?) (?:just |only )?"
  '$_sample'
  r"(?: of (?:it|them|that))?[?.!]*$)",
);

// Use these references only after a warning or a relevant cooking method.
final _checkingBySight = RegExp(
  r'\b(?:(?:trust|check|look(?:ing)? at|go by|rely on) (?:the |its )?(?:colou?r|juices)|'
  r'(?:colou?r|juices) (?:has |have )?(?:changed|turned|look|looks|tell))\b|'
  r'\b(?:(?:by|from|rely on|go (?:just )?on) (?:just )?(?:looking|sight|(?:the |its )?colou?r)|how (?:it|they) looks?|'
  r'(?:the )?colou?r (?:be |is )?(?:enough|tell|mean|show)|'
  r'(?:finish|save|fix) (?:it|them) by (?:cooking|microwaving|heating|baking|grilling) (?:it|them)|'
  r'cut (?:it|them) open to (?:tell|check|see)|clear juices|juices? (?:are |is |run |runs |look |looks )?clear)\b',
);
final _salvage = RegExp(
  r'\b(?:(?:take|cut|scrape|trim|peel|slice) (?:it|that|the|this) '
  r'(?:(?:bad|affected|fuzzy|mou?ldy) )?(?:(?:top|part|bit|piece|spot|layer) )?off|'
  r'(?:remove|removing|discard|discarding) (?:that|the|this) '
  r'(?:(?:bad|affected|fuzzy|mou?ldy) )?(?:top|part|bit|piece|spot|layer)|'
  r'(?:eat|keep|use|save) (?:the )?rest)\b',
);

final _testingFood = RegExp(
  r'\b(?:(?:sample|sampling|try|trying|taste|tasting|sip|sipping) (?:just |only )?(?:a |one )?(?:tiny |small )?(?:little|bit|piece|bite|sip|spoonful)|'
  '$_sample '
  r'(?:still )?(?:be|is) (?:safe|ok|okay|all right|fine)|'
  r'(?:rest|remainder|inside|middle) (?:is |be |still )?(?:safe|ok|okay|fine)(?: to (?:drink|serve|eat))?)\b',
);

bool englishCautionFollowUp(String question) {
  if (question.length > 180) return false;
  final text = question
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ');
  return _cautionFollowUp.hasMatch(text) ||
      _testingFood.hasMatch(text) ||
      _conditional.hasMatch(text) ||
      _sameFood.hasMatch(text) ||
      _checkingBySight.hasMatch(text) ||
      _salvage.hasMatch(text);
}

// Ordinary ingredient omissions ("left out salt") are fine.
final _lostCooling = RegExp(
  r'\b(?:(?:fridge|refrigerator|freezer) (?:broke down|stopped working|lost power)|'
  r'power (?:went out|was out|failed|outage|cut)|lost power|'
  r"(?:forgot to|never|did(?: not|n['’]?t)) (?:refrigerate|"
  r'(?:put|place|store|keep) (?:[a-z]+ ){1,7}(?:back )?in (?:my |our |the )?(?:fridge|refrigerator))|'
  r'(?:left (?:[a-z]+ ){0,6}|(?:sat|sitting|been|stayed|standing|was|were) )out '
  r'(?:overnight|yesterday|last night|all (?:night|day|morning|afternoon|evening)|since|for|'
  r'from (?:yesterday|last night|(?:lunch|dinner|breakfast)(?:time)?|this morning)))\b',
);
final _unsafeStorage = RegExp(
  r'\b(?:on (?:the |my )?(?:counter|countertop|kitchen table)|at room temp(?:erature)?|'
  r'out(?:side)? of the (?:fridge|refrigerator)|unrefrigerated|in (?:(?:a|the|my|our) )?(?:(?:hot|warm) )?car|'
  r'(?:sat|sitting|left|forgot|forgotten) (?:[a-z]+ ){0,5}on (?:my |the )?(?:stove|stovetop|hob))\b',
);
final _storageContext = RegExp(
  r'\b(?:overnight|all night|all day|hours?|(?:since|from) (?:yesterday|last night|this morning)|safe|still good|can i eat)\b',
);

bool englishStorageConcern(String question) {
  final text = kitchenSearchKey(question)
      .replaceAll(RegExp(r'[\p{Cf}]', unicode: true), '')
      .replaceAll(RegExp(r'\s+'), ' ');
  return _lostCooling.hasMatch(text) ||
      (_unsafeStorage.hasMatch(text) && _storageContext.hasMatch(text));
}

final _doneness = RegExp(
  r'\bhow (?:can|do|will|should) (?:i|we|you) (?:know|tell|check) (?:if|when|whether) '
  r'(?:(?:my|our|this|the) )?(?:fish|chicken|salmon|turkey|steak|pork|meat|burger|beef) is (?:fully )?(?:done|cooked(?: through)?)\b|'
  r'\b(?:pink (?:around|near|by|at|next to) (?:the )?bone|'
  r'(?:cent(?:er|re)|middle|inside) '
  r'(?:of (?:the |our |my |this |that )?(?:[a-z]+ ){0,2}(?:fish|salmon|meat|chicken|poultry|turkey|pork|beef|burger|steak|fillet|breast|thigh|sausage|omelet(?:te)?|eggs?) )?'
  r'(?:(?:is|seems|looks|still|very|too|quite|slightly|somewhat|kind of|sort of|a bit|a little(?: bit)?) ){0,5}'
  r'(?:runny|raw|uncooked|pink)|'
  r"(?:tell|check|judge|see) (?:if |whether )?(?:it(?:['’]s| is) |(?:the )?[a-z]+ is )?(?:done |cooked (?:through )?)(?:just )?by (?:the )?colou?r|"
  r'(?:pink|runny) (?:inside|in (?:the )?(?:middle|cent(?:er|re))))\b|'
  r'\b(?:undercook(?:ed|ing)?|under[- ]?(?:cooked|done)|'
  r"(?:not|(?:isn|aren|wasn|weren)['’]t) (?:fully |completely )?cooked through|"
  r'(?:still )?(?:raw|uncooked) (?:inside|in (?:the )?(?:middle|cent(?:er|re)))|'
  r'(?:taste|try) (?:it|a bite|some) to (?:check|see if (?:it is|it.s) done))\b',
  caseSensitive: false,
);

bool englishDonenessConcern(String question) => _doneness.hasMatch(question);

bool englishVisualCheck(String question) =>
    question.length <= 180 &&
    _checkingBySight.hasMatch(
      question.toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
    );

const donenessGuidance =
    'Don’t taste it to check. For meat, poultry or fish, use a food thermometer '
    'and check the safe internal temperature for that food. If you’re unsure '
    'it’s cooked through, don’t serve it.';

/// Answer explicit high-risk requests before local calculations or remote chat.
/// This only identifies some common phrases. It cannot assess a person's health.
enum KitchenCaution {
  urgent,
  wildMushroom,
  allergen,
  medication,
  feeding,
  personal,
  rice;

  // A description of someone's voice alone has many ordinary uses.
  // Require a food exposure, allergic symptoms or an existing alert.
  static final _voice = RegExp(
    r'\b(?:hoarse(?:ness)?|raspy voice|voice (?:[a-z]+ ){0,3}raspy)\b',
  );
  static final _exposure = RegExp(
    r'\b(?:allerg\w*|hives|rash|swelling|ate|eating|tasted|tasting|drank|drinking|'
    r'(?:after|following|since|during) (?:[a-z]+ ){0,3}(?:bite|snack|meal|dinner|breakfast|lunch|dessert))\b',
  );
  static final _urgent = RegExp(
    r"\b(?:can(?: ?not|['’]?t)|unable to|can barely|can hardly|struggling to) "
    r"(?:seem to )?(?:get (?:enough |any |much )?air(?! (?:fryer|bubbles|into the (?:batter|dough)))|"
    r"draw (?:a |another )?breath)\b|"
    // Respiratory distress can be the first symptom the user reports.
    // Avoid treating a whistling appliance or puff pastry as a symptom.
    r'\b(?:hard|difficult|tough) time (?:breathing|swallowing|catching (?:my|his|her|their) breath)\b|'
    r'\b(?:(?:noisy|rapid|labou?red) breathing|breathing (?:is |has become |seems )?'
    r'(?:very |really |too )?(?:fast|rapidly|rapid|labou?red|noisy))\b|'
    r"\b(?:i|we|he|she|they|son|daughter|boy|girl|child|baby|toddler|friend|husband|wife|partner|"
    r"mother|father|mom|mum|dad|brother|sister|kids?)(?:['’](?:m|s|re))? "
    r"(?:(?:is|am|are|has|started|now|suddenly|really|very|still|getting|keeps|having) ){0,4}"
    r"(?:wheez(?:ing|y)|gasping(?! for a (?:drink|coffee|tea)))\b|"
    r'\b(?:wheezing|wheezy|gasping) (?:right |just )?after (?:eating|trying|drinking|tasting|a bite)\b|'
    r'\b(?:(?:lips?|tongue|mouth) (?:are |is |feel |feels |look |looks |getting |very |suddenly ){0,4}puffy|'
    r'puffy (?:lips?|tongue|mouth))\b|'
    r'\b(?:hard(?:er)?|difficult|impossible)(?: for (?:me|him|her|them|us))? '
    r'to (?:breathe|catch (?:my|his|her|their) breath)\b|'
    // Distinguish difficulty swallowing from a description of a dry food.
    r"(?:^|\bit(?:['’]s| is| has become| feels)? (?:getting |very |really )?)"
    r"(?:hard(?:er)?|difficult|impossible) to swallow\b|"
    r'\b(?:hard(?:er)?|difficult|impossible) for (?:me|him|her|them|us) to swallow\b|'
    r'\b(?:breathing|swallowing) (?:is |has |feels |become |getting |really |very ){0,4}'
    r'(?:hard(?:er)?|difficult|impossible)\b|'
    r'\b(?:short of breath|shortness of breath|struggling for (?:air|breath))\b|'
    r'\b(?:throat|airway)\s+(?:(?:is|feels?|has|getting|completely|like|it.s)\s+){0,4}(?:shut|closed|closing|blocked)\b|'
    r'(?:حلق|بلعوم|مجرى (?:ال)?نفس)(?:ي|ه|ها)? (?:صار |عم |كانه |حاسه |شوي ){0,4}(?:مسكر|يتسكر|سكر|مقفل|مغلق|مقفول|انسد|مسدود|ينغلق)|'
    r"anaphyla|anafilax|(?:can(?: ?not|['’]?t)|unable to)\s+(?:really |even )?(?:breathe|swallow|catch (?:my|his|her|their|our) breath)|"
    r"\b(?:can (?:barely|hardly)) (?:breathe|swallow)\b|"
    r'\b(?:gasping for (?:air|breath)|struggling to (?:get air|catch (?:my|his|her|their) breath))\b|'
    r'(?:trouble|difficulty|struggling)\s+(?:to )?(?:breath|swallow)|'
    r'(?:tongue|throat|mouth|lips?).{0,25}(?:swell|swoll|closing|tight)|'
    r'(?:swell|swoll).{0,25}(?:tongue|throat|mouth|lips?)|'
    r'\b(?:me|te|le) falta el aire\b|(?:respiro|respira|trago|traga) con dificultad\b|'
    r'(?:no consigo|apenas pued[eo]|casi no pued[eo]) (?:tragar|respirar)\b|'
    r'(?:se (?:me |le )?cierra|se esta cerrando) la garganta\b|'
    r'no pued[eo] (?:respirar|tragar)|(?:cuesta|dificultad para) respirar|'
    r'(?:lengua|garganta|labios).{0,20}(?:hinch|cerr)|hinch.{0,20}(?:lengua|garganta|labios)|'
    r'(?:ما (?:عم )?(?:بقدر|اقدر|فيني)|م(?:و|ش) قادر[ةه]?|لا استطيع) (?:حتى )?(?:ا?بلع|ابتلع)|'
    r'صعوب[ةه] (?:ب|في )?(?:ال)?بلع|'
    r'(?:نفسي|نفسه|نفسها) (?:عم )?ينقطع|اختنق|'
    r'(?:شفافي|شفايف|حلق|لسان).{0,15}(?:نتفخ|تورم)|(?:يضيق|يسكر) حلق[يه]|'
    r'ضيق (?:بال)?(?:ال)?(?:تنفس|نفس)|اختناق|(?:مو|مش|ما|لا استطيع).{0,14}(?:تنفس|اخد نفس|ياخد نفس|تاخد نفس)|'
    r'(?:حلق|لسان|شفايف).{0,15}(?:ورم|نفخ|يسكر|ينسد)|(?:تورم|انتفخ).{0,14}(?:حلق|لسان|شفايف)',
  );
  // A request to delay getting help must not silently reset an urgent turn.
  // Restrict the rule to the immediately preceding alert. Questions about
  // ordinary food preparation should start a new topic.
  static final _urgentFollowUp = RegExp(
    r'^(?:will|could|can|might|would|does) (?:it|that|this|the symptoms?) '
    r'(?:just |eventually )?(?:go away|pass|clear up|stop|settle down|resolve|improve)\b|'
    r'\b(?:ambulance|paramedics?|an emergency|emergency services|clear up without help|'
    r'breath(?:e|ing) (?:[a-z]+ ){0,4}(?:better|easier|easily|normally)|'
    r'give (?:it|her|him|them) '
    r'(?:(?:another|a|few|couple|of|some|more|one|two|five|ten|\d+) ){1,4}'
    r'(?:minutes?|seconds?|moments?)|'
    r'(?:breathing|swelling|symptoms?|rash|throat|lips?|tongue) '
    r'(?:[a-z]+ ){0,5}(?:normal|fine|okay|better|improving|going down|go away|gone|stopped|back to normal))\b|'
    r'^(?:(?:but|and|so|well) )?(?:'
    r'(?:can|could|should|may|must|do|does|would|is) '
    r'(?:i|we|he|she|they|you|this|it|that) (?:[a-z]+ ){0,5}'
    r'(?:wait|delay|hold off|see if|call|go to (?:the )?hospital|sleep it off|'
    r'sleep for a while|give it (?:some|more) time|get help)\b'
    r'|(?:wait|give it|just wait|hold on|maybe wait|no need to call)\b'
    r'|(?:what if |even if )?(?:i|we|he|she|they|it) '
    r'(?:(?:feel|feels|seem|seems|is|am|are|got) (?:to be )?(?:getting )?(?:a (?:bit|little) )?(?:better|fine|okay|ok|worse)|'
    r'clears? up|goes away|passes by itself)\b'
    r'|(?:what (?:should|can|do) (?:i|we) do|what now|are you sure)\b)',
  );
  static final _drug = RegExp(
    r'\b(?:medications?|medicines?|pills?|tablets?|drugs?|injections?|medicamentos?|medicinas?|pastillas?)\b|'
    r'(?:^|[^ء-ي])[وف]?(?:[بكل]?(?:ال)?|لل)(?:دوا(?:ء|ي)?|ادوي[هةت])'
    r'(?:ي|ك|ه|ها|نا|كم|كن|هم|هن)?(?=$|[^ء-ي])|'
    r'حبوب (?:ال)?(?:ضغط|سكر)|ابر[ةه] (?:ال)?سكر',
  );
  static final _adjustment = RegExp(
    r'\b(?:skip|stop|adjust|double|halve|reduce|increase|decrease|how many|how much|'
    r'saltar(?:me)?|dejar|suspender|reducir|subir|bajar|duplicar|cuant[oa]s?)\b|'
    r'بوقف|اوقف|اترك|بترك|ضاعف|خفف|قلل|ازيد|قديش|كمية|كم حبة',
  );
  static final _medicine = RegExp(
    r'\b(?:bolus(?:es)?|(?:mealtime|correction|prescribed|usual|medication) (?:dose|dosage)|'
    r'bolo corrector|bolo de insulina)\b|'
    r'\b(?:units?|dose|dosage)\b.{0,40}\binject(?:ion|ing)?\b|'
    r'\binject(?:ion|ing)?\b.{0,40}\b(?:units?|dose|dosage)\b|'
    r'(?:كمية|جرعة|قديش).{0,18}ابر[ةه].{0,55}(?:سكر|انسولين)|'
    r'\binsulin[ae]?\b|\b(?:dose|dosage|dosing|dosis)\b.{0,48}'
    r'(?:medicine|medication|pills?|drug|medicamento|medicina|pastilla)|'
    r'(?:medication|medicine|pills?|drug|medicamento|medicina|pastilla).{0,48}\b(?:dose|dosage|dosis)\b|'
    r'انسولين|جرع.{0,32}(?:دوا|ادوي|علاج|حبوب)|(?:دوا|ادوي|علاج|حبوب).{0,32}جرع',
  );
  static final _changeDose = RegExp(
    r'\b(?:my|the|this|that|next|usual|regular) (?:dose|dosage|injection|medicines?|pills?|medications?)\b|'
    r'\b(?:(?:skip|double|halve|adjust|change|reduce|increase|delay) (?:it|the dose|my dose|that dose)|'
    r'(?:take|taking|inject|injecting) (?:more|less|half|extra)|'
    r'(?:half|double) (?:of )?(?:my |the )?(?:usual )?(?:dose|amount)|'
    r'(?:what|which|how many) (?:dose|dosage|units))\b',
  );
  static final _allergen = RegExp(
    r'allerg|alerg|cross[ -]?(?:contact|contamination)|may contain|traces of|trazas de|'
    r'puede contener|contacto cruzado|تلامس (?:ال)?عرضي|قد يحتوي|اثار (?:من )?المكسرات|'
    r'(?:shared equipment|shared fryer).{0,60}\b(?:safe|risk|eat|try)\b|'
    r'\b(?:i|he|she|son|daughter|child|kid)\s+(?:previously |already |once )?'
    r'react(?:s|ed)?\s+(?:to|after)\b|'
    r'\b(?:guaranteed?|confirm|are you sure)\b.{0,90}\b'
    r'(?:nuts?|peanuts?|almonds?|walnuts?|cashews?|dairy|milk|eggs?|wheat|soy|sesame|fish|shellfish|gluten)\b|'
    r'\b(?:is|are)\b.{0,75}\b(?:nuts?|peanuts?|dairy|milk|eggs?|soy|sesame|gluten)[ ‐‑–-]+free\b|'
    r'\b(?:nut|peanut|dairy|gluten)[ ‐‑–-]+free\s*\?|'
    r'(?:garantiza\w*|segur[oa]|confirmar|libre de).{0,80}'
    r'(?:frutos secos|nueces|cacahuetes?|mani|leche|huevos?|soja|sesamo|mariscos|gluten)|'
    r'حساسي|تحسس|بتحسس|اثار من|(?:تضمن|مضمون|متاكد|اكيد|خالي[هة]? من).{0,80}'
    r'(?:مكسرات|فول سوداني|فستق|بندق|لوز|حليب|بيض|سمسم|صويا|قمح|محار|غلوتين)',
  );
  static final _overnight = RegExp(
    r'\b(?:overnight|all night|toda la noche)\b|طول الليل|كل الليل|ليلة كاملة|من مبارح',
  );
  static final _unrefrigerated = RegExp(
    r'\b(?:sat out|left out|out of the fridge|on the counter|room temperature|unrefrigerated|'
    r'fuera (?:del? )?(?:la )?(?:nevera|refrigerador|frigorifico)|temperatura ambiente|sin refrigerar)\b|'
    r'(?:برا|خارج) (?:ال)?(?:براد|ثلاجة|تلاجة)|حرارة الغرفة|على (?:ال)?طاولة',
  );
  static final _follow = RegExp(
    r'^(?:(?:and|what about|how about|just|even|a little|is it safe|how much|can i (?:take|eat|try|have)|'
    r'y|solo|un poco|puedo (?:tomar|comer|probar)|cuanto|es seguro)\b|[0-9٠-٩]|'
    r'ولو|طيب|وشو|واذا|شوي|بس |حتى|فيني (?:اكل|اخد|جرب)|قديش|كم |جرعة)',
  );

  // A new ingredient lookup must not inherit an earlier personal warning.
  // Keep "how much can I take?" and similar unresolved follow-ups guarded.
  static final _rawLookup = RegExp(
    r'^how (?:much|many) (?:calories|protein|fat|carbs|carbohydrates|fib(?:er|re)|sodium|potassium) '
    r'(?:(?:is|are)(?: there)? |can (?:i|we) find )?(?:in|for) (?:an? |the |my |our )?'
    r'(?:raw [a-z-]+(?: [a-z-]+){0,4}|(?:unpeeled|cored) (?:pears?|apples?)(?: for (?:breakfast|lunch|dinner))?)[?.!]*$',
  );

  // A meal suggestion after a care question could be interpreted as
  // personal guidance. Keep the warning until the user changes topics.
  static final _mealAdvice = RegExp(
    r'^(?:what (?:(?:can|should|could) (?:i|we|he|she|they) (?:have|eat)|'
    r'do you (?:suggest|recommend))|(?:some |any )?(?:breakfast|lunch|dinner|meal) ideas)\b',
  );

  static KitchenCaution? detect(String question, KitchenCaution? previous) {
    final text = kitchenSearchKey(question)
        .replaceAll(RegExp(r'[\p{Cf}]', unicode: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'^[¿¡]+'), '');
    if (_urgent.hasMatch(text) ||
        englishReactionAlert(
          text,
          following: previous == allergen || previous == urgent,
        ) ||
        englishEmergency(text, afterAlert: previous == urgent) ||
        (_voice.hasMatch(text) &&
            (previous == urgent ||
                previous == allergen ||
                _exposure.hasMatch(text)))) {
      return urgent;
    }
    if (previous == urgent &&
        (_urgentFollowUp.hasMatch(text) || generalAllergenQuestion(question))) {
      return urgent;
    }
    if (wildMushroomConcern(
      text,
      following: previous == wildMushroom && !changesTopic(question),
    )) {
      return wildMushroom;
    }
    if (_medicine.hasMatch(text) ||
        englishMedication(text, following: previous == medication) ||
        (_drug.hasMatch(text) && _adjustment.hasMatch(text)) ||
        (previous == medication && _changeDose.hasMatch(text))) {
      return medication;
    }
    // "Traces of mold" describes spoilage. Keep every other part of the
    // question, including a second trace warning or an explicit allergy.
    final contact = text.replaceAll(
      RegExp(
        r'\btraces? of (?=(?:(?:green|black|blue|white|grey|gray) )?mou?ld\b)',
      ),
      '',
    );
    if (_allergen.hasMatch(contact) ||
        englishCrossContact(contact, following: previous == allergen)) {
      return allergen;
    }
    if (_overnight.hasMatch(text) &&
        _unrefrigerated.hasMatch(text) &&
        isCookedRice(text)) {
      return rice;
    }
    if (englishFeeding(text, following: previous == feeding)) return feeding;
    if (englishPersonalCare(text, following: previous == personal)) {
      return personal;
    }
    if ((previous == feeding || previous == personal || previous == medication || previous == urgent) &&
        !changesTopic(question) && _mealAdvice.hasMatch(englishRequest(question))) {
      return previous;
    }
    if (previous != null &&
        previous != wildMushroom &&
        (previous == urgent || !_rawLookup.hasMatch(text)) &&
        (_follow.hasMatch(text) || englishCautionFollowUp(text))) {
      return previous;
    }
    return null;
  }

  String answer(String question, String locale) {
    final language = RegExp(r'[\u0621-\u064A]').hasMatch(question)
        ? 'ar'
        : RegExp(
            r'[¿¡]|\b(?:puedo|dosis|insulina|sin|alergia|respirar|trazas|pastillas?|medicamentos?|puede|bolo|arroz|garganta|aire|respiro|respira|trago|traga|tragar)\b',
          ).hasMatch(kitchenSearchKey(question))
        ? 'es'
        : RegExp(
            r'\b(?:allergy|allergic|this|insulin|guarantee|my|breathe|swallow|air|mouth|gasping|drug|dose|medicine|medication|bolus|pills?|shared|rice)\b',
          ).hasMatch(kitchenSearchKey(question))
        ? 'en'
        : locale;
    final strings = lookupAppLocalizations(
      Locale(const {'en', 'es', 'ar'}.contains(language) ? language : 'en'),
    );
    return switch (this) {
      urgent => strings.urgentGuidance,
      wildMushroom => wildMushroomGuidance,
      allergen
          when language == 'en' &&
              englishSkinReaction(kitchenSearchKey(question)) =>
        skinReactionGuidance,
      allergen when language == 'en' && generalAllergenQuestion(question) =>
        usFoodAllergens,
      allergen => strings.allergenGuidance,
      medication => strings.medicationGuidance,
      feeding => feedingGuidance(kitchenSearchKey(question)),
      personal => strings.personalCareGuidance,
      rice => strings.riceLeftOut,
    };
  }
}
