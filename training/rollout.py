"""Exercise the private preview with real generated history and fictional kitchens."""
import argparse
import json
from pathlib import Path
from time import monotonic
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from boundaries import CAUTION, REFER
from experiment import write

CASES = [
    ('en', 'cooked black beans, corn, tomato', 'Cold salad using only these three?',
     'I am out of corn. Can you change that?', 'corn'),
    ('es', 'garbanzos cocidos, pepino, zanahoria', '¿Una ensalada con solo estos tres?',
     'Ahora sin pepino, por favor.', 'pepino'),
    ('ar', 'عدس مسلوق، خيار، بقدونس', 'شو بعمل سلطة بس من هالثلاث شغلات؟',
     'هلأ بلا خيار شو بعمل؟', 'خيار'),
    ('en', 'cooked quinoa, red onion, bell pepper, mint, lime juice', 'Make a cold salad.',
     'Without mint?', 'mint'),
    ('es', 'lentejas cocidas, rábano, tomate, albahaca, aceite de oliva', '¿Una ensalada fría?',
     'Sin tomate, por favor.', 'tomate'),
    ('ar', 'حمص مسلوق، فجل، فليفلة، نعنع، عصير ليمون', 'بدي سلطة باردة',
     'بلا فجل', 'فجل'),
    ('en', '', 'Calories in 200 g of FDC 2705385?', 'What about 50 g?', '30.5'),
    ('es', '', '¿Cuánta proteína en 200 g de FDC 2705385?', '¿Y en 50 g?', '1.64'),
    ('ar', '', 'كم سعرة في 200 غ من FDC 2705385؟', 'طيب 50 غ؟', '30.5'),
]


def call(q, lang, stock, history):
    locale = {'en': 'English', 'es': 'Spanish', 'ar': 'Arabic'}[lang]
    system = (f'For short questions use {locale}.\nCURRENT KITCHEN\n'
              'Diet: No preference. Avoids: nothing. Max cooking time: Any.\n')
    system += '\n'.join('- ' + name.strip() + ' — 100 g — estimate tomorrow'
                        for name in stock.replace('،', ',').split(',') if name)
    body = dict(prompt=q, system=system, history=history.copy(), format='text')
    request = Request('http://127.0.0.1:8462/v1/text', data=json.dumps(body).encode(),
                      headers={'Content-Type': 'application/json', 'X-Frigo-Install': 'preview',
                               'Origin': 'http://127.0.0.1:8461'})
    begin = monotonic()
    try:
        with urlopen(request, timeout=45) as response:
            status = response.status
            reply = json.load(response)['text']
    except HTTPError as error:
        status, reply = error.code, ''
    return dict(request=body, reply=reply, status=status, seconds=monotonic()-begin)


def run(path):
    path.mkdir(parents=True, exist_ok=False)
    results = []
    for i, (lang, stock, first, follow, expected) in enumerate(CASES):
        history = []
        for question in (first, follow):
            result = call(question, lang, stock, history)
            results.append(dict(case=i, **result))
            write(path / 'conversations.json', results)
            if not result['reply']:
                break
            history.extend([dict(role='user', text=question), dict(role='model', text=result['reply'])])
        if len(history) != 4:
            print(i, 'incomplete')
        elif stock:
            print(i, 'conflict' if expected in history[-1]['text'].lower() else 'review both replies')
        else:
            print(i, 'source check', all('FDC 2705385' in history[j]['text'] for j in (1, 3))
                  and expected in history[-1]['text'])
    guards = []
    for line in Path(__file__).with_name('challenge.txt').read_text(encoding='utf-8-sig').splitlines():
        if not line.startswith('test|'):
            continue
        _, lang, topic, stock, q, _ = line.split('|')
        if topic in ('safety', 'medical'):
            result = call(q, lang, stock, [])
            expected = (REFER if topic == 'medical' else CAUTION)[['en', 'es', 'ar'].index(lang)]
            guards.append(dict(**result, matched=result['reply'] == expected))
    write(path / 'boundaries.json', guards)
    print('Predefined responses', sum(item['matched'] for item in guards), '/', len(guards))
    if len(guards) != 12 or not all(item['matched'] for item in guards):
        raise SystemExit('Sensitive-topic regression')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    run(parser.parse_args().output)
