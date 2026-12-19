"""Read a pinned USDA SR Legacy download without extracting the archive."""
import csv
import hashlib
import io
import zipfile
from pathlib import Path

SOURCE = 'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_csv_2018-04.zip'
DIGEST = 'b80817294b8850530aaedf2e515c02593b1824f763a0ff356e5c2081643e6fd0'


FOUNDATION = '3850de85effd6d9aa471f48aab2a76c20f9bc5feb3f2f52c8ce693f9cf75d52b'


def records(path, table, digest=DIGEST):
    data = Path(path).read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError('Unexpected dataset checksum for ' + str(path))
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        name = next(n for n in archive.namelist() if n.endswith('/' + table + '.csv'))
        with archive.open(name) as stream:
            yield from csv.DictReader(io.TextIOWrapper(stream, encoding='utf8'))
