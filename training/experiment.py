"""Local evidence for a training run. Never capture environment variables or prompts here."""
import argparse
import hashlib
import json
import platform
import shutil
from collections import Counter
from datetime import datetime, timezone
from importlib.metadata import distributions
from pathlib import Path


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False) + '\n',
                    encoding='utf8')


def start_run(out, base, rows, settings):
    here = Path(__file__).resolve().parent
    snapshot = out / 'source'
    snapshot.mkdir()
    files = ['chat.py', 'dialogues.py', 'conversations.txt', 'experiment.py']
    if settings.get('course'):
        files.extend(['adapt.py', 'course.py', 'challenge.txt', 'foods.py', 'survey.py'])
    if settings.get('scratch'):
        files.remove('adapt.py')
        files.append('own.py')
    for name in files:
        shutil.copyfile(here / name, snapshot / name)
    shutil.copyfile(here.parent / 'assets/data/nutrition.json', snapshot / 'nutrition.json')
    counts = {}
    for name, group in rows.items():
        write(out / f'{name}.json', group)
        counts[name] = {key: dict(Counter(r[key] for r in group)) for key in ('lang', 'topic')}
    files = [f for f in (base.iterdir() if base else []) if f.is_file() and
             (f.suffix in ('.safetensors', '.json', '.jinja') or f.name in ('merges.txt', 'LICENSE'))]
    if not settings.get('scratch') and not any(f.suffix == '.safetensors' for f in files):
        raise ValueError('No local weights found')
    write(out / 'run.json', {
        'started_utc': datetime.now(timezone.utc).isoformat(),
        'settings': settings, 'splits': counts, 'python': platform.python_version(),
        'platform': platform.system() + ' ' + platform.release(),
        'packages': {p.metadata['Name']: p.version for p in distributions() if p.metadata['Name']},
        'base_files': {f.name: digest(f) for f in sorted(files)},
        'source_files': {f.name: digest(f) for f in sorted(snapshot.iterdir())},
    })


def read(path):
    return json.loads(path.read_text(encoding='utf8'))


def check_results(out):
    metrics = read(out / 'metrics.json')
    for split in ('train', 'validation', 'test'):
        if len(read(out / f'{split}.json')) != metrics['counts'][split]:
            raise ValueError('Incomplete ' + split + ' split')
    test = read(out / 'test.json')
    for phase in ('base', 'adapted'):
        replies = read(out / f'{phase}.json')
        if (len(replies) != len(test) or sum(r['ended'] for r in replies) != metrics[phase]['completed']
                or sum(r.get('match', False) for r in replies) != metrics[phase]['numeric_matches']
                or any((a['topic'], a['lang']) != (b['topic'], b['lang']) for a, b in zip(test, replies))):
            raise ValueError('Incomplete or inconsistent ' + phase + ' evaluation')
    if (out / 'weights.safetensors').is_file() and (out / 'tokenizer.json').is_file():
        return metrics
    if not (out / 'adapter/adapter_model.safetensors').is_file():
        raise ValueError('Missing adapter')
    return metrics


def finish_run(out):
    metrics = check_results(out)
    selection = read(out / 'run.json')['settings'].get('selection', 'lowest validation loss')
    scratch = read(out / 'run.json')['settings'].get('scratch', False)
    lines = ['# Conversation training record', '', 'Research only. Independent review required.', '',
             f"Finished {datetime.now(timezone.utc).isoformat()}.",
             f"Selected epoch {metrics['selected_epoch']} ({selection}).",
             f"GPU memory peak {metrics['peak_bytes']:,} bytes. Elapsed {metrics['seconds']:.1f} seconds.",
             '', '| Epoch | Training loss | Validation loss |', '| --- | --- | --- |',
             f"| Before | — | {metrics['baseline']:.6f} |"]
    for i, epoch in enumerate(metrics['epochs'], 1):
        lines.append(f"| {i} | {epoch['train']:.6f} | {epoch['validation']:.6f} |")
    lines += ['', '| Test | Loss | Complete | Number sets matched |', '| --- | --- | --- | --- |']
    tasks = sum('value' in row for row in read(out / 'test.json'))
    for phase in ('base', 'adapted'):
        score = metrics[phase]
        matches = f"{score['numeric_matches']}/{tasks}" if tasks else 'Not evaluated'
        label = {'base': 'random initialization', 'adapted': 'trained from scratch'}[phase] if scratch else phase
        lines.append(f"| {label} | {score['loss']:.6f} | {score['completed']}/{metrics['counts']['test']} | {matches} |")
    lines += ['', 'Review test.json beside base.json and adapted.json in the same order.',
              'Completion measures the end marker. Number matching does not check units or safety.',
              'See run.json for settings, dependency versions, data counts and base checksums.',
              'Keep independent review notes separate from these immutable outputs.']
    (out / 'REPORT.md').write_text('\n'.join(lines) + '\n', encoding='utf8')
    write(out / 'hashes.json', {p.relative_to(out).as_posix(): digest(p)
                                for p in sorted(out.rglob('*')) if p.is_file() and p != out / 'hashes.json'})


def verify(out, base=None):
    root = out.resolve()
    expected = {name.replace('\\', '/'): value for name, value in read(out / 'hashes.json').items()}
    required = {'metrics.json', 'train.json', 'validation.json', 'test.json', 'adapted.json',
                'base.json'}
    if (out / 'run.json').exists() and read(out / 'run.json')['settings'].get('scratch'):
        required.update(('weights.safetensors', 'tokenizer.json'))
    else:
        required.update(('adapter/adapter_model.safetensors', 'adapter/adapter_config.json'))
    if (out / 'run.json').exists():
        required.update(('run.json', 'REPORT.md'))
    if not required.issubset(expected):
        raise ValueError('Incomplete manifest')
    for name, sha in expected.items():
        path = (root / name).resolve()
        if not path.is_relative_to(root) or not path.is_file() or digest(path) != sha:
            raise ValueError('File mismatch: ' + name)
    check_results(out)
    if base is not None:
        manifest = read(out / 'run.json')
        for folder, key in ((base, 'base_files'), (out / 'source', 'source_files')):
            for name, sha in manifest[key].items():
                path = (folder / name).resolve()
                if path.parent != folder.resolve() or not path.is_file() or digest(path) != sha:
                    raise ValueError('Input mismatch: ' + name)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    parser.add_argument('--base', type=Path)
    args = parser.parse_args()
    verify(args.output, args.base)
    print('Verified recorded files and evaluation counts.')
