"""Compare frozen readers on alternate phrasing with identical prompt contexts."""
import argparse
from pathlib import Path

import torch
from safetensors.torch import load_file
from tokenizers import Tokenizer

from answer_fields import fold
from answer_spans import prepare
from decoder import LanguageModel, Shape
from experiment import digest, read, write
from focused_fit import Guard
from linked_fit import LinkedHead, code, link_inputs, predict
from posttrain import load_course
from revision_check import cases, verify
from span_fit import extract, predict as control_predict
from span_review import panel, restore, score


def linked(folder, signature, reference):
    report = folder/'report.json'
    if digest(report) != signature:
        raise ValueError('Unrecognized run')
    info = read(report)
    cfg = read(folder/'settings.json')
    weights = folder/'linked.safetensors'
    if (digest(folder/'settings.json') != info['settings'] or cfg['code'] != code()
            or digest(weights) != info['weights'] or cfg['reference'] != reference):
        raise ValueError('Different reader')
    head = LinkedHead()
    head.load_state_dict(load_file(str(weights)))
    return head.eval()


def panels(args, data):
    course = digest(args.course/'manifest.json')
    earlier = [row for split in data.values() for row in split]
    regression = list(cases())
    verify(regression, data.values())
    groups = {'regression': regression}
    earlier.extend(regression)
    for source, directory, signature in args.panel:
        if signature in groups:
            raise ValueError('Duplicate panel')
        rows = panel(Path(source), Path(directory), signature, course,
                     args.own/'tokenizer.json', earlier)
        groups[signature] = rows
        earlier.extend(rows)
    return groups


def run(args):
    if args.output.exists():
        raise ValueError('Use a new report')
    torch.set_num_threads(1)
    guard = Guard(args.output.parent)
    guard.wait()
    data, _ = load_course(args.course)
    groups = panels(args, data)
    (_, control), held = restore(args, digest(args.course/'manifest.json'))
    head = linked(args.linked, args.signature, args.report)
    seen = {fold(r['answer']) for r in data['train']
            if r.get('source') == 'notebook' and r['record'] not in held}
    tok = Tokenizer.from_file(str(args.own/'tokenizer.json'))
    with torch.device('meta'):
        model = LanguageModel(Shape()).eval().requires_grad_(False)
    model.load_state_dict(load_file(str(args.own/'best.safetensors')), assign=True)
    results = {}
    for name, rows in groups.items():
        items = [dict(r, record=r.get('pair', r.get('kitchen'))) for r in rows]
        examples = list(prepare(items, tok))
        features = []
        for start in range(0, len(rows), 6):
            guard.wait()
            features.extend(extract(model, examples[start:start+6]))
        ids = list(range(len(rows)))
        trials = {}
        for key, answers in (
            ('context', control_predict(control, examples, features, ids, 1)),
            ('linked', predict(head, examples, features, link_inputs(examples), ids)),
        ):
            stats = score(rows, examples, answers, seen)
            print(name[:10], key, stats['all'])
            trials[key] = dict(answers=answers, stats=stats)
        results[name] = trials
    write(args.output, dict(reference=args.report, linked=args.signature, results=results,
                            code={n: digest(Path(__file__).with_name(n)) for n in
                                  ('linked_review.py', 'revision_check.py', 'seal_turns.py',
                                   'answer_fields.py')}))
    print(digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'own', 'audit', 'run', 'linked', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--report', required=True)
    parser.add_argument('--signature', required=True)
    parser.add_argument('--panel', nargs=3, action='append', required=True)
    run(parser.parse_args())
