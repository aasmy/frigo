"""Extend a verified answer course with paired three-exchange conversations."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import shutil

from boundaries import normalize
from dialogues import example
from experiment import digest, write

ROOT = Path(__file__).parent
TEXT = ROOT/'kitchen_history.txt'
SPLITS = ('train', 'validation', 'test')


def scenarios(lines):
    seen = defaultdict(set)
    partitions = {}
    for line in lines:
        if not line or line.startswith('#'):
            continue
        split, dish, lang, opening, a, follow, b, last, left, first, right, second = line.split('|')
        if (split not in SPLITS or lang not in ('en', 'ar') or lang in seen[dish]
                or partitions.setdefault(dish, split) != split or opening.count('{pick}') != 1
                or not all(part.strip() for part in line.split('|'))):
            raise ValueError('Malformed or duplicated scenario')
        seen[dish].add(lang)
        shared = normalize(' '.join((opening, a, follow, b, last)))
        for pick, other, answer in ((left, right, first), (right, left, second)):
            if (normalize(pick) in shared or normalize(pick) not in normalize(answer)
                    or normalize(other) in normalize(answer)):
                raise ValueError('Ambiguous or leaked preference in '+dish)
            question = opening.format(pick=pick)
            meta = dict(source='history', dish=dish)
            yield split, example(lang, 'opening', question, a, **meta)
            yield split, example(lang, 'middle', follow, b, history=(question, a), **meta)
            yield split, example(lang, 'recall', last, answer, history=(question, a, follow, b),
                                 selected=pick, other=other, **meta)
    if not seen or any(len(langs) != 2 for langs in seen.values()):
        raise ValueError('Missing translation')


def extend(rows, lines):
    result = {name: group.copy() for name, group in rows.items()}
    questions = {normalize(m['content']) for group in rows.values() for r in group
                 for m in r['messages'] if m['role'] == 'user'}
    seen, answers = {}, {}
    prior = {normalize(r['answer']) for r in rows['train']}
    prompts = set()
    for split, row in scenarios(lines):
        messages = tuple(normalize(m['content']) for m in row['messages'])
        if (messages in prompts or messages[-1] in questions
                or seen.setdefault(messages[-1], split) != split):
            raise ValueError('Repeated or overlapping prompt')
        prompts.add(messages)
        answer = normalize(row['answer'])
        if (split != 'train' and answer in prior) or answers.setdefault(answer, split) != split:
            raise ValueError('Repeated evaluation target')
        result[split].append(row)
    return result


def save(base, rows, manifest, vocabulary, out, files):
    from posttrain import encode_turn
    from tokenizers import Tokenizer

    if manifest['vocabulary'] != digest(vocabulary):
        raise ValueError('Different vocabulary')
    for name, sha in manifest['files'].items():
        if Path(name).name != name or digest(base/name) != sha:
            raise ValueError('Changed course source')
    for name in ('posttrain.py', 'boundaries.py', 'dialogues.py', 'experiment.py'):
        if digest(ROOT/name) != manifest['files'][name]:
            raise ValueError('Different course implementation')
    tok = Tokenizer.from_file(str(vocabulary))
    lengths = {key: max(len(encode_turn(tok, row, True)[0]) for row in rows[key]) for key in SPLITS}
    meta = dict(original=digest(base/'manifest.json'), vocabulary=manifest['vocabulary'],
                nutrition=manifest['nutrition'], files={}, max_tokens=lengths, splits={})
    out.mkdir(parents=True, exist_ok=False)
    for name in (*manifest['files'], *files):
        if name in meta['files']:
            raise ValueError('Conflicting course source')
        shutil.copyfile((base if name in manifest['files'] else ROOT)/name, out/name)
        meta['files'][name] = digest(out/name)
    for split, group in rows.items():
        path = out/(split+'.json')
        write(path, group)
        meta['splits'][split] = dict(total=len(group), sha256=digest(path),
            groups=dict(Counter(r['lang']+'-'+r['topic'] for r in group)))
    write(out/'manifest.json', meta)
    print(lengths, {k: len(v) for k, v in rows.items()})


def build(base, vocabulary, out):
    from posttrain import load_course

    rows, manifest = load_course(base)
    added = extend(rows, TEXT.read_text('utf-8-sig').splitlines())
    save(base, added, manifest, vocabulary, out, ('kitchen_history.txt', 'history_course.py'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('base', 'vocabulary', 'out'):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    build(args.base, args.vocabulary, args.out)
