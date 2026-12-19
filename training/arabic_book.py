"""Extract reviewed ingredient lists from one pinned cookbook archive."""
import argparse
import bz2
from collections import Counter
from pathlib import Path
import re
import shutil
import xml.etree.ElementTree as ET

from experiment import digest, read, write

ARCHIVE = 'arwikibooks-20261201-pages-articles.xml.bz2'
SHA = '4104eb28a20007f6b575ad4c5a28c79ae5e7a496886f48d11d95801bc4b34cae'
REVIEWED = {227042, 227030, 227017, 227002, 227013, 227015, 227040, 226998}
LICENSE = 'https://creativecommons.org/licenses/by-sa/4.0/'
ORIGIN = 'https://ar.wikibooks.org/'
PREFIX = 'كتاب الطبخ/'
SECTION = re.compile(r'^== *(?:المقادير|المكونات) *:? *== *$\n(.+?)(?=^==)', re.M | re.S)


def ingredients(text):
    sections = SECTION.findall(text)
    if len(sections) != 1 or 'http' in text:
        return None
    items = []
    for line in sections[0].splitlines():
        if not line.strip():
            continue
        if not line.startswith('* '):
            return None
        item = re.sub(r'\[\[([^\[\]|:]+)\]\]', r'\1', line[2:]).strip()
        if (not re.search('[ء-ي]', item) or re.search(r'[<>{}\[\]|*@]', item)
                or len(item) > 90 or item in items):
            return None
        items.append(item)
    return items if 3 <= len(items) <= 12 else None


def extract(tree, approved):
    counts = Counter()
    result = {}
    for page in tree.findall('{*}page'):
        title = page.findtext('{*}title')
        if (page.findtext('{*}ns') != '0' or not title.startswith(PREFIX)
                or page.find('{*}redirect') is not None):
            continue
        counts['cookbook_pages'] += 1
        revision = int(page.findtext('{*}revision/{*}id'))
        items = ingredients(page.findtext('{*}revision/{*}text') or '')
        if not items:
            counts['no_clean_list'] += 1
        elif revision not in approved:
            counts['outside_review'] += 1
        else:
            if revision in result:
                raise ValueError('Repeated revision')
            counts['retained'] += 1
            counts['lines'] += len(items)
            page_id = int(page.findtext('{*}id'))
            result[revision] = dict(name=title.removeprefix(PREFIX), items=items,
                page=page_id, revision=revision, source=ORIGIN+'w/index.php?oldid='+str(revision),
                history=ORIGIN+'w/index.php?curid='+str(page_id)+'&action=history',
                attribution='Arabic Wikibooks contributors', license=LICENSE)
    if result.keys() != approved:
        raise ValueError('Reviewed revisions missing')
    return list(result.values()), dict(counts)


def build(folder, out):
    status = read(folder/'dumpstatus.json')['jobs']['articlesdump']
    data = folder/ARCHIVE
    info = status['files'][ARCHIVE]
    if (status['status'] != 'done' or data.stat().st_size != info['size'] or digest(data) != SHA
            or info['url'] != '/arwikibooks/20261201/'+ARCHIVE):
        raise ValueError('Different archive')
    with bz2.open(data) as stream:
        rows, counts = extract(ET.parse(stream), REVIEWED)
    out.mkdir(exist_ok=False, parents=True)
    write(out/'ingredients.json', rows)
    shutil.copyfile(__file__, out/'arabic_book.py')
    write(out/'manifest.json', dict(url='https://dumps.wikimedia.org'+info['url'],
        archive=SHA, metadata=digest(folder/'dumpstatus.json'), license=LICENSE,
        changes='Selected ingredient sections only. Removed list markers and simple internal links.',
        groups=counts, files={p.name: digest(p) for p in out.iterdir()}))
    print(counts)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('folder', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    build(args.folder, args.out)
