"""Flag missing or conflicting evidence. These diagnostics never award a pass."""
from collections import Counter
import re
import unicodedata

from boundaries import normalize

NUMBER = r'[-+−]?\d+(?:[.,٫]\d+)?'
QUANTITY = re.compile(r'(?<![\w.,٫])(' + NUMBER + r')\s*'
                      r'(kcal|calories|kilocalories|سعرة|سعرات|حريرة|g|grams?|غ|غرامات|غرام)\b')
ENERGY = {'kcal', 'calories', 'kilocalories', 'سعرة', 'سعرات', 'حريرة'}
SOURCE = re.compile(r'\busda\s+fdc\s+(\d+)\b')


def fold(text):
    return ''.join(str(unicodedata.decimal(c)) if c.isdecimal() else c
                   for c in normalize(text)).replace('٫', '.').replace('−', '-')


def numbers(text):
    return Counter(re.findall(NUMBER, fold(text)))


def contains(text, phrase):
    return re.search(r'(?<!\w)' + re.escape(fold(phrase)) + r'(?!\w)', text) is not None


def fields(text):
    result = {'energy': [], 'mass': [], 'reference': SOURCE.findall(text)}
    for value, unit in QUANTITY.findall(text):
        result['energy' if unit in ENERGY else 'mass'].append(value)
    return result


def raw_flags(row, reply):
    context = row['messages'][0]['content']
    main = re.findall(r'^(?:Main|المكوّن الرئيسي) = (.+)$', context, re.MULTILINE)
    evidence = re.findall(r'^(?:Raw main |الطاقة لكل ).+$', context, re.MULTILINE)
    if len(main) != 1 or len(evidence) != 1:
        raise ValueError('Missing or ambiguous food evidence')
    source = fields(fold(evidence[0]))
    if (source['mass'] != ['100'] or source['reference'] != [str(row['ref'])]
            or len(source['energy']) != 1 or source != fields(fold(row['answer']))):
        raise ValueError('Inconsistent nutrition evidence')
    given = fields(reply)
    flags = [k+'_mismatch' for k in source if given[k] != source[k]]
    if not contains(reply, main[0]):
        flags.append('food_missing')
    if not contains(reply, 'ني' if row['lang'] == 'ar' else 'raw'):
        flags.append('raw_missing')
    return flags


def flags_for(row, text):
    reply = fold(text)
    flags = []
    if row['topic'] == 'card_raw':
        flags.extend(raw_flags(row, reply))
    if row['topic'] == 'card_choice':
        if not contains(reply, row['selected']):
            flags.append('selected_missing')
        if contains(reply, row['other']):
            flags.append('other_mentioned')
    if numbers(text) - numbers(row['answer']):
        flags.append('unexpected_numbers')
    if numbers(row['answer']) - numbers(text):
        flags.append('missing_numbers')
    return flags
