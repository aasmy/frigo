"""Score each fixed completion under both histories on a verified CPU candidate."""
import argparse
from collections import defaultdict
import math
from pathlib import Path

from experiment import digest, read, write
from history_review import grouped
from review import check_files


def candidate(run, vocabulary):
    import torch
    from decoder import LanguageModel, Shape
    from safetensors.torch import load_file
    from tokenizers import Tokenizer

    torch.set_num_threads(2)
    check_files(run)
    settings = read(run/'settings.json')
    if (settings['track'] != 'own' or not read(run/'metrics.json')['finished']
            or settings['base']['tokenizer.json'] != digest(vocabulary)):
        raise ValueError('Wrong candidate or vocabulary')
    for name in ('decoder.py', 'posttrain.py'):
        if digest(run/name) != digest(Path(__file__).with_name(name)):
            raise ValueError('Different implementation')
    model = LanguageModel(Shape())
    model.load_state_dict(load_file(str(run/'candidate.safetensors'), device='cpu'))
    return model.eval(), Tokenizer.from_file(str(vocabulary))


def measures(left, right):
    # Compare each answer against itself across contexts as well as against
    # the competing answer in the same context.
    if not all(math.isfinite(x) and x >= 0 for x in (*left, *right)):
        raise ValueError('Invalid loss')
    a, b = left
    c, d = right
    return dict(correct=int(a < b)+int(d < c), both=a < b and d < c,
                both_improved=a < c and d < b, mean_gain=((c-a)+(b-d))/2)


def probe(rows, measure):
    # Check the paired histories independently of the likelihood calculation.
    grouped([], rows, [dict(lang=r['lang'], topic=r['topic'], reply=r['answer'], ended=True)
                       for r in rows])
    pairs = defaultdict(list)
    for row in rows:
        pairs[row['lang'], row['dish']].append(row)
    result = []
    for (lang, dish), pair in pairs.items():
        losses = [[measure(dict(r, answer=choice['answer'])) for choice in pair] for r in pair]
        result.append(dict(lang=lang, dish=dish, losses=losses, **measures(*losses)))
    summary = {}
    for lang in ('en', 'ar'):
        data = [r for r in result if r['lang'] == lang]
        if not data:
            raise ValueError('No pairs for '+lang)
        summary[lang] = dict(pairs=len(data), correct=sum(r['correct'] for r in data),
            both=sum(r['both'] for r in data), both_improved=sum(r['both_improved'] for r in data),
            mean_gain=sum(r['mean_gain'] for r in data)/len(data))
    return dict(details=result, summary=summary)


def run(course, folder, vocab, out):
    import torch
    from posttrain import encode_turn, load_course, loss_on

    if out.exists():
        raise ValueError('Use a new report path')
    data, manifest = load_course(course)
    if manifest['vocabulary'] != digest(vocab):
        raise ValueError('Course vocabulary mismatch')
    rows = [r for r in data['test'] if r['topic'] == 'recall']
    model, tok = candidate(folder, vocab)

    @torch.inference_mode()
    def measure(row):
        return loss_on(model, [encode_turn(tok, row, True)], 0, True, device='cpu').item()

    metrics = probe(rows, measure)
    write(out, dict(metrics, implementation=digest(Path(__file__)),
                    course=digest(course/'manifest.json'), candidate=digest(folder/'hashes.json')))
    print(metrics['summary'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'folder', 'vocab', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    run(args.course, args.folder, args.vocab, args.out)
