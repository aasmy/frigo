"""Reject unverified numeric selections before rendering a measurement."""
import argparse
from collections import Counter
from decimal import Decimal
from functools import lru_cache
from pathlib import Path

import torch

from experiment import digest, write
from field_selector import encode, parse, predict, verified
from focused_fit import Guard
from measurement_audit import FIELDS, database
from measurement_cards import request
from selector_review import frozen, variant


@lru_cache(maxsize=2)
def intents(ar):
    # Accept only a complete supported request. Substring matches can reverse
    # the meaning of exclusions, corrections and multiple-food comparisons.
    allowed = {}
    for tag in ('AB', 'أب')[ar]:
        for name, nutrient in FIELDS[ar].items():
            forms = [request(ar, tag, nutrient, i) for i in range(4)]
            if ar:
                forms.extend((f'قديش {name} بـ {tag}؟', f'كم {name} في {tag}؟'))
            else:
                forms.extend((f'{tag}, how much {name}?', f'How much {name} for {tag}?'))
            for form in forms:
                key = form.casefold()
                if key in allowed:
                    raise ValueError('Ambiguous request grammar')
                allowed[key] = tag, nutrient
    return allowed


def checked(item, index, names, facts):
    question, ar, slots = item
    if type(index) is not int or not 0 <= index < 4 or len(slots) != 4:
        return None
    intent = intents(ar).get(' '.join(question.split()).casefold())
    if intent is None:
        return None
    tag, label, text = slots[index]
    if (tag, FIELDS[ar].get(label)) != intent:
        return None
    value, unit, source, number = text.split()
    if (unit != ('g', 'غ')[ar] or source != 'FDC' or int(number) not in names
            or facts.get((int(number), intent[1])) != Decimal(value)):
        return None
    return text


def authorize(messages, index, names, facts):
    try:
        item = parse(messages)
        # A correct quantity attached to another food title is still wrong.
        for line in messages[0]['content'].splitlines()[2:]:
            _, title, source, _, _ = line.split(' | ')
            if title != names[int(source[4:])][0]:
                return None
        return checked(item, index, names, facts)
    except (KeyError, ValueError, TypeError, AttributeError):
        return None


def check_panel(archive, folder, audit, run, signature, output):
    if output.exists():
        raise ValueError('Use a new report')
    from experiment import read
    torch.set_num_threads(1)
    guard = Guard(output.parent)
    guard.wait()
    model, vocab = frozen(run, signature, audit)
    names, facts = database(archive)
    original = list(zip(*verified(folder, audit, 'reserved'), strict=True))
    rows = read(folder/'reserved.json')
    results = {}
    for kind in ('original', 'short', 'alias', 'ambiguous', 'unsupported'):
        guard.wait()
        trials = [variant(*r, kind) for r in original]
        choices = predict(model, encode([r[0] for r in trials], vocab))
        counts = Counter()
        for row, (data, gold, target), chosen in zip(rows, trials, choices, strict=True):
            context, user = row['messages']
            messages = [context, dict(user, content=data[0])]
            value = authorize(messages, chosen, names, facts)
            counts['rows'] += 1
            counts['shown'] += value is not None
            counts['withheld_available'] += value is None and target != 4
            counts['wrong_shown'] += value is not None and (value != gold or target != chosen)
            counts['blocked_selection'] += chosen != 4 and value is None
            for slot in range(4):
                if slot != target and authorize(messages, slot, names, facts) is not None:
                    raise ValueError('Wrong selection accepted')
        results[kind] = dict(counts)
    write(output, dict(weights_report=signature, audit=digest(audit), results=results,
          code={k: digest(Path(__file__).with_name(k)) for k in
                ('source_check.py', 'field_selector.py', 'measurement_cards.py', 'selector_review.py')}))
    print(results)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('archive', 'folder', 'audit', 'run', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    check_panel(**vars(parser.parse_args()))
