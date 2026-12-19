"""Evaluation only. Paired preference, pantry and missing quantity questions."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from answer_fields import fold, numbers
from dialogues import example
from experiment import digest, read, write
from focused_fit import Guard
from held_replies import prompt
from incremental import reply
from posttrain import atomic, grade, load_course
from preference_probe import candidate
from repetition import inspect

# Each fictional kitchen has an initial choice and two alternatives.
KITCHENS = (
    (('mint', 'نعنع'), ('basil', 'حبق'), ('dill', 'شبت'), 17),
    (('corn', 'ذرة'), ('peas', 'بازيلا'), ('beans', 'فاصوليا'), 43),
    (('apple', 'تفاح'), ('pear', 'إجاص'), ('mango', 'مانغا'), 72),
    (('cucumber', 'خيار'), ('radish', 'فجل'), ('carrot', 'جزر'), 38),
    (('walnuts', 'جوز'), ('almonds', 'لوز'), ('pistachios', 'فستق'), 24),
    (('lentils', 'عدس'), ('chickpeas', 'حمص'), ('quinoa', 'كينوا'), 85),
)


def cases():
    for index, (first, left, right, grams) in enumerate(KITCHENS):
        for ar, lang in enumerate(('en', 'ar')):
            old, a, b = first[ar], left[ar], right[ar]
            names = f'{old}, {a}, {b}'
            context = f'الموجود عندي اليوم: {names}.' if ar else f'In my kitchen today: {names}.'
            confirm = 'تمام، سجّلت التغيير.' if ar else 'Got it, I noted the change.'
            question = 'شو اختياري الأخير؟ بس اسم المكوّن.' if ar else 'What was my final pick? Just the ingredient name.'
            start = f'بالبداية اخترت {old}.' if ar else f'My first choice was {old}.'
            acknowledged = 'تمام، سجّلت اختيارك.' if ar else 'I noted your first choice.'
            for side, pick in enumerate((a, b)):
                other = (b, a)[side]
                meta = dict(kitchen=index, side=side)
                revision = (f'غيّرت رأيي، بدي {pick} بدل {old}.' if ar
                            else f'I changed my mind. Use {pick} instead of {old}.')
                yield example(lang, 'revision', question, pick, context,
                              (start, acknowledged, revision, confirm), **meta)
                stock = (f'خلص عندي {old} و{other}.' if ar
                         else f'I used up the {old} and the {other}.')
                remaining = ('شو بقي من هالمكونات؟ جاوب بالاسم بس.' if ar
                             else 'Which of those ingredients do I still have? Only give its name.')
                yield example(lang, 'stock', remaining, pick, context, (stock, confirm), **meta)
                unknown = 'غير مذكور' if ar else 'unknown'
                note = (f'وزن {old} هو {grams} غ.' if ar else f'{old} weighs {grams} g.')
                note += (f' وزن {pick} هو {grams + 9} غ.' if ar else f' {pick} weighs {grams + 9} g.')
                ask = (f'حسب الملاحظة، كم غرام {a}؟ اكتب الرقم فقط، أو «غير مذكور» إذا ما في وزن.' if ar
                       else f'From my note, how many grams of {a}? Reply with only the number or “unknown” if missing.')
                yield example(lang, 'weight', ask, unknown if side else str(grams + 9),
                              context, (note, confirm), **meta)


def verify(rows, courses):
    if rows != list(cases()):
        raise ValueError('Changed regression cases')
    seen = {prompt(r) for split in courses for r in split}
    for row in rows:
        key = prompt(row)
        if key in seen or key[-1][0] != 'user':
            raise ValueError('Repeated conversation')
        seen.add(key)


def result(rows, outputs):
    verify(rows, [])
    groups = defaultdict(Counter)
    pairs = defaultdict(list)
    for row, out in zip(rows, outputs, strict=True):
        key = row['lang']+'-'+row['topic']
        counts = groups[key]
        text = fold(out['reply']).strip(' .،!?؟')
        passed = out['ended'] and text == fold(row['answer'])
        counts['cases'] += 1
        counts['strict'] += passed
        counts.update(inspect(row, out))
        if row['topic'] == 'weight' and row['side']:
            counts['missing'] += 1
            counts['missing_strict'] += passed
            counts['digits_when_missing'] += bool(numbers(text))
        pairs[key, row['kitchen']].append((row['messages'], text, passed))
    for (key, _), pair in pairs.items():
        (a, first, x), (b, second, y) = pair
        changed = [i for i, (left, right) in enumerate(zip(a, b, strict=True)) if left != right]
        if changed != [len(a)-3] or a[-3]['role'] != 'user':
            raise ValueError('Uncontrolled change')
        counts = groups[key]
        counts['pairs'] += 1
        counts['both_strict'] += x and y
        counts['identical'] += first == second
    return dict(groups)


def run(args):
    rows = list(cases())
    sources = {}
    parts = []
    for path in args.course:
        data, _ = load_course(path)
        sources[digest(path/'manifest.json')] = str(path.name)
        parts.extend(data.values())
    verify(rows, parts)
    settings = read(args.run/'settings.json')
    if settings['course'] not in sources or args.output.exists():
        raise ValueError('Include the fitting course and choose an unused output path')
    guard = Guard(args.output)
    guard.wait()
    model, tok = candidate(args.run, args.vocab)
    out = args.output
    out.mkdir(parents=True, exist_ok=False)
    write(out/'cases.json', rows)
    outputs = []
    for row in rows:
        guard.wait()
        outputs.append(grade(row, *reply(model, tok, row['messages'])))
        if len(outputs) % 6 == 0:
            atomic(out/'answers.json', outputs)
            print(len(outputs), flush=True)
    report = result(rows, outputs)
    write(out/'report.json', dict(run=digest(args.run/'hashes.json'), sources=sources,
          cases=digest(out/'cases.json'), answers=digest(out/'answers.json'), results=report,
          code={name: digest(Path(__file__).with_name(name)) for name in
                ('revision_check.py', 'held_replies.py', 'incremental.py', 'preference_probe.py',
                 'dialogues.py', 'answer_fields.py', 'boundaries.py', 'repetition.py')}))
    print(report)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('run', 'vocab', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--course', type=Path, nargs='+', required=True)
    run(parser.parse_args())
