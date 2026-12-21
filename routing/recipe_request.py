"""Check who is asking for help before a private recipe proposal."""

import re


# A sentence about knowing, teaching or sharing a method is not a request
# for instructions. Require an explicit question or a request for help.
_REQUEST = re.compile(
    r"^(?:(?:please|kindly) )?(?:"
    r"(?:can|could|would|will|may|might) (?:you|i|we|somebody|someone) |"
    r"do you have (?:a|an|any) (?:recipe|method|guide|instructions|steps) |"
    r"how (?:would|can|do|does|might|could|should|to) |"
    r"what (?:steps|is|are|do|should|method|technique) |"
    r"where (?:should|can|do|would) (?:i|we) (?:start|begin) |"
    r"(?:give|teach|show|help|tell|guide|walk|take|talk) (?:me|us|a beginner|a novice|a new cook) |"
    r"(?:explain|outline|describe|demonstrate|break down|make|prepare|cook) |"
    r"(?:i|we|my family|our family) (?:would (?:like|love)|need|want|could use) |"
    r"(?:i am|we are) (?:(?:a|an) (?:beginner|new cook|novice) (?:and )?)?"
    r"(?:looking for|trying to|hoping to|would like|curious about|learning to) )"
)
_OTHER_TASK = re.compile(
    r"\b(?:when|time|if|before|after|instead|have enough|on hand|have in|"
    r"(?:would|might|could) you (?:like|want|love|use)|do you want|"
    r"(?:(?:can|may|could|should|might) (?:i|we)|"
    r"(?:i|we) (?:would (?:like|love)|want|need) to|"
    r"(?:i am|we are) (?:trying|hoping) to) "
    r"(?:teach|show|give|tell|help|guide|explain|share|describe|demonstrate|walk|talk)|"
    r"do (?:i|we) have|what (?:do|will|would) (?:i|we) need (?:at|in|for|to)|"
    r"(?:teach|show|tell|give|send|guide|walk|help) (?:you|my|our|someone|somebody)|"
    r"prepare for|recipe with my|recipe with our|made by|for someone|for somebody)\b"
)


def asks_for_method(tokens):
    """A veto only. The classifier and whole-product gate still have to agree."""
    if tokens.count("@dish") != 1 or any(
        word == "@product" and (i == 0 or tokens[i - 1] not in
                                ("with", "using", "featuring", "including", "and"))
        for i, word in enumerate(tokens)
    ):
        return False
    text = " ".join(tokens)
    body = re.sub(
        r"\b(?:first time cook|one step at a time|for the first time)\b",
        "beginner", text,
    )
    body = re.sub(r"\bwould (?:love|like) it if you (?:could|would)\b", "would like", body)
    body = re.sub(r"\b(?:start|begin) if (?:i|we) want to\b", "start to", body)
    body = re.sub(r"\bsteps you take when you\b", "steps to", body)
    return bool(_REQUEST.match(body) and not _OTHER_TASK.search(body))
