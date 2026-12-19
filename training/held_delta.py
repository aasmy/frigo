"""Compare generated replies on identical held conversations."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from experiment import digest, read, write
from held_replies import SOURCES, assess, check_splits
from posttrain import load_course
from repetition import inspect
from review import check_files


def verified(course, trained_on, run, folder):
    check_files(folder)
    check_files(run)
    data, meta = load_course(course)
    fitted, _ = load_course(trained_on)
    check_splits(fitted['train']+fitted['validation'], data['test'], data['blind'])
    inputs = read(folder/'inputs.json')
    report = read(folder/'report.json')
    if (digest(run/'hashes.json') != inputs['run'] or
            inputs['trained_on'] != read(run/'settings.json')['course'] or
            inputs['trained_on'] != digest(trained_on/'manifest.json') or
            inputs['course'] != digest(course/'manifest.json') or
            inputs['vocabulary'] != meta['vocabulary'] or
            report['inputs'] != digest(folder/'inputs.json') or
            inputs['code'] != {n: digest(Path(__file__).with_name(n)) for n in SOURCES}):
        raise ValueError('Changed run, course or evaluator')
    answers = {}
    for split in ('test', 'blind'):
        path = folder/(split+'.json')
        if report[split]['replies'] != digest(path):
            raise ValueError('Changed answers')
        answers[split] = read(path)
        counts = assess(fitted['train'], data[split], answers[split], split == 'test')
        if counts != {k: v for k, v in report[split].items() if k not in ('replies', 'seconds')}:
            raise ValueError('Changed report')
    return answers


def compare(rows, previous, current, labeled):
    groups = defaultdict(Counter)
    changes = []
    for i, (row, old, new) in enumerate(zip(rows, previous, current, strict=True)):
        if bool(row['answer']) != labeled or old['budget'] != new['budget']:
            raise ValueError('Different target status or generation budget')
        before, after = set(inspect(row, old)), set(inspect(row, new))
        events = []
        for flag in ('loop', 'incomplete', 'empty', 'prompt_echo', 'earlier_reply'):
            if (flag in before) != (flag in after):
                events.append(flag+('_introduced' if flag in after else '_removed'))
        if labeled and old['exact'] != new['exact']:
            events.append('exact_gained' if new['exact'] else 'exact_lost')
        changed = old['reply'] != new['reply']
        for key in ('all', row['lang'], row['lang']+'-'+row['topic']):
            groups[key]['rows'] += 1
            groups[key]['text_changed'] += changed
            groups[key].update(events)
        if changed or events:
            changes.append(dict(index=i, lang=row['lang'], topic=row['topic'], events=events,
                                previous=old['reply'], current=new['reply']))
    return dict(groups=dict(groups), changes=changes)


def evaluate(args):
    if args.output.exists():
        raise ValueError('Use a new report path')
    inputs = [args.previous, args.current]
    if digest(inputs[0][1]/'hashes.json') == digest(inputs[1][1]/'hashes.json'):
        raise ValueError('Same candidate')
    first, second = [verified(args.course, *group) for group in inputs]
    data, _ = load_course(args.course)
    results = {s: compare(data[s], first[s], second[s], s == 'test') for s in ('test', 'blind')}
    write(args.output, dict(results, evidence=[digest(x[2]/'hashes.json') for x in inputs],
                            code=digest(Path(__file__))))
    for s, result in results.items():
        print(s, result['groups']['all'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('course', type=Path)
    parser.add_argument('output', type=Path)
    for name in ('--previous', '--current'):
        parser.add_argument(name, type=Path, nargs=3, required=True, metavar=('FIT', 'RUN', 'REPLIES'))
    evaluate(parser.parse_args())
