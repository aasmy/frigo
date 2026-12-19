"""Evaluate an adapted reference using the same revision prompts and metrics."""
import argparse
from pathlib import Path

from experiment import digest, read, write
from focused_fit import Guard
from posttrain import LIMIT, atomic, grade, load_course
from review import check_files
from revision_check import result, verify


def check_base(files, base):
    if not any(name.endswith('.safetensors') for name in files):
        raise ValueError('Missing reference weights')
    for name, sha in files.items():
        if Path(name).name != name or digest(base/name) != sha:
            raise ValueError('Changed reference artifact '+name)


def check_capacity(available):
    if available < 5 * 1024**3:
        raise InterruptedError('Not enough free memory for the comparison')


def preflight(run, base, course, evidence):
    check_files(run)
    settings = read(run/'settings.json')
    if (settings['track'] != 'adapter' or settings['limit'] != LIMIT or
            not read(run/'metrics.json')['finished'] or
            settings['course'] != digest(course/'manifest.json')):
        raise ValueError('Invalid reference run or training course')
    for name in ('adapt.py', 'chat.py', 'posttrain.py'):
        if digest(Path(__file__).with_name(name)) != digest(run/name):
            raise ValueError('Changed generation code')
    report = read(evidence/'report.json')
    for name in ('cases', 'answers'):
        if report[name] != digest(evidence/(name+'.json')):
            raise ValueError('Changed independent evidence')
    rows = read(evidence/'cases.json')
    data, _ = load_course(course)
    verify(rows, data.values())
    if result(rows, read(evidence/'answers.json')) != report['results']:
        raise ValueError('Changed baseline scores')
    check_base(settings['base'], base)
    return rows, dict(run=digest(run/'hashes.json'), course=settings['course'],
                      evidence=digest(evidence/'report.json'), cases=report['cases'],
                      files={name: digest(Path(__file__).with_name(name)) for name in
                             ('adapter_revision.py', 'revision_check.py', 'adapt.py', 'chat.py',
                              'posttrain.py', 'answer_fields.py', 'repetition.py', 'boundaries.py')})


def evaluate(args):
    if args.output.exists():
        raise ValueError('Use a fresh output path')
    rows, inputs = preflight(args.run, args.base, args.course, args.evidence)
    if args.check_only:
        write(args.output, dict(inputs, count=len(rows), generated=False))
        print('Verified', len(rows), 'prompts. No model loaded.')
        return
    import torch
    from peft import PeftModel
    from adapt import replies
    from chat import load_base

    guard = Guard(args.output)
    guard.wait()
    check_capacity(torch.cuda.mem_get_info()[0])
    tok, base = load_base(args.base, compact=True)
    model = PeftModel.from_pretrained(base, args.run/'adapter', is_trainable=False,
                                      local_files_only=True).eval()
    args.output.mkdir(parents=True, exist_ok=False)
    write(args.output/'inputs.json', inputs)
    answers = []
    for row in rows:
        guard.next_check = 0
        guard.wait()
        [(text, ended)] = replies(model, tok, [row['messages']])
        answers.append(grade(row, text, ended, LIMIT))
        atomic(args.output/'answers.json', answers)
        if len(answers) % 6 == 0:
            print(len(answers), flush=True)
    scores = result(rows, answers)
    write(args.output/'report.json', dict(inputs=digest(args.output/'inputs.json'),
          answers=digest(args.output/'answers.json'), results=scores, generated=True))
    print(scores)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('run', 'base', 'course', 'evidence', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--check-only', action='store_true')
    evaluate(parser.parse_args())
