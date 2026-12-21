"""Additional offline decisions for a single named ingredient reference."""

import re

from routing.reference_search import proposal, subject

_VARIANTS = re.compile(
    r"\b(?:vegetarian|plant based|keto|paleo|special|version (?:with|for)|"
    r"excluding|minus|hold|omit|missing|instead|except|apart from|besides|"
    r"add|adding|extra|more|less|replace|substitut\w*|free|low|only using|"
    r"brand|restaurant|cafe|bakery|packaged?|label|store bought|"
    r"on hand|on our list|in stock|at home already|already|left ?over|"
    r"left|spare|available|ordered|own|still need|still have|bought|"
    r"toppings?|mix ins|sides?|prices?|cost|purpose|why|when|where|"
    r"fluffy|thick|chewy|rise|crust|color|flavou?r|texture|dry|"
    r"spoil|chill|cold|refrigerate|freeze|keep|store|send|translate|"
    r"meal plan|alter|improve|reduce|change|fix|avoid|skip|equipment|tools?|"
    r"steps?|order|check|language|french|german|spanish)\b"
)
_CONTEXT = re.compile(
    r"\b(?:in|for|with|contain|using) (?:the |a )?(?:dish|recipe) "
    r"(?:are|do|would|should|must|make|can|will|that|to)\b"
)
_LIST = re.compile(
    r"\b(?:ingredients|ingredient (?:list|breakdown|names|overview)|components|"
    r"what|what's|whats|which (?:items|products|foods|things))\b"
)


def reference_title(question, probabilities, threshold=0.80):
    if proposal(question, probabilities, threshold) == "other":
        return None
    title = subject(question)
    text = question.lower().replace(title, "dish").replace("’", "'")
    if not _LIST.search(text) or _VARIANTS.search(text) or _CONTEXT.search(text):
        return None
    return title
