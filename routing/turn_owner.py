"""Keep read-only recipe checks within the current user's context."""
import re

from routing.turn_scope import restrict as scope, variants as compare


_OTHER_OWNER = re.compile(
    r"\b(?:your|their|his|her|its owner's|someone|somebody|anyone|anybody|"
    r"theirs|yours|hers|friend|friends|family|partner|parent|guest|guests)\b"
)


def restrict(question, vote, vocabulary):
    if _OTHER_OWNER.search(question.lower().replace("’", "'")):
        return "other"
    return scope(question, vote, vocabulary)


def variants(question, semantic, lexical, vocabulary):
    results = compare(question, semantic, lexical, vocabulary)
    for tag in ("checked", "either", "both"):
        results[tag] = restrict(question, results[tag], vocabulary)
    return results
