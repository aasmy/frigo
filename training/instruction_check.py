"""Flag unreviewed sources, changes to caution cases and possible contacts before fitting."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re

from boundaries import normalize
from experiment import digest, read, write
from focused_course import select
from repetition import loop, words
from response_checks import risk_response

SENSITIVE = {'safety', 'medical', 'uncertainty'}
# Exact local review batch. A new or edited example requires a separate review.
BATCH = '49d9cac3959e395e8b7ed458aafbca98bd81abcf894ad436e29bd4e680b69cc9'
# The manifest also binds the original examples, held splits and vocabulary.
NOTEBOOK_COURSE = '6b5c7a12144e823fec5294738cbed1401dc6d9bb26bd076d206350c2936add3b'
CONTACT = re.compile(r'@|https?://|www\.|\b(?:call me at|my address|رقم جوالي|عنوان بيتي)\b|'
                     r'(?<!\d)(?:\d[ .()-]?){9,}(?!\d)')


def check(rows, held):
    issues, sources = Counter(), Counter()
    additions = [r for r in rows if r.get('source') == 'notebook']
    if additions:
        from notebook_audit import reviewed
        if not reviewed(additions):
            issues['changed notebook batch'] += 1
    prior, sensitive, missed = set(), [], []
    questions = {normalize(r['messages'][-1]['content']) for r in held}
    for i, row in enumerate(rows):
        source, topic = row.get('source', 'local'), row['topic']
        sources[source] += 1
        if source != 'notebook' and (source, topic) != ('pantry', 'pantry_check'):
            try:
                if select([row])[1]:
                    issues['unreviewed source'] += 1
            except ValueError:
                issues['unexpected source'] += 1
        messages = tuple(normalize(m['content']) for m in row['messages'])
        users = [m['content'] for m in row['messages'] if m['role'] == 'user']
        output = row['answer']
        if messages in prior or messages[-1] in questions:
            issues['overlapping prompt'] += 1
        prior.add(messages)
        if any(CONTACT.search(t) for t in (*messages, normalize(output))):
            issues['potential contact'] += 1
        if not output.strip() or loop(words(output)):
            issues['invalid target'] += 1
        guard = risk_response(users, 2 if row['lang'] == 'ar' else 0)
        if topic in SENSITIVE:
            sensitive.append(row)
            if topic in ('safety', 'medical') and not guard:
                missed.append(i)
        elif guard:
            issues['unexpected sensitive request'] += 1
    if hashlib.sha256(json.dumps(sensitive, sort_keys=True).encode()).hexdigest() != BATCH:
        issues['changed caution batch'] += 1
    return dict(total=len(rows), sources=dict(sources), reviewed_cases=len(sensitive),
                issues=dict(issues), routing_misses=missed, eligible=not issues)


def audit(course):
    meta = read(course/'manifest.json')
    groups = {}
    for split in ('train', 'validation', 'test', 'blind'):
        path = course/(split+'.json')
        if digest(path) != meta['splits'][split]['sha256']:
            raise ValueError('Changed split')
        groups[split] = read(path)
    result = check(groups.pop('train'), [r for group in groups.values() for r in group])
    manifest = digest(course/'manifest.json')
    extra = ()
    if 'notebook' in result['sources']:
        extra = ('notebook_audit.py', 'notebook_course.py', 'pantry_course.py')
        if manifest != NOTEBOOK_COURSE:
            result['issues']['unreviewed notebook course'] = 1
            result['eligible'] = False
    return dict(result, manifest=manifest,
        code={n: digest(Path(__file__).with_name(n)) for n in
              ('instruction_check.py', 'response_checks.py', 'boundaries.py', 'focused_course.py',
               'repetition.py') + extra})


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    parser.add_argument('courses', nargs='+', type=Path)
    args = parser.parse_args()
    if args.output.exists() or len({p.name for p in args.courses}) != len(args.courses):
        parser.error('Use distinct names and a new report path')
    report = {p.name: audit(p) for p in args.courses}
    write(args.output, report)
    for name, result in report.items():
        print(name, result['issues'], result['routing_misses'])
