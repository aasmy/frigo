"""Verify full conversational replies and fix a balanced generation sample."""
import argparse
from collections import Counter
from pathlib import Path
import random

from tokenizers import Tokenizer

from answer_fields import fold, numbers
from experiment import digest, read, write
from instruction_check import CONTACT
from market_check import exclude, user_turns
from market_course import PARTS, ROOT
from market_fit import split, verify
from posttrain import encode_turn
from reply_course import FILES, lessons, readers, templates
from response_checks import degenerate, risk_response

CHECKS = ('reply_check.py', 'instruction_check.py', 'response_checks.py', 'posttrain.py',
          'market_check.py', 'boundaries.py', 'answer_fields.py')
SEED = 872


def sample(part, n):
    # Draw two kitchens per record class, including changed visible weights.
    rng = random.Random(SEED+PARTS[part][1].start)
    return sorted(i for k in range(4) for i in rng.sample(range(k, n, 4), 2))


def match(forms, ar, expected, **bindings):
    indices = [i for i, pair in enumerate(forms) if pair[ar].format(**bindings) == expected]
    if len(indices) != 1:
        raise ValueError('Unverified wording or value')
    return indices[0]


def evidence(row, original, parser, forms, part):
    ar = parser.ar
    messages = row['messages']
    history = original['messages']
    task, value, missing, order, identity = parser(history)
    kind = row['topic']
    prior = history[:-1]
    if (messages[:len(prior)] != prior or row['lang'] != original['lang']
            or row['record'] != original['record'] or row['side'] != original['side']
            or row['missing'] != (missing and kind != 'clarify')
            or (kind != task and not (task == 'weight' and kind in ('resolve', 'clarify')))):
        raise ValueError('Mismatched evidence')
    questions, replies = forms
    answer = row['answer']
    item = value
    role = 'missing' if missing else task
    reply = dict(item=value)
    asked = {}
    styles = []
    if task == 'weight':
        _, request = parser.parse(['ask_weight'], history[-1]['content'])
        _, note = parser.parse(['weight'], history[-3]['content'])
        item = request['target']
        asked = dict(item=item)
        reply = dict(item=item)
        if not missing:
            reply['amount'] = value
        if kind in ('resolve', 'clarify'):
            clarification = dict(a=note['a'], b=note['b'])
            if kind == 'resolve':
                styles.append(match(questions['vague'], ar, messages[-3]['content']))
                match(replies['clarify'], ar, messages[-2]['content'], **clarification)
            else:
                role, reply, asked = 'clarify', clarification, {}
    turns = messages[len(prior):]
    if [m['role'] for m in turns] != (['user', 'assistant', 'user'] if kind == 'resolve' else ['user']):
        raise ValueError('Wrong follow-up order')
    prompt = turns[-1]['content']
    styles.append(match(questions['vague' if kind == 'clarify' else kind], ar, prompt, **asked))
    if not set(styles).issubset(PARTS[part][1]):
        raise ValueError('Unexpected prompt family')
    wording = match(replies[role], ar, answer, **reply)
    if numbers(answer) != (numbers(value) if role == 'weight' else Counter()):
        raise ValueError('Unsubstantiated quantity')
    if (degenerate(answer, prompt) or any(CONTACT.search(fold(m)) for m in
            [answer, *(m['content'] for m in messages)])):
        raise ValueError('Contact or unusable target')
    return kind, role, tuple(styles), wording, order, identity


def screen(turn, lang):
    # Only applied after exact reconstruction against the reviewed grammar.
    # These two lexical matches mean a bean and "two things" respectively.
    # Keep the original text in both training data and inference.
    if not risk_response([turn], lang):
        return ()
    masked = turn.replace('red kidney beans', 'red beans')
    if masked.startswith('احذف شغلتين، '):
        masked = 'احذف غرضين، '+masked[len('احذف شغلتين، '):]
    if masked == turn or risk_response([masked], lang):
        raise ValueError('Unexpected sensitive request')
    return tuple(label for label, text in [('beans', 'red kidney beans'), ('two_items', 'احذف شغلتين، ')]
                 if text in turn)


