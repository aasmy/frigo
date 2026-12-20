"""Resolve a limited single-field question, then verify the selected source."""
from functools import lru_cache
import re

from measurement_audit import FIELDS
from measurement_cards import request
from reader_fit import TERMS
from source_check import authorize, intents

# A full match is required. Do not discard unknown words, insert missing
# tags, split on punctuation or silently change the requested basis.
EN = (
    r'(?:(?:please )?(?:give me|read|show|show me|tell me|i need|i want|'
    r'could you show me|can i get|what is|how much) )?(?:the )?'
    r'FIELD(?: value| amount)? (?:for |in |from |under |on )?(?:option |row |line )?TAG',
    r'(?:for |in |row |line )?TAG,? (?:give me |how much |show me )?(?:the )?FIELD',
)
AR = (
    r'(?:(?:كم|قديش|بدي|بدي أعرف|عطيني|فرجيني|شو|ممكن|ممكن تورجيني|فيني أعرف) )?'
    r'(?:(?:كمية|قيمة|مقدار) )?FIELD(?: بس)? (?:في |من |بسطر |بالسطر |بالخيار |بـ )?'
    r'(?:(?:السطر|الخيار|الخانة) )?TAG',
    r'(?:(?:بالنسبة للخيار|السطر|الخيار|خانة) )?TAG،? (?:عطيني |قديش |كم )?FIELD',
)


@lru_cache(maxsize=2)
def patterns(ar):
    aliases = {}
    for name, code in FIELDS[ar].items():
        for word in TERMS[name]:
            if aliases.setdefault(word, code) != code:
                raise ValueError('Conflicting nutrient alias')
    field = '(?P<field>'+'|'.join(map(re.escape, aliases))+')'
    tag = r'(?P<tag>[أب])' if ar else r'(?P<tag>[ab])'
    end = (r'(?: بالغرام| لكل (?:100|١٠٠) غ)?(?: لو سمحت)?[.؟?]?' if ar else
           r'(?: in grams| per 100 g)?(?:,? (?:please|thanks))?[.?]?')
    return aliases, [re.compile(p.replace('TAG', tag).replace('FIELD', field)+end)
                     for p in (AR if ar else EN)]


def resolve(question, ar):
    key = ' '.join(question.split()).casefold()
    if key in intents(ar):
        return intents(ar)[key]
    aliases, matchers = patterns(ar)
    hits = set()
    for matcher in matchers:
        match = matcher.fullmatch(key)
        if match:
            hits.add((match['tag'].upper(), aliases[match['field']]))
    return hits.pop() if len(hits) == 1 else None


def lookup(question, item, context, names, facts):
    _, ar, slots = item
    target = resolve(question, ar)
    if target is None:
        return 4
    indices = [i for i, (tag, name, _) in enumerate(slots)
               if (tag, FIELDS[ar].get(name)) == target]
    if len(indices) != 1:
        return 4
    index = indices[0]
    canonical = request(ar, *target, 0)
    verified = authorize([context, dict(role='user', content=canonical)], index, names, facts)
    return index if verified is not None and verified == slots[index][2] else 4
