"""Verify the app's potassium table against USDA SR Legacy (April 2018).

Download the SR Legacy CSV archive from https://fdc.nal.usda.gov/download-datasets/
and pass its path as the sole argument. Use --create for a missing table only.
"""
import argparse
import csv
from decimal import Decimal, InvalidOperation
import hashlib
import io
import json
from pathlib import Path
from zipfile import ZipFile


SOURCE = "b80817294b8850530aaedf2e515c02593b1824f763a0ff356e5c2081643e6fd0"
FOLDER = "FoodData_Central_sr_legacy_food_csv_2018-04/"
DATA = Path(__file__).resolve().parents[1] / "assets" / "data"


def potassium_mg(ids, definitions, rows):
    fields = [(r["name"], r["unit_name"]) for r in definitions if r["id"] == "1092"]
    if fields != [("Potassium, K", "MG")]:
        raise ValueError("Unexpected potassium definition")
    result = {}
    for row in rows:
        key = row["fdc_id"]
        if key not in ids or row["nutrient_id"] != "1092":
            continue
        try:
            value = Decimal(row["amount"])
        except (InvalidOperation, TypeError) as error:
            raise ValueError(f"Invalid potassium amount for {key}") from error
        if (key in result or not value.is_finite() or not 0 <= value <= 100000
                or value != value.to_integral_value()):
            raise ValueError(f"Invalid or repeated potassium amount for {key}")
        result[key] = int(value)
    if not ids or result.keys() != ids:
        raise ValueError("Missing food IDs")
    return result


def records(archive, table):
    with archive.open(FOLDER + table + ".csv") as source:
        yield from csv.DictReader(io.TextIOWrapper(source, encoding="utf-8-sig", newline=""))


def extract(path):
    foods = json.loads((DATA / "nutrition.json").read_text(encoding="utf-8"))
    ids = {str(row[0]) for row in foods.values()}
    with path.open("rb") as source:
        if hashlib.file_digest(source, "sha256").hexdigest() != SOURCE:
            raise ValueError("Expected the April 2018 SR Legacy CSV archive")
        source.seek(0)
        with ZipFile(source) as archive:
            return potassium_mg(ids, records(archive, "nutrient"),
                                records(archive, "food_nutrient"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--create", action="store_true")
    args = parser.parse_args()
    table = extract(args.archive)
    encoded = (json.dumps(table, sort_keys=True, indent=2) + "\n").encode()
    asset = DATA / "potassium.json"
    if args.create:
        with asset.open("xb") as output:
            output.write(encoded)
    if asset.read_bytes().replace(b"\r\n", b"\n") != encoded:
        raise ValueError("Bundled potassium table differs from the reference")
    print(len(table), "verified potassium entries in mg per 100 g")
