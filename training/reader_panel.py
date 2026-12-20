"""Freeze private, previously unseen wording on the same reserved measurements."""
import argparse
from collections import Counter
from pathlib import Path
import re

from experiment import digest, read, write
from field_selector import UNKNOWN, verified
from selector_review import ALIASES


def rewrite(template, question, ar):
    tag, = re.findall(r'(?<!\w)([ABأب])(?!\w)', question)
    name, = [label for label in ALIASES if label in question]
    tags = ('AB', 'أب')[ar]
    other = tags[1-tags.index(tag)]
    second = ('fat', 'دهون')[ar]
    if name == second:
        second = ('protein', 'بروتين')[ar]
    return template.format(name=name, tag=tag, other=other, second=second, alias=ALIASES[name])


def panel(templates, inputs):
    names, examples = set(), []
    existing = {row[0].casefold() for row in inputs[0]}
    for rule in templates:
        name, action = rule['name'], rule['action']
        if (not name or name in names or action not in ('read', 'alternate', 'decline')):
            raise ValueError('Ambiguous rule')
        names.add(name)
        for lang in ('en', 'ar'):
            template = rule[lang]
            if action != 'decline':
                field = '{name}' if action == 'read' else '{alias}'
                if template.count(field) != 1 or template.count('{tag}') != 1:
                    raise ValueError('Missing field or row reference')
        for i, (item, gold, target) in enumerate(zip(*inputs, strict=True)):
            question, ar, _ = item
            text = rewrite(rule[('en', 'ar')[ar]], question, ar)
            if not text.strip() or text.casefold() in existing:
                raise ValueError('Empty or original question')
            if action == 'decline':
                target, gold = 4, UNKNOWN[ar]
            examples.append(dict(index=i, group=name, question=text, target=target, answer=gold))
    if not examples or len({(r['index'], r['question']) for r in examples}) != len(examples):
        raise ValueError('Empty or duplicate panel')
    return examples


def seal(folder, audit, source, out):
    if out.exists():
        raise ValueError('Use a new directory')
    rows = panel(read(source), verified(folder, audit, 'reserved'))
    out.mkdir(parents=True, exist_ok=False)
    write(out/'questions.json', rows)
    write(out/'manifest.json', dict(source=digest(source), audit=digest(audit),
          original=digest(folder/'reserved.json'), questions=digest(out/'questions.json'),
          groups=dict(Counter(r['group'] for r in rows)), code={name: digest(Path(__file__).with_name(name))
          for name in ('reader_panel.py', 'selector_review.py', 'field_selector.py')}))
    print(len(rows), sum(r['target'] == 4 for r in rows), digest(out/'manifest.json'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'audit', 'source', 'out'):
        parser.add_argument(name, type=Path)
    seal(**vars(parser.parse_args()))
