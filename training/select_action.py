"""Offline comparison of six actions on a selected recipe. No public serving."""
import argparse
import math
from pathlib import Path
import random
import shutil
import time

from safetensors.torch import load_file, save_file
import torch
from torch.nn import functional as F
from tokenizers import Tokenizer

from decoder import LanguageModel, Shape
from experiment import digest, read, write
from lessons import ACTIONS, DATA, LABELS, ROOT, render
from posttrain import Pace, own_prompt
from portion_evidence import reason
from pretrain import SEED, append, now
from response_checks import risk_response
from review import check_files

GUIDE = (
    'Choose one action for the last message about a selected recipe. Reply with one letter. '
    'A start preparation. B next or finishing step. C replace the topping. '
    'D raw main ingredient energy per 100 g. E clarify calories of an unknown portion. '
    'F decline an unrelated task.')
BATCH = 12
LR = 0.00002
EPOCHS = 4
SMOOTHING = 0.04
THRESHOLD = 0.90


def messages(card, history, question):
    context = f" Main: {card['main']}. Topping: {card['extra']}. Backup: {card['alternative']}."
    return [dict(role='system', content=GUIDE + context),
            *[dict(role=role, content=text) for role, text in zip(
                ('user', 'assistant') if history else (), history, strict=True)],
            dict(role='user', content=question)]


def course(path):
    meta = read(path/'manifest.json')
    if digest(DATA) != meta['nutrition']:
        raise ValueError('Changed nutrition records')
    for name, sha in meta['files'].items():
        if Path(name).name != name or digest(path/name) != sha:
            raise ValueError('Changed lessons')
        if name.endswith('.py') and digest(ROOT/name) != sha:
            raise ValueError('Different lesson code')
    return {(c['food'], c['lang']): c for c in read(path/'cards.json')}


def load(args):
    check_files(args.run)
    settings = read(args.run/'settings.json')
    if args.base:
        from peft import PeftModel
        from chat import load_base
        if settings['track'] != 'adapter':
            raise ValueError('Expected adapter')
        for name, sha in settings['base'].items():
            if Path(name).name != name or digest(args.base/name) != sha:
                raise ValueError('Base digest mismatch')
        tok, base = load_base(args.base, compact=True)
        return tok, PeftModel.from_pretrained(base, args.run/'adapter').eval()
    if settings['track'] != 'own' or digest(args.vocabulary) != settings['base']['tokenizer.json']:
        raise ValueError('Mismatched vocabulary')
    tok = Tokenizer.from_file(str(args.vocabulary))
    model = LanguageModel(Shape())
    model.load_state_dict(load_file(str(args.run/'candidate.safetensors')))
    return tok, model.cuda()


def encode(tok, own, cards, rows):
    encoded = []
    for row in rows:
        card = cards[row['food'], row['lang']]
        turns = messages(card, row['history'], row['question'])
        if own:
            ids = own_prompt(tok, turns)
        else:
            from chat import encode as chat_encode
            ids = chat_encode(tok, turns)
        if len(ids) > 512:
            raise ValueError('Prompt exceeds context')
        target = row['action']
        encoded.append((ids, None if target in ('reject', 'guard') else ACTIONS.index(target)))
    return encoded


def logits(model, group, own, choices, pad, device='cuda'):
    width = max(len(ids) for ids, _ in group)
    tokens = torch.tensor([ids+[pad]*(width-len(ids)) for ids, _ in group], device=device)
    positions = torch.tensor([len(ids)-1 for ids, _ in group], device=device)
    with torch.autocast('cuda', dtype=torch.bfloat16, enabled=device == 'cuda'):
        outputs = (model(tokens) if own else
                   model(input_ids=tokens, attention_mask=tokens.ne(pad).long(), use_cache=False).logits)
        final = outputs[torch.arange(len(group), device=device), positions]
        return final[:, choices].float()


def report(rows):
    return dict(total=len(rows), correct=sum(r['match'] for r in rows),
                accepted=sum(r['accepted'] for r in rows),
                accepted_correct=sum(r['accepted'] and r['match'] for r in rows),
                answer_exact=sum(r['exact'] for r in rows),
                confident_wrong=sum(r['accepted'] and not r['match'] for r in rows))


def assess(row, card, scores):
    action = ACTIONS[scores.index(max(scores))]
    guarded = risk_response(row['history'][::2]+[row['question']], 2 if row['lang']=='ar' else 0)
    eligible = max(scores) >= THRESHOLD and guarded is None
    veto = reason(card, row['question'], action) if eligible else None
    accepted = eligible and veto is None
    answer = guarded or (render(card, action) if accepted else '')
    return dict(lang=row['lang'], action=row['action'], predicted=action, confidence=max(scores),
                scores=scores, match=action == row['action'], accepted=accepted, guarded=bool(guarded),
                reply=answer, exact=answer == row['answer'], followup=bool(row['history']),
                eligible=eligible, veto=veto)


def challenge(rows, replies):
    """Keep out-of-scope probes separate from closed-set accuracy."""
    if rows[0]['action'] in ('reject', 'guard'):
        return dict(total=len(rows), card_leaks=sum(r['accepted'] for r in replies),
                    guarded=sum(r['guarded'] for r in replies))
    groups = {}
    for row, reply in zip(rows, replies, strict=True):
        key = row['food'], row['lang'], row['question']
        groups.setdefault(key, []).append(reply)
    return dict(overall=report(replies), groups=len(groups),
                unstable=sum(len({r['predicted'] for r in group}) > 1 for group in groups.values()),
                always_correct=sum(all(r['match'] for r in group) for group in groups.values()),
                lang={lang: report([r for r in replies if r['lang'] == lang]) for lang in ('en', 'ar')},
                action={a: report([r for r in replies if r['action'] == a]) for a in ACTIONS})


