"""Offline evidence check for explicit item and weight statements."""
from dataclasses import dataclass
import re

from answer_fields import fold
from dialogues import SYSTEM

WORDS = re.compile(r"[\w]+(?:['’-][\w]+)*")
PREFIX = re.compile(r'^(?:[وف]?(?:[بل]?(?:ال)?|لل))(?=[\u0621-\u064a]{3})')
STOP = set("""
a about all am an and as at before both by can count did do for from g give got gram grams
amount bag bags figure label measurements notes scale value weights reading weighed وزنته وزنت الوزن بالميزان الميزان بالغرام كمية
had have here how i if in is it list many me my name note number of on only or please
record recorded say that the these this to today was weigh weight what which with you
انا من عندي في عن هاد شو وزن غ كم هو كان هاي هال عندك مع قديش من على هي او غرام رقم
""".split())
UNIT = r'(?:g|grams?|غ|غرامات|غرام)'
AMOUNT = rf'(?<![\w.,/+−-])(\d{{1,4}})\s*{UNIT}(?!\w)'
MEASURE = re.compile(AMOUNT)
SPACE = r'[\s،,:()=—]*'
BEFORE = re.compile(rf'{AMOUNT}\s+(?:(?:of|for|من|ل)\s+)(?:the\s+)?$')
AFTER = re.compile(rf'^{SPACE}(?:(?:weighs|weighed|came to|is|was|at|وزنه|هو|طلع|وطلع)\s+)?{AMOUNT}')


@dataclass(frozen=True)
class Evidence:
    reason: str
    subject: str = ''
    amount: str | None = None


def related(left, right):
    if left == right:
        return True
    a, b = PREFIX.sub('', left), PREFIX.sub('', right)
    return a == right or b == left or a == b


def subject(opening, question):
    """Return the longest shared contiguous content phrase, or abstain on ties."""
    start = WORDS.findall(opening)
    ask = WORDS.findall(question)
    choices = set()
    for i, word in enumerate(ask):
        if word in STOP or word.isdecimal():
            continue
        for j, term in enumerate(start):
            if not related(word, term):
                continue
            phrase = []
            for a, b in zip(ask[i:i+4], start[j:j+4]):
                if not related(a, b) or a.isdecimal():
                    break
                phrase.append(min((a, b), key=len))
                if a not in STOP:
                    choices.add(tuple(phrase))
    if not choices:
        return ()
    longest = max(map(len, choices))
    candidates = [x for x in choices if len(x) == longest]
    if len(candidates) != 1:
        return None
    chosen = candidates[0]
    if any(all(word not in chosen for word in other) for other in choices):
        return None
    return chosen


def locate(text, terms):
    words = list(WORDS.finditer(text))
    for i in range(len(words)-len(terms)+1):
        window = words[i:i+len(terms)]
        if (all(related(t, m[0]) for t, m in zip(terms, window))
                and all(not text[a.end():b.start()].strip() for a, b in zip(window, window[1:]))):
            yield window[0].start(), window[-1].end()


def resolve(messages):
    if (len(messages) < 4 or messages[0]['role'] != 'system'
            or any(m['role'] != ('assistant' if i % 2 else 'user')
                   for i, m in enumerate(messages[1:])) or messages[-1]['role'] != 'user'):
        raise ValueError('Expected a conversation ending in a question')
    context = messages[0]['content']
    users = [fold(m['content']) for m in messages if m['role'] == 'user']
    if context == SYSTEM and len(users) >= 3:
        opening = users.pop(0)
    elif context.startswith(SYSTEM+'\n'):
        opening = fold(context[len(SYSTEM):])
    else:
        return Evidence('no inventory')
    if len(users) != 2:
        return Evidence('multiple updates')
    note, ask = users
    # Some users supply the entire inventory in the update, after a greeting.
    terms = subject(opening, ask)
    if terms == ():
        terms = subject(note, ask)
    if not terms:
        return Evidence('ambiguous subject')
    name = ' '.join(terms)
    positions = list(locate(note, terms))
    if len(positions) != 1:
        return Evidence('not uniquely mentioned', name)
    a, b = positions[0]
    left, right = note[:a], note[b:]
    # A repeated adjacent modifier may distinguish two products sharing a noun.
    head, tail = WORDS.findall(left), WORDS.findall(right)
    for extra, before in ((head[-1:] if left.endswith(' ') else [], True),
                          (tail[:1] if right.startswith(' ') else [], False)):
        if extra and extra[0] not in STOP and not extra[0].isdecimal():
            longer = tuple(extra)+terms if before else terms+tuple(extra)
            if next(locate(opening, longer), None) is not None:
                return Evidence('partial name', name)
    prior = BEFORE.search(left)
    command = re.match(r'^\s+(change|use|غير|اعتمد)\s+', right)
    local = right[command.end():] if command else right
    following = AFTER.search(local)
    if bool(prior) == bool(following):
        return Evidence('no unique adjacent amount', name)
    chosen = prior or following
    value = chosen[1]
    reason = 'direct'
    suffix = local[following.end():] if following else right
    if following:
        correction = re.match(rf'\s+(to|instead of|بدل|ل)\s+{AMOUNT}', suffix)
        if command and not correction:
            return Evidence('incomplete correction', name)
        if correction:
            if correction[1] in ('to', 'ل'):
                value = correction[2]
            suffix = suffix[correction.end():]
            reason = 'explicit correction'
        else:
            revision = re.match(rf"^\s+(?:but\s+)?(?:it's\s+|it is\s+|هي\s+)?"
                                rf"(?:actually|corrected to|فعليا|تصحيح)\s+(?:هي\s+)?{AMOUNT}", suffix)
            if revision:
                value = revision[1]
                suffix = suffix[revision.end():]
                reason = 'explicit correction'
    rest = re.split(r'[.!?؟،,;]', suffix, maxsplit=1)[0]
    if (following and MEASURE.search(rest)) or re.search(r'(?:correct|instead|actually|عدل|صحح|فعليا)', suffix):
        return Evidence('conflicting figures', name)
    if int(value) == 0:
        return Evidence('nonpositive amount', name)
    return Evidence(reason, name, value)
