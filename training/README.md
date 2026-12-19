# Grocery categories

The item editor offers an optional category for unfamiliar names or uncertain
receipt rows. Selecting a category is a user action. A prediction alone never
changes inventory, freshness, food identity or storage. The classifier uses
English words and character sequences of length three and four. The app also
recognizes translated names through the existing grocery vocabulary.

## Data and reproduction

Source: U.S. Department of Agriculture, Agricultural Research Service,
[FoodData Central](https://fdc.nal.usda.gov/download-datasets/),
[public domain, CC0](https://fdc.nal.usda.gov/api-guide/). Use these archives
without extracting them. Checksums in foods.py pin the source files.

- [SR Legacy, April 2018](https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_csv_2018-04.zip)
- [Foundation Foods, December 2025](https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_csv_2025-12-18.zip)

Run from the project root with Python 3.13 and scikit-learn 1.9.0.

```
python -B training/categories.py path/to/legacy.zip path/to/foundation.zip
```

The training script maps eight broad grocery groups, skips ambiguous labels and
adds short forms. It selects the confidence cutoff on five folds grouped by the
first word, then refits on all 2,811 distinct training names. Evaluation uses the
same rounded weights and abstention rule as the app. No personal data is used.

| Evaluation | Correct / accepted | Coverage |
| --- | --- | --- |
| Grouped validation at 0.96 | 236 / 250 | 250 / 2,811 |
| Independent market acquisition descriptions | 251 / 251 | 251 / 2,354 |

The market set excludes exact normalized training names and duplicate inputs.
Many records are similar variants. Dairy accounts for 124 accepted examples
and no snacks were accepted. These numbers do not measure receipt OCR accuracy
or real-world performance. Uncertain inputs produce no suggestion. The score
is a selection threshold, not a calibrated probability of correctness.

## Food details

Run `python -B training/nutrition.py path/to/legacy.zip` to rebuild the
offline reference from the same SR Legacy archive. It contains 150 foods
with 229 lookup names. Each entry keeps the source record ID, raw flag,
energy (kcal), protein, carbohydrate and fat (grams) per 100 g edible portion.
The source record IDs are visible on item details. The classifier cannot
assign nutrient values. Generic references can differ from a specific brand.
