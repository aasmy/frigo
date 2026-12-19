"""Read-only continuation audit against the selected parent on frozen text."""
import argparse
import json
import math
from pathlib import Path

from experiment import digest, read, write

SCORES = tuple(f'dev-{lang}-{topic}' for lang in ('ar', 'en')
               for topic in ('general', 'food', 'chat'))


def history(folder):
    with (folder/'validation.jsonl').open(encoding='utf8') as handle:
        return [json.loads(line) for line in handle if line.endswith('\n')]


def mean_general(row):
    return sum(row['scores'][f'dev-{lang}-general'] for lang in ('ar', 'en'))/2


def delta(row, baseline):
    return {key: row['scores'][key] - baseline['scores'][key] for key in SCORES}


def inspect(rows, parent, config):
    if not rows or rows[0]['step'] != 0:
        raise ValueError('Missing initial measurement')
    if any(abs(x) > 1e-5 for x in delta(rows[0], parent).values()):
        raise ValueError('Initial scores differ from selected parent')
    best, step, elapsed = None, -1, -1
    measurements = []
    for row in rows:
        if any(not math.isfinite(row['scores'][key]) for key in SCORES):
            raise ValueError('Invalid loss')
        if row['step'] < step or row['seconds'] < elapsed:
            raise ValueError('Nonmonotonic validation history')
        if row['step'] == step and row['scores'] != measurements[-1]['scores']:
            raise ValueError('Conflicting repeated measurement')
        step, elapsed = row['step'], row['seconds']
        if row['tokens'] != step * config['tokens_per_step']:
            raise ValueError('Inconsistent presentation count')
        for lang in ('ar', 'en'):
            blocks = sum(v for k, v in row['blocks'].items() if k.startswith(f'train-{lang}-'))
            if blocks * config['shape']['context'] * 2 != row['tokens']:
                raise ValueError('Unequal language exposure')
        if best is None or mean_general(row) < mean_general(best):
            best = row
        if row['best_step'] != best['step'] or not math.isclose(row['best'], mean_general(best)):
            raise ValueError('Inconsistent checkpoint selection')
        measurements.append(dict(step=step, seconds=elapsed, tokens=row['tokens'],
                                 scores=row['scores'], change=delta(row, parent)))
    change = delta(best, parent)
    return dict(selected_step=best['step'], selected_change=change,
                higher_loss=[k for k, v in change.items() if v > 1e-5],
                latest_step=step, measurements=measurements)


def audit(parent, run):
    config, original = read(run/'config.json'), read(parent/'config.json')
    record = read(parent/'result.json')
    expected = dict(config=digest(parent/'config.json'), result=digest(parent/'result.json'),
                    step=record['best_step'], checkpoint=digest(parent/'best.safetensors'))
    if config['parent'] != expected or expected['checkpoint'] != record['best_sha256']:
        raise ValueError('Different parent')
    for name in ['tokenizer.json', *[key+'.bin' for key in SCORES]]:
        if config['hashes'][name] != original['hashes'][name]:
            raise ValueError('Different evaluation inputs')
    baseline = next(r for r in history(parent) if r['step'] == record['best_step'])
    rows = history(run)
    result = inspect(rows, baseline, config)
    result['status'] = read(run/'status.json')['status']
    result['finalized'] = False
    if (run/'result.json').is_file():
        final = read(run/'result.json')
        if (final['status'] not in ('finished', 'early-stop') or
                any(final[k] != v for k, v in rows[-1].items()) or
                digest(run/'best.safetensors') != final['best_sha256']):
            raise ValueError('Inconsistent completed run')
        result['finalized'] = True
    result['parent'] = expected
    result['configuration'] = digest(run/'config.json')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('parent', type=Path)
    parser.add_argument('run', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error('Use a new report path')
    result = audit(args.parent, args.run)
    write(args.output, result)
    print({k: v for k, v in result.items() if k not in ('measurements', 'parent')})
    print('Latest', result['measurements'][-1])
