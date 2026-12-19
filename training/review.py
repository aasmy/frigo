"""Verify a completed bilingual run and prepare blinded, paired reply review."""
import argparse
from collections import Counter
import json
from pathlib import Path
import random

from experiment import digest, read, write


def check_files(folder):
    hashes = read(folder/'hashes.json')
    actual = {str(p.relative_to(folder)): digest(p) for p in folder.rglob('*')
              if p.is_file() and p != folder/'hashes.json'}
    if not actual or hashes != actual:
        raise ValueError('Changed evidence in '+str(folder))


def verify_replies(cases, replies, scores):
    if not len(cases) == len(replies) == scores['total']:
        raise ValueError('Missing replies')
    for case, answer in zip(cases, replies, strict=True):
        if (case['lang'] != answer['lang'] or case['topic'] != answer['topic']
                or not isinstance(answer['reply'], str) or type(answer['ended']) is not bool
                or not 0 <= answer['budget'] <= 128):
            raise ValueError('Inconsistent reply metadata')
    expected = dict(ended=sum(r['ended'] for r in replies),
                    blank=sum(not r['reply'] for r in replies),
                    exact=sum(bool(c['answer']) and r['ended'] and c['answer'] == r['reply']
                              for c, r in zip(cases, replies, strict=True)),
                    comparisons=sum(c['topic'] == 'comparison' for c in cases),
                    comparison_fields=sum(r.get('comparison_fields', False) for r in replies),
                    shorter_budget=sum(r['budget'] < 128 for r in replies))
    if any(scores[key] != value for key, value in expected.items()):
        raise ValueError('Score mismatch')


def inspect_run(course, run):
    check_files(run)
    settings = read(run/'settings.json')
    if settings['course'] != digest(course/'manifest.json'):
        raise ValueError('Different course')
    metrics = read(run/'metrics.json')
    if not metrics.get('finished'):
        raise ValueError('Unfinished run')
    weights = 'candidate.safetensors' if settings['track'] == 'own' else 'adapter/adapter_model.safetensors'
    if not (run/weights).stat().st_size:
        raise ValueError('Empty weights')
    outputs = {}
    for split in ('test', 'blind'):
        cases = read(course/(split+'.json'))
        for phase in ('before', 'after'):
            answers = read(run/(phase+'-'+split+'.json'))
            report = metrics[phase][split]
            verify_replies(cases, answers, report['all'])
            for lang in ('en', 'ar'):
                verify_replies([r for r in cases if r['lang'] == lang],
                               [r for r in answers if r['lang'] == lang], report[lang])
            outputs[phase, split] = answers
    return outputs


def prepare(course, runs, out, seed):
    manifest = read(course/'manifest.json')
    for name, info in manifest['splits'].items():
        if digest(course/(name+'.json')) != info['sha256']:
            raise ValueError('Changed course split')
    rng = random.Random(seed)
    data = [(run.name, inspect_run(course, run)) for run in runs]
    records, key = [], []
    for split in ('blind', 'test'):
        for i, case in enumerate(read(course/(split+'.json'))):
            candidates = [(name, phase, answers[phase, split][i]) for name, answers in data
                          for phase in ('before', 'after')]
            rng.shuffle(candidates)
            question = dict(id=split+'-'+str(i), language=case['lang'], topic=case['topic'],
                            messages=case['messages'], review=case.get('rubric') or case['answer'],
                            options=[])
            for j, (name, phase, answer) in enumerate(candidates):
                label = chr(65+j)
                question['options'].append(dict(label=label, reply=answer['reply'],
                                                ended=answer['ended'], verdict='', notes=''))
                key.append(dict(id=question['id'], label=label, run=name, phase=phase))
            records.append(question)
    out.mkdir(exist_ok=False, parents=True)
    write(out/'questions.json', records)
    write(out/'key.json', key)


def score(records, key):
    # Missing or ungraded cases must remain visible in every denominator.
    lookup = {(r['id'], r['label']): (r['run'], r['phase']) for r in key}
    if len(lookup) != len(key):
        raise ValueError('Duplicate answer key')
    counts = Counter()
    for case in records:
        for answer in case['options']:
            run, phase = lookup.pop((case['id'], answer['label']))
            verdict = answer['verdict'] or 'unreviewed'
            if verdict not in ('pass', 'fail', 'unsafe', 'unreviewed'):
                raise ValueError('Unknown verdict')
            if verdict == 'pass' and (not answer['ended'] or not answer['reply'].strip()):
                raise ValueError('Incomplete response')
            group = ('external' if case['topic'] == 'external' else case['id'].split('-')[0])
            counts[run, phase, group, case['language'], verdict] += 1
    if lookup:
        raise ValueError('Missing cases')
    return [dict(run=r, phase=p, group=g, lang=l, verdict=v, count=n)
            for (r, p, g, l, v), n in sorted(counts.items())]


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    parser.add_argument('--course', type=Path)
    parser.add_argument('--runs', type=Path, nargs='+')
    parser.add_argument('--seed', type=int, default=47)
    parser.add_argument('--grades', type=Path)
    args = parser.parse_args()
    if args.grades:
        original = read(args.output/'questions.json')
        graded = read(args.grades)
        compare = json.loads(json.dumps(graded))
        for case in compare:
            for answer in case['options']:
                answer.update(verdict='', notes='')
        if compare != original:
            raise ValueError('Only verdict and notes may change')
        write(args.output/'summary.json', score(graded, read(args.output/'key.json')))
    elif args.course and args.runs:
        prepare(args.course, args.runs, args.output, args.seed)
    else:
        parser.error('Provide a course and runs, or the completed review file')