def inspect(rows, records, part, tok, blocked):
    parsers, forms = readers(part), templates()
    users, prompts, answers = set(), set(), set()
    outcomes = Counter()
    aligned = {}
    max_length = max_reply = total = 0
    routing = {}
    for i, row in enumerate(rows):
        ar = int(row['lang'] == 'ar')
        original = records[row['evidence']]
        key = evidence(row, original, parsers[ar], forms, part)
        if ar:
            if aligned.pop(i-10) != key:
                raise ValueError('Mismatched translation')
        else:
            aligned[i] = key
        if row['topic'] == 'resolve':
            if (row['answer'] != rows[i-2]['answer']
                    or row['messages'][-2]['content'] != rows[i-1]['answer']):
                raise ValueError('Follow-up changed the result')
        turns = tuple(user_turns(row))
        prompt = (fold(row['messages'][0]['content']), *turns)
        if blocked.intersection(turns) or prompt in prompts:
            raise ValueError('Protected turn or repeated exchange')
        for t in turns:
            if t not in routing:
                routing[t] = screen(t, ar*2)
        users.update(turns)
        prompts.add(prompt)
        answers.add(fold(row['answer']))
        outcomes[row['lang']+'-'+key[1]] += 1
        ids, targets = encode_turn(tok, row, True)
        supervised = sum(v >= 0 for v in targets)
        total += supervised
        max_length = max(max_length, len(ids))
        max_reply = max(max_reply, supervised)
    if aligned or max_reply > 128:
        raise ValueError('Incomplete pairs or excessive target length')
    blocked.update(users)
    return dict(rows=len(rows), unique_users=len(users), unique_answers=len(answers),
                outcomes=dict(outcomes), longest=max_length, longest_reply=max_reply,
                supervised_tokens=total, reviewed_matches=dict(Counter(
                    label for labels in routing.values() for label in labels)))


def run(args):
    if args.output.exists() or digest(args.sentences/'manifest.json') != args.sentences_sha:
        raise ValueError('Use verified materials and an unused report')
    base = verify(args)
    meta = read(args.sentences/'manifest.json')
    if (meta['audit'] != args.signature or meta['vocabulary'] != digest(args.vocab)
            or meta['files'] != {f: digest(ROOT/f) for f in FILES}):
        raise ValueError('Different input materials')
    blocked, earlier = exclude(args.earlier)
    if earlier != read(args.audit)['inputs']:
        raise ValueError('Earlier panels changed')
    stress = args.earlier/'stress29'
    if (digest(stress/'manifest.json') != args.stress_sha
            or digest(stress/'cases.json') != read(stress/'manifest.json')['cases']):
        raise ValueError('Stress panel mismatch')
    blocked.update(t for r in read(stress/'cases.json') for t in user_turns(r))
    tok = Tokenizer.from_file(str(args.vocab))
    stats, held = {}, {}
    for part, (n, _) in PARTS.items():
        source = split(args.course, base, part)
        rows = split(args.sentences, meta, part)
        if any(a != b for a, b in zip(rows, lessons(source, part), strict=True)):
            raise ValueError('Cannot reproduce dialogue course')
        stats[part] = inspect(rows, source, part, tok, blocked)
        if part != 'train':
            held[part] = sample(part, n)
        print(part, stats[part], flush=True)
    write(args.output, dict(source=args.sentences_sha, audit=args.signature, stress=args.stress_sha,
                            vocabulary=digest(args.vocab), splits=stats, generation=held,
                            seed=SEED, code={f: digest(ROOT/f) for f in CHECKS}))
    print(digest(args.output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('course', 'vocab', 'audit', 'earlier', 'sentences', 'output'):
        parser.add_argument(name, type=Path)
    for name in ('signature', 'sentences_sha', 'stress_sha'):
        parser.add_argument('--'+name, required=True)
    run(parser.parse_args())
