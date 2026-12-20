"""Evaluate a completed decoder on the exact reserved measurement prompts."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import re

from answer_fields import fold, numbers
from experiment import digest, read, write
from focused_fit import Guard
from incremental import reply
from posttrain import atomic, grade, load_course
from preference_probe import candidate
from repetition import inspect


def score(rows, answers):
    groups = defaultdict(Counter)
    for row, out in zip(rows, answers, strict=True):
        flags = inspect(row, out)
        if out['budget'] != 128 or type(out['ended']) is not bool:
            raise ValueError('Different generation settings')
        text = fold(out['reply']).rstrip('.,؟!?،').strip()
        expected = fold(row['answer'])
        for key in ('all', row['lang']):
            group = groups[key]
            group['total'] += 1
            group.update(flags)
            exact = out['ended'] and text == expected
            group['strict'] += exact
            if row['hidden']:
                group['missing'] += 1
                group['abstained'] += exact
                group['digits_when_missing'] += bool(numbers(text))
            else:
                group['sourced'] += exact
                group['completed_with_id'] += bool(out['ended'] and re.search(
                    r'\bfdc\s*'+str(row['record'])+r'\b', text))
                group['distractor'] += str(row['other']) in text
    return dict(groups)


def run(folder, audit, course, run, vocab, output):
    if output.exists():
        raise ValueError('Use a new output directory')
    guard = Guard(output)
    guard.wait()
    report = read(audit)
    source = read(folder/'manifest.json')
    fitted = digest(course/'manifest.json')
    data, meta = load_course(course)
    if (report['manifest'] != digest(folder/'manifest.json') or
            report['code'] != digest(Path(__file__).with_name('measurement_audit.py')) or
            fitted not in source['exclusions'] or
            digest(folder/'reserved.json') != source['splits']['reserved']['sha256'] or
            digest(vocab) != report['vocab'] or digest(vocab) != meta['vocabulary'] or
            read(run/'settings.json')['course'] != fitted or
            not read(run/'metrics.json').get('improved', True)):
        raise ValueError('Inconsistent evidence or run')
    rows = read(folder/'reserved.json')
    ids = {r[k] for r in rows for k in ('record', 'other')}
    used = {int(v) for r in data['train'] for s in [r['answer'], *[m['content'] for m in r['messages']]]
            for v in re.findall(r'(?<!\d)\d{6}(?!\d)', s)}
    if ids & used or len(rows) != report['stats']['reserved']['rows']:
        raise ValueError('Overlapping records or incomplete cases')
    model, tok = candidate(run, vocab)
    output.mkdir(parents=True, exist_ok=False)
    config = dict(audit=digest(audit), run=digest(run/'hashes.json'), vocabulary=digest(vocab),
                  course=fitted, source=digest(folder/'reserved.json'),
                  code={n: digest(Path(__file__).with_name(n)) for n in
                        ('measurement_replies.py', 'incremental.py', 'posttrain.py',
                         'preference_probe.py', 'repetition.py', 'answer_fields.py')})
    write(output/'inputs.json', config)
    answers = []
    for row in rows:
        guard.wait()
        answers.append(grade(row, *reply(model, tok, row['messages'])))
        if len(answers) % 20 == 0:
            atomic(output/'answers.json', answers)
            print(len(answers))
    atomic(output/'answers.json', answers)
    result = score(rows, answers)
    write(output/'report.json', dict(inputs=digest(output/'inputs.json'),
          answers=digest(output/'answers.json'), results=result))
    print(result)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'audit', 'course', 'run', 'vocab', 'output'):
        parser.add_argument(name, type=Path)
    run(**vars(parser.parse_args()))
