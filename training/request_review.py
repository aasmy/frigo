"""Measure selection quality before and after independent source authorization."""
import argparse
from pathlib import Path

from safetensors.torch import load_file
import torch

from experiment import digest, read, write
from field_selector import verified
from focused_fit import Guard
from measurement_audit import database
from reader_compare import inspect, overlap
from reader_panel import panel
from request_fit import FILES, Request, infer
from source_check import authorize


def restore(run, signature, audit):
    if digest(run/'report.json') != signature:
        raise ValueError('Unrecognized training report')
    report = read(run/'report.json')
    if (digest(run/'settings.json') != report['settings'] or
            digest(run/'weights.safetensors') != report['weights']):
        raise ValueError('Changed weights or settings')
    settings = read(run/'settings.json')
    if (settings['audit'] != digest(audit) or settings['requests'] != digest(run/'requests.json')
            or settings['code'] != {k: digest(Path(__file__).with_name(k)) for k in FILES}):
        raise ValueError('Changed supervision or implementation')
    model = Request(len(settings['vocab'])+2)
    model.load_state_dict(load_file(str(run/'weights.safetensors')))
    return model.eval(), settings['vocab']


def materialize(folder, audit, source, held, signature, originals):
    if digest(held/'manifest.json') != signature:
        raise ValueError('Panel signature mismatch')
    info = read(held/'manifest.json')
    if (digest(source) != info['source'] or digest(audit) != info['audit']
            or digest(folder/'reserved.json') != info['original']
            or digest(held/'questions.json') != info['questions']
            or any(Path(n).name != n or digest(Path(__file__).with_name(n)) != v
                   for n, v in info['code'].items())):
        raise ValueError('Changed panel inputs')
    questions = panel(read(source), originals)
    if questions != read(held/'questions.json'):
        raise ValueError('Changed cases')
    return questions


def check(rows, originals, questions, model, vocab, names, facts):
    items = [(r['question'], *originals[r['index']][1:]) for r in questions]
    choices = infer(model, items, vocab)
    approved = []
    for r, item, chosen in zip(questions, items, choices, strict=True):
        context, user = rows[r['index']]['messages']
        messages = [context, dict(user, content=item[0])]
        value = authorize(messages, chosen, names, facts)
        if value is not None and (chosen == 4 or value != item[2][chosen][2]):
            raise ValueError('Unexpected rendering')
        approved.append(4 if value is None else chosen)
    return {k: dict(counts=inspect(questions, originals, indices), choices=indices)
            for k, indices in [('raw', choices), ('checked', approved)]}


def evaluate(archive, folder, audit, source, held, run, output, signature, report):
    if output.exists():
        raise ValueError('Use a new report')
    torch.set_num_threads(1)
    guard = Guard(output.parent)
    guard.wait()
    model, vocab = restore(run, report, audit)
    original = verified(folder, audit, 'reserved')
    questions = materialize(folder, audit, source, held, signature, original)
    overlap(read(run/'requests.json'), questions)
    baseline = [dict(index=i, group='original', question=item[0], target=t, answer=a)
                for i, (item, a, t) in enumerate(zip(*original, strict=True))]
    names, facts = database(archive)
    rows = read(folder/'reserved.json')
    results = {}
    for label, cases in [('original', baseline), ('panel', questions)]:
        guard.wait()
        results[label] = check(rows, original[0], cases, model, vocab, names, facts)
        for kind, values in results[label].items():
            print(label, kind, values['counts']['all'])
    files = ('request_review.py', 'reader_compare.py', 'source_check.py', 'measurement_cards.py')
    write(output, dict(manifest=signature, report=report, archive=digest(archive), results=results,
                       code={k: digest(Path(__file__).with_name(k)) for k in files}))
    print(digest(output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('archive', 'folder', 'audit', 'source', 'held', 'run', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    parser.add_argument('--report', required=True)
    evaluate(**vars(parser.parse_args()))
