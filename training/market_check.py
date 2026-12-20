"""Validate fictional conversations against visible evidence before training."""
import argparse
from collections import Counter
from pathlib import Path
import re
from string import Formatter

from tokenizers import Tokenizer

from answer_spans import boundaries, options
from dialogues import SYSTEM
from experiment import digest, read, write
from market_course import FILES, PARTS, ROOT, UNKNOWN, fold, generate, phrases, vocabulary
from posttrain import encode_turn
from revision_check import cases

CHECKS = ('market_check.py', 'revision_check.py', 'posttrain.py', 'answer_spans.py')
EARLIER = {
    **{name: ('train', 'validation', 'test', 'blind') for name in
       ('kitchen6', 'bilingual6', 'answers12', 'answers15', 'answers16', 'answers18',
        'answers19', 'answers20')},
    **{name: ('development', 'reserved') for name in ('measure21', 'measure21b')},
    **{name: ('test', 'validation') for name in ('requests13', 'recheck13')},
    **{name: ('questions',) for name in ('selector-panel22', 'contrast-panel24')},
    'lessons9': ('dev', 'test'), 'lessons10': ('dev', 'test', 'guard', 'fresh', 'reject'),
    'checks17': ('checks',), 'fresh24': ('cases',), 'span-turns26': ('cases',),
}


def user_turns(row):
    if 'messages' in row:
        return [fold(m['content']) for m in row['messages'] if m['role'] == 'user']
    if 'question' in row:
        return [fold(row['question']), *map(fold, row.get('history', [])[::2])]
    return [fold(row['en']), fold(row['ar'])]


def exclude(root):
    blocked = {turn for row in cases() for turn in user_turns(row)}
    signatures = {}
    for directory, splits in EARLIER.items():
        for split in splits:
            path = root/directory/(split+'.json')
            rows = read(path)
            if not rows:
                raise ValueError('Missing exclusion material')
            blocked.update(turn for row in rows for turn in user_turns(row))
            signatures[path.relative_to(root).as_posix()] = digest(path)
    return blocked, signatures


def compile_phrase(pattern):
    parts = []
    for literal, field, _, _ in Formatter().parse(pattern):
        parts.append(re.escape(literal))
        if field:
            value = r'\d+' if field in ('x', 'y') else '.+?'
            parts.append(f'(?P<{field}>{value})')
    return re.compile(''.join(parts), re.DOTALL)


class ReadBack:
    """Recover the task, subject and result from messages alone."""
    def __init__(self, bank, styles, names, ar):
        self.ar = ar
        self.ids = {pair[ar]: i for i, pair in enumerate(names)}
        self.forms = {k: [compile_phrase(v[i][ar]) for i in styles] for k, v in bank.items()}

    def parse(self, groups, text):
        matches = [(g, match.groupdict()) for g in groups for form in self.forms[g]
                   if (match := form.fullmatch(text))]
        if len(matches) != 1:
            raise ValueError('Unknown or ambiguous wording')
        return matches[0]

    def __call__(self, messages):
        prefix = messages[0]['content']
        tail = messages[1:]
        if (len(tail) % 2 != 1 or messages[0]['role'] != 'system'
                or any(m['role'] != ('user', 'assistant')[i % 2] for i, m in enumerate(tail))
                or any(m['content'] != ('Okay.', 'تمام.')[self.ar] for m in tail[1::2])):
            raise ValueError('Unexpected speakers')
        turns = [m['content'] for m in tail[::2]]
        if prefix == SYSTEM:
            opening = turns.pop(0)
        elif prefix.startswith(SYSTEM+'\n'):
            opening = prefix[len(SYSTEM)+1:]
        else:
            raise ValueError('Wrong instruction')
        _, header = self.parse(['opening'], opening)
        names = re.split(r', |، | / | • |\n', header['items'])
        if len(names) != 3 or len(set(names)) != 3 or any(x not in self.ids for x in names):
            raise ValueError('Invalid stock')
        question, request = self.parse(['ask_choice', 'ask_stock', 'ask_weight'], turns.pop())
        topic = question[4:]
        missing = False
        if topic == 'choice':
            if len(turns) not in (2, 3):
                raise ValueError('Incomplete edit history')
            _, first = self.parse(['first'], turns[0])
            answer = first['old']
            for turn in turns[1:]:
                _, change = self.parse(['choice'], turn)
                if (answer not in names or change.get('old', answer) != answer
                        or change['pick'] not in names or change['pick'] == answer):
                    raise ValueError('Invalid order change')
                answer = change['pick']
        else:
            if len(turns) != 1:
                raise ValueError('Unexpected edits')
            _, fields = self.parse([topic], turns[0])
            used = {fields['a'], fields['b']}
            if not used.issubset(names) or len(used) != 2:
                raise ValueError('Bad ledger entries')
            if topic == 'stock':
                answer, = set(names)-used
            else:
                if (request['target'] not in names or request['none'] not in {p[self.ar] for p in UNKNOWN}
                        or int(fields['x']) == int(fields['y'])
                        or not all(11 <= int(fields[k]) <= 950 for k in ('x', 'y'))):
                    raise ValueError('Bad weight request')
                values = {fields['a']: fields['x'], fields['b']: fields['y']}
                missing = request['target'] not in values
                answer = values.get(request['target'], request['none'])
        identity = None if missing else int(answer) if topic == 'weight' else self.ids[answer]
        return topic, answer, missing, tuple(self.ids[x] for x in names), identity


