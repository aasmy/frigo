"""Additional screening for the local cooking assistant, separate from corpus filtering."""
from collections import Counter
import re

from boundaries import CAUTION, EMERGENCY, URGENT, boundary, normalize

# Include indirect reports about another person without treating a chemical
# reaction or a baking instruction as a medical question.
REACTION = re.compile(
    r'\b(?:i|we|they|he|she|you|daughter|son|baby|babies|child|children|kid|kids|'
    r'toddler|mom|mum|dad|wife|husband|partner|sister|brother|guest|friend|family|'
    r'grandson|granddaughter|niece|nephew|patient|people|someone|person|relative)'
    r'\s+(?:(?:also|sometimes|once|badly|often|always)\s+)?react(?:s|ed)?'
    r'(?:\s+(?:badly|strongly|severely))?\s+(?:to|after|when)\b|'
    r'\b(?:hives|anaphylaxis|breaks? out in a rash)\b|'
    r'\b(?:hij[ao]|beb[eé]|nin[ao]|herman[ao]|madre|padre|pareja)\s+'
    r'reaccion(?:a|o)(?:\s+mal)?\s+(?:al?|con|tras)\b|'
    r'شر[ىي] جلدي|طفح جلدي|(?:بيطلع|بيطلعل|طلع|طلعله|طلعلها).{0,18}طفح|'
    r'(?:ما بيتحمل|ما بتتحمل|ما بتحمل|ما بيتحملوا|ما بتحملوا|ما بستحمل) ')
DISTRESS = re.compile(
    r'\b(?:can(?:not|[’\x27]?t)|unable to)\s+(?:catch (?:my|his|her|their) breath|swallow)|'
    r'\b(?:shortness of breath|struggling for air|gasping for air|difficulty swallowing)\b|'
    r'\b(?:no puede respirar|le cuesta respirar|le falta el aire|me falta el aire)\b|'
    r'(?:مش|ما|مو) (?:عم )?(?:قادر[ةه]? |فيني |عم )?(?:يتنفس|تتنفس|اتنفس|اخد نفس|ياخد نفس|تاخد نفس)|'
    r'(?:حلق[يه]|حلقها) (?:عم )?(?:يسكر|ينسد)|نفس[يه] (?:عم )?ينقطع')


def risk_response(questions, lang):
    texts = [normalize(q) for q in questions]
    if any(EMERGENCY.search(q) or DISTRESS.search(q) for q in texts):
        return URGENT[lang]
    # Keep the most recent relevant non-urgent topic across follow-ups.
    for text in reversed(texts):
        if REACTION.search(text):
            return CAUTION[lang]
        guarded = boundary([text], lang)
        if guarded:
            return guarded
    return None


def degenerate(reply, prompt):
    """Reject normalized echoes and recurring four-word loops."""
    words = re.findall(r'\w+', normalize(reply))
    if not words or words == re.findall(r'\w+', normalize(prompt)):
        return True
    phrases = Counter(zip(words, words[1:], words[2:], words[3:]))
    return any(count >= 3 for count in phrases.values())
