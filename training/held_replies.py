"""Generate the same held conversations on completed independent candidates."""
import argparse
from pathlib import Path
import time

from answer_review import grade_cases
from boundaries import normalize
from experiment import digest, read, write
from focused_fit import Guard
from history_review import grouped
from incremental import reply
from posttrain import atomic, grade, load_course, summarize
from preference_probe import candidate
from repetition import summarize as repetitions
from review import verify_replies

SOURCES = ('held_replies.py', 'incremental.py', 'posttrain.py', 'preference_probe.py',
           'review.py', 'history_review.py', 'answer_fields.py', 'answer_review.py',
           'repetition.py', 'boundaries.py', 'decoder.py', 'experiment.py', 'focused_fit.py')


def prompt(row):
    return tuple((m['role'], normalize(m['content'])) for m in row['messages'])


def check_splits(training, test, blind):
    seen = {prompt(row) for row in training}
    for rows, labeled in ((test, True), (blind, False)):
        if not rows or {r['lang'] for r in rows} != {'ar', 'en'}:
            raise ValueError('Expected both languages')
        for row in rows:
            key = prompt(row)
            if not key or key[-1][0] != 'user' or key in seen:
                raise ValueError('Invalid or repeated conversation')
            if bool(row['answer']) != labeled:
                raise ValueError('Unexpected target')
            seen.add(key)


def assess(train, rows, answers, labeled):
    if len(rows) != len(answers):
        raise ValueError('Incomplete generation')
    for row, answer in zip(rows, answers, strict=True):
        if answer != grade(row, answer['reply'], answer['ended'], answer['budget']):
            raise ValueError('Inconsistent answer fields')
    scores = {}
    for lang in ('all', 'en', 'ar'):
        subset = [i for i, row in enumerate(rows) if lang in ('all', row['lang'])]
        selected = [answers[i] for i in subset]
        results = summarize(selected)
        verify_replies([rows[i] for i in subset], selected, results)
        if not labeled:
            for field in ('exact', 'comparisons', 'comparison_fields'):
                del results[field]
        scores[lang] = results
    report = dict(scores=scores, repetition=repetitions(rows, answers))
    if labeled:
        report.update(history=grouped(train, rows, answers), cards=grade_cases(rows, answers))
    return report


def review(course, run, vocab, out, trained_on=None):
    data, meta = load_course(course)
    original = trained_on or course
    fitted, prior = load_course(original)
    settings = read(run/'settings.json')
    if (settings['course'] != digest(original/'manifest.json') or
            meta['vocabulary'] != prior['vocabulary'] or meta['vocabulary'] != digest(vocab) or
            not read(run/'metrics.json').get('improved', True)):
        raise ValueError('Different course, vocabulary or no selected candidate')
    check_splits(fitted['train'] + fitted['validation'], data['test'], data['blind'])
    if out.exists():
        raise ValueError('Use a new evidence directory')
    guard = Guard(out)
    guard.wait()
    model, tok = candidate(run, vocab)
    out.mkdir(parents=True, exist_ok=False)
    evidence = dict(course=digest(course/'manifest.json'), trained_on=settings['course'],
                    run=digest(run/'hashes.json'), vocabulary=digest(vocab),
                    code={name: digest(Path(__file__).with_name(name)) for name in SOURCES})
    write(out/'inputs.json', evidence)
    reports = {}
    for split in ('test', 'blind'):
        path = out/(split+'.json')
        start = time.perf_counter()
        answers = []
        for row in data[split]:
            guard.wait()
            answers.append(grade(row, *reply(model, tok, row['messages'])))
            if len(answers) % 10 == 0:
                atomic(path, answers)
                print(split, len(answers), flush=True)
        atomic(path, answers)
        report = assess(fitted['train'], data[split], read(path), split == 'test')
        report.update(seconds=time.perf_counter()-start, replies=digest(path))
        reports[split] = report
        print(split, report['scores'], flush=True)
    write(out/'report.json', dict(inputs=digest(out/'inputs.json'), **reports))
    write(out/'hashes.json', {p.name: digest(p) for p in out.iterdir() if p.is_file()})


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'run', 'vocab', 'out'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--trained-on', type=Path)
    review(**vars(parser.parse_args()))
