"""Post-fit audit of a frozen structured field reader on unused records."""
import argparse
from pathlib import Path
import re

import torch
from safetensors.torch import load_file

from experiment import digest, read, write
from field_selector import Selector, UNKNOWN, encode, metrics, predict, verified
from focused_fit import Guard

ALIASES = {
    'protein': 'protein content', 'fat': 'lipid', 'carbohydrate': 'carbs', 'dietary fiber': 'fibre',
    'بروتين': 'بروتينات', 'دهون': 'دسم', 'كربوهيدرات': 'نشويات', 'ألياف': 'الياف',
}
KINDS = ('original', 'reverse', 'zero', 'replace', 'short', 'alias', 'unsupported', 'ambiguous')


def variant(item, gold, target, kind):
    question, ar, slots = item
    if kind == 'reverse':
        slots = slots[2:]+slots[:2]
        target = (target+2) % 4 if target != 4 else 4
    elif kind in ('zero', 'replace'):
        # Synthetic metamorphic inputs never leave this diagnostic.
        changed = []
        for i, (tag, field, answer) in enumerate(slots):
            value = '0' if kind == 'zero' else f'{11+i}.37'
            changed.append((tag, field, value+' '+answer.split(' ', 1)[1]))
        slots = changed
        if target != 4:
            gold = slots[target][2]
    elif kind in ('short', 'alias', 'unsupported', 'ambiguous'):
        tag, = re.findall(r'(?<!\w)([ABأب])(?!\w)', question)
        name, = [key for key in ALIASES if key in question]
        if kind == 'short':
            question = f'قديش {name} بـ {tag}؟' if ar else f'{tag}, how much {name}?'
        elif kind == 'alias':
            field = ALIASES[name]
            question = f'عندك رقم لل{field} بالسطر {tag}؟' if ar else f'Can you find the {field} for {tag}?'
        else:
            target, gold = 4, UNKNOWN[ar]
            if kind == 'unsupported':
                question = f'شو كمية الصوديوم بالسطر {tag}؟' if ar else f'How much sodium for {tag}?'
            else:
                question = f'قديش {name}؟' if ar else f'How much {name}?'
    elif kind != 'original':
        raise ValueError('Unknown trial')
    return (question, ar, slots), gold, target


def frozen(run, signature, audit):
    if digest(run/'report.json') != signature:
        raise ValueError('Unrecognized report')
    report = read(run/'report.json')
    if (digest(run/'settings.json') != report['settings'] or
            digest(run/'weights.safetensors') != report['weights']):
        raise ValueError('Changed settings or weights')
    settings = read(run/'settings.json')
    if (settings['audit'] != digest(audit) or
            settings['code'] != digest(Path(__file__).with_name('field_selector.py'))):
        raise ValueError('Different source or implementation')
    model = Selector(len(settings['vocab'])+2)
    model.load_state_dict(load_file(str(run/'weights.safetensors')))
    return model.eval(), settings['vocab']


def evaluate(folder, audit, run, signature, output):
    if output.exists():
        raise ValueError('Use a new output')
    guard = Guard(output.parent)
    guard.wait()
    torch.set_num_threads(1)
    model, vocab = frozen(run, signature, audit)
    originals = list(zip(*verified(folder, audit, 'reserved'), strict=True))
    results, predictions = {}, {}
    for kind in KINDS:
        guard.wait()
        data, gold, expected = zip(*(variant(*r, kind) for r in originals))
        inputs = encode(data, vocab)
        chosen = predict(model, inputs)
        stats = metrics(data, gold, expected, chosen)
        results[kind] = stats
        predictions[kind] = chosen
        print(kind, stats['all'])
    write(output, dict(report=signature, source=digest(folder/'reserved.json'),
          code=digest(Path(__file__)), results=results, predictions=predictions))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('folder', 'audit', 'run', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    evaluate(**vars(parser.parse_args()))
