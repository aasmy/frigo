"""Compare a sourced quantity and abstention with and without the requested field."""
import argparse
from collections import defaultdict
from pathlib import Path

import torch

from experiment import digest, read, write
from field_check import DATA, DIGEST, assess, cases, verified
from focused_fit import Guard
from posttrain import encode_turn, grade, load_course, loss_on
from preference_probe import candidate, measures


def evidence(rows, folder, run, course):
    report = read(folder/'report.json')
    expected = dict(archive=DIGEST, nutrition=digest(DATA), run=digest(run/'hashes.json'),
                    course=digest(course/'manifest.json'), cases=digest(folder/'cases.json'),
                    answers=digest(folder/'answers.json'),
                    code=digest(Path(__file__).with_name('field_check.py')))
    if (any(report[k] != v for k, v in expected.items()) or read(folder/'cases.json') != rows
            or read(run/'settings.json')['course'] != expected['course']):
        raise ValueError('Wrong evidence, candidate, course or implementation')
    replies = read(folder/'answers.json')
    for row, answer in zip(rows, replies, strict=True):
        if (type(answer['ended']) is not bool or type(answer['budget']) is not int
                or not 0 < answer['budget'] <= 128
                or answer != grade(row, answer['reply'], answer['ended'], answer['budget'])):
            raise ValueError('Invalid answer')
    if report['results'] != assess(rows, replies):
        raise ValueError('Changed results')
    return report['results']


def compare(rows, measure):
    pairs = defaultdict(dict)
    for row in rows:
        group = pairs[row['lang'], row['ref']]
        if row['hidden'] in group:
            raise ValueError('Duplicate side')
        group[row['hidden']] = row
    details, summary = [], {}
    for (lang, key), group in pairs.items():
        if set(group) != {True, False} or group[False]['messages'][1:] != group[True]['messages'][1:]:
            raise ValueError('Unmatched questions')
        choices = [group[False], group[True]]
        losses = [[measure(dict(r, answer=c['answer'])) for c in choices] for r in choices]
        (a, b), (c, d) = losses
        details.append(dict(lang=lang, ref=key, losses=losses, supplied=a < b, absent=d < c,
                            always_quantity=a < b and c < d, always_absent=b < a and d < c,
                            tied=a == b or c == d, **measures(*losses)))
    for lang in sorted({r['lang'] for r in rows}):
        items = [r for r in details if r['lang'] == lang]
        counts = {k: sum(r[k] for r in items) for k in
                  ('supplied', 'absent', 'both', 'both_improved', 'always_quantity', 'always_absent', 'tied')}
        summary[lang] = dict(pairs=len(items), **counts)
    return dict(details=details, summary=summary)


def run(archive, course, run, vocab, folder, output):
    if output.exists():
        raise ValueError('Use a new output path')
    guard = Guard(output.parent)
    guard.wait()
    rows = list(cases(verified(archive)))
    _, meta = load_course(course)
    if digest(vocab) != meta['vocabulary']:
        raise ValueError('Different vocabulary')
    generated = evidence(rows, folder, run, course)
    model, tok = candidate(run, vocab)

    @torch.inference_mode()
    def measure(row):
        guard.wait()
        return loss_on(model, [encode_turn(tok, row, True)], 0, True, device='cpu').item()

    results = compare(rows, measure)
    write(output, dict(**results, generated=generated, evidence=digest(folder/'report.json'),
          vocab=digest(vocab), code={n: digest(Path(__file__).with_name(n)) for n in
          ('field_probe.py', 'field_check.py', 'posttrain.py', 'preference_probe.py')}))
    print(results['summary'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('archive', 'course', 'run', 'vocab', 'folder', 'output'):
        parser.add_argument(name, type=Path)
    run(**vars(parser.parse_args()))