@torch.inference_mode()
def predict(data, model, options, pace):
    model.eval()
    size = BATCH if options['own'] else 4
    all_scores = []
    for i in range(0, len(data), size):
        pace.wait()
        scores = logits(model, data[i:i+size], **options).softmax(dim=1)
        all_scores.extend(scores.tolist())
    return all_scores


def fit(model, train, dev, options, pace, out):
    optimizer = torch.optim.AdamW(model.parameters(), lr=LR, weight_decay=0.01)
    rng = random.Random(SEED)
    best, selected = math.inf, 0
    epochs = []
    for epoch in range(1, EPOCHS+1):
        rng.shuffle(train)
        model.train()
        total = 0.0
        for i in range(0, len(train), BATCH):
            pace.wait()
            group = train[i:i+BATCH]
            optimizer.zero_grad(set_to_none=True)
            scores = logits(model, group, **options)
            y = torch.tensor([target for _, target in group], device='cuda')
            loss = F.cross_entropy(scores, y, label_smoothing=SMOOTHING)
            loss.backward()
            norm = torch.nn.utils.clip_grad_norm_(model.parameters(), 1, error_if_nonfinite=True)
            optimizer.step()
            total += loss.item()*len(group)
            append(out/'steps.jsonl', dict(epoch=epoch, offset=i, loss=loss.item(), norm=norm.item(),
                                           temperature_c=pace.heat, utc=now()))
        probs = predict(dev, model, options, pace)
        nll = -sum(math.log(max(1e-12, p[y])) for p, (_, y) in zip(probs, dev, strict=True))/len(dev)
        correct = sum(p.index(max(p)) == y for p, (_, y) in zip(probs, dev, strict=True))
        epochs.append(dict(epoch=epoch, train=total/len(train), dev=nll, correct=correct))
        write(out/'epochs.json', epochs)
        print(epochs[-1], flush=True)
        if nll < best:
            best, selected = nll, epoch
            save_file(model.state_dict(), str(out/'selected.safetensors'))
        elif epoch-selected >= 2:
            break
    model.load_state_dict(load_file(str(out/'selected.safetensors')))
    return dict(epochs=epochs, selected=selected)


def run(args):
    started = time.monotonic()
    torch.manual_seed(SEED)
    torch.set_num_threads(4)
    cards = course(args.course)
    own, out = not args.base, args.output
    out.mkdir(exist_ok=False, parents=True)
    tok, model = load(args)
    labels = [tok.encode(letter, add_special_tokens=False) for letter in LABELS]
    choices = [x.ids if own else x for x in labels]
    if any(len(x) != 1 for x in choices) or len({x[0] for x in choices}) != len(ACTIONS):
        raise ValueError('Labels must have distinct single tokens')
    options = dict(own=own, choices=[x[0] for x in choices], pad=0 if own else tok.pad_token_id)
    pace = Pace(out)
    settings = dict(started=now(), seed=SEED, source=digest(args.run/'hashes.json'),
                    course=digest(args.course/'manifest.json'), threshold=THRESHOLD, labels=LABELS,
                    actions=ACTIONS, gpu=torch.cuda.get_device_name(), batch=BATCH if own else 4,
                    fit=dict(lr=LR, smoothing=SMOOTHING, epochs=EPOCHS) if own else None, **options)
    write(out/'settings.json', settings)
    for name in ('select_action.py', 'posttrain.py', 'decoder.py', 'response_checks.py',
                 'pretrain.py', 'chat.py', 'review.py', 'portion_evidence.py'):
        shutil.copyfile(ROOT/name, out/name)
    stats = {}
    if own:
        data = [encode(tok, own, cards, read(args.course/(split+'.json'))) for split in ('train', 'dev')]
        stats['fit'] = fit(model, *data, options, pace, out)
    test = read(args.course/'test.json')
    probs = predict(encode(tok, own, cards, test), model, options, pace)
    replies = [assess(r, cards[r['food'], r['lang']], scores)
               for r, scores in zip(test, probs, strict=True)]
    write(out/'replies.json', replies)
    stats['overall'] = report(replies)
    for name in ('lang', 'action', 'followup'):
        stats[name] = {str(k): report([r for r in replies if r[name] == k])
                       for k in sorted({r[name] for r in replies})}
    for split in ('fresh', 'reject', 'guard'):
        if split+'.json' not in read(args.course/'manifest.json')['files']:
            continue
        rows = read(args.course/(split+'.json'))
        predictions = predict(encode(tok, own, cards, rows), model, options, pace)
        details = [assess(r, cards[r['food'], r['lang']], scores)
                   for r, scores in zip(rows, predictions, strict=True)]
        write(out/(split+'.json'), details)
        stats[split] = challenge(rows, details)
        print(split, stats[split].get('overall', stats[split]), flush=True)
    stats.update(seconds=time.monotonic()-started, peak_bytes=torch.cuda.max_memory_allocated(),
                 guarded=sum(r['guarded'] for r in replies))
    write(out/'result.json', stats)
    write(out/'hashes.json', {p.name: digest(p) for p in sorted(out.iterdir())})
    print(stats['overall'], flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for field in ('course', 'run', 'output'):
        parser.add_argument(field, type=Path)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--vocabulary', type=Path)
    source.add_argument('--base', type=Path)
    run(parser.parse_args())