def audit_split(rows, readers, tokenizer, blocked):
    prompts, users, groups, kitchens = set(), set(), Counter(), set()
    length = words = candidates = 0
    for start in range(0, len(rows), 12):
        bundle = rows[start:start+12]
        if len(bundle) != 12:
            raise ValueError('Incomplete bilingual pair')
        aligned = {}
        for i, row in enumerate(bundle):
            ar = i//6
            messages = row['messages']
            topic, answer, missing, order, identity = readers[ar](messages)
            if (row['lang'] != ('en', 'ar')[ar] or row['topic'] != topic or row['answer'] != answer
                    or row['missing'] != missing or row['record'] != start//12 or row['side'] != i % 2):
                raise ValueError('Hidden metadata differs from visible evidence')
            if not i:
                inventory = order
                if tuple(sorted(order)) in kitchens:
                    raise ValueError('Repeated kitchen')
                kitchens.add(tuple(sorted(order)))
            if order != inventory:
                raise ValueError('Stock order mismatch')
            if i % 2:
                peer = bundle[i-1]
                changed = [k for k, (a, b) in enumerate(zip(peer['messages'], messages, strict=True))
                           if a != b]
                if changed != [len(messages)-3] or fold(peer['answer']) == fold(answer):
                    raise ValueError('Broken contrast')
            if ar and aligned[i-6] != (topic, identity):
                raise ValueError('Translation disagreement')
            aligned[i] = topic, identity
            turns = user_turns(row)
            key = fold(messages[0]['content']), *turns
            if key in prompts or blocked.intersection(turns):
                raise ValueError('Repeated prompt or protected user turn')
            users.update(turns)
            prompts.add(key)
            groups[row['lang']+'-'+topic] += 1
            _, tokens = boundaries(messages, tokenizer)
            choices = list(options(tokens))
            if not any(c[2] == answer for c in choices):
                raise ValueError('No literal candidate')
            words = max(words, len(tokens))
            candidates = max(candidates, len(choices))
            length = max(length, len(encode_turn(tokenizer, row, True)[0]))
    blocked.update(users)
    return dict(groups=dict(groups), users=len(users), kitchens=len(kitchens),
                max_tokens=length, max_words=words, max_options=candidates)


def run(directory, vocab, earlier, output, signature):
    if output.exists() or digest(directory/'manifest.json') != signature:
        raise ValueError('Different inputs or existing output')
    meta = read(directory/'manifest.json')
    if meta['files'] != {k: digest(ROOT/k) for k in FILES}:
        raise ValueError('Source mismatch')
    bank, names = phrases(), vocabulary()
    tok = Tokenizer.from_file(str(vocab))
    blocked, exclusions = exclude(earlier)
    initial = len(blocked)
    results = {}
    for part, (n, styles) in PARTS.items():
        cfg = meta['splits'][part]
        path = directory/(part+'.json')
        if (digest(path) != cfg['sha256'] or cfg['patterns'] != list(styles)
                or list(map(tuple, cfg['names'])) != names[part]):
            raise ValueError('Split mismatch')
        rows = read(path)
        if any(r != s for r, s in zip(rows, generate(part, names[part], bank), strict=True)):
            raise ValueError('Failed reproduction')
        readers = [ReadBack(bank, styles, names[part], ar) for ar in range(2)]
        result = audit_split(rows, readers, tok, blocked)
        if result['kitchens'] != n or result['groups'] != cfg['groups']:
            raise ValueError('Inconsistent group counts')
        results[part] = result
        print(part, result, flush=True)
    write(output, dict(source=signature, vocabulary=digest(vocab), excluded=initial,
                       inputs=exclusions, results=results, code={k: digest(ROOT/k) for k in CHECKS}))
    print(initial, digest(output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('directory', 'vocab', 'earlier', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--signature', required=True)
    run(**vars(parser.parse_args()))
