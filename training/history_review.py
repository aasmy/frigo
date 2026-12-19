"""Check controlled memory pairs and distinguish familiar targets."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from answer_fields import contains, fold
from boundaries import normalize
from experiment import digest, read, write
from review import check_files, inspect_run


def grouped(train, rows, replies):
    prior = {(r['lang'], normalize(r['answer'])) for r in train}
    results, pairs = defaultdict(Counter), defaultdict(list)
    for row, reply in zip(rows, replies, strict=True):
        lang = row['lang']
        if row['topic'] != reply['topic'] or lang != reply['lang'] or not row['answer']:
            raise ValueError('Wrong row or missing reference')
        group = 'familiar' if (lang, normalize(row['answer'])) in prior else 'unseen'
        text = reply['reply'].strip()
        done = reply['ended'] is True and bool(text)
        exact = done and text == row['answer']
        counts = results[lang+'-'+group]
        counts['rows'] += 1
        counts['complete'] += done
        counts['exact'] += exact
        if row['topic'] == 'recall':
            picked = (done and contains(fold(text), row['selected'])
                      and not contains(fold(text), row['other']))
            pairs[lang, row['dish']].append((row, normalize(text), picked, exact))
    contrasts = defaultdict(Counter)
    for (lang, dish), pair in pairs.items():
        if len(pair) != 2:
            raise ValueError('Incomplete history pair')
        (a, ta, pa, ea), (b, tb, pb, eb) = pair
        x, y = a['messages'], b['messages']
        if (len(x) != 6 or len(y) != 6 or x[0] != y[0] or x[2:] != y[2:]
                or a['selected'] == b['selected'] or a['other'] != b['selected']
                or b['other'] != a['selected'] or a['selected'] not in x[1]['content']
                or b['selected'] not in y[1]['content']
                or x[1]['content'].replace(a['selected'], '{}') !=
                y[1]['content'].replace(b['selected'], '{}')):
            raise ValueError('Uncontrolled history pair '+dish)
        counts = contrasts[lang]
        counts['pairs'] += 1
        counts['both_exact'] += ea and eb
        counts['both_name_selection_only'] += pa and pb
        counts['same_reply'] += ta == tb
        counts['individual_name_hits'] += pa + pb
    return dict(targets=dict(results), recall=dict(contrasts))


def baseline(course, prior, run, vocab, out):
    from posttrain import LanguageModel, Shape, Tokenizer, atomic, grade, load_course, load_file, own_reply
    import torch

    torch.set_num_threads(2)
    check_files(run)
    current, meta = load_course(course)
    previous, _ = load_course(prior)
    settings = read(run/'settings.json')
    if (settings['track'] != 'own' or not read(run/'metrics.json')['finished']
            or settings['course'] != digest(prior/'manifest.json')
            or settings['base']['tokenizer.json'] != digest(vocab)
            or meta['vocabulary'] != digest(vocab)):
        raise ValueError('Wrong model or vocabulary')
    for name in ('decoder.py', 'posttrain.py'):
        if digest(run/name) != digest(Path(__file__).with_name(name)):
            raise ValueError('Generation implementation changed')
    rows = [r for r in current['test'] if r['topic'] == 'recall']
    if not rows:
        raise ValueError('No history test')
    tok = Tokenizer.from_file(str(vocab))
    model = LanguageModel(Shape())
    model.load_state_dict(load_file(str(run/'candidate.safetensors'), device='cpu'))
    model.eval()
    out.mkdir(parents=True, exist_ok=False)
    replies = []
    for row in rows:
        replies.append(grade(row, *own_reply(model, tok, row['messages'], device='cpu')))
        atomic(out/'replies.json', replies)
        print(len(replies), 'of', len(rows), flush=True)
    return grouped(previous['train'], rows, replies)


def run_review(args):
    if args.prior is not None:
        if args.vocab is None:
            raise ValueError('Missing vocabulary')
        result = dict(baseline=baseline(args.course, args.prior, args.run, args.vocab, args.output),
                      replies=digest(args.output/'replies.json'), prior=digest(args.prior/'manifest.json'))
    else:
        check = read(args.course/'manifest.json')
        for split, info in check['splits'].items():
            if digest(args.course/(split+'.json')) != info['sha256']:
                raise ValueError('Changed course')
        outputs = inspect_run(args.course, args.run)
        train, rows = read(args.course/'train.json'), read(args.course/'test.json')
        result = {p: grouped(train, rows, outputs[p, 'test']) for p in ('before', 'after')}
        args.output.mkdir(parents=True, exist_ok=False)
    write(args.output/'review.json', dict(result, course=digest(args.course/'manifest.json'),
          run=digest(args.run/'hashes.json'), implementation={n: digest(Path(__file__).with_name(n))
          for n in ('history_review.py', 'answer_fields.py', 'boundaries.py', 'review.py')}))
    print(result)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'run', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--prior', type=Path)
    parser.add_argument('--vocab', type=Path)
    run_review(parser.parse_args())
