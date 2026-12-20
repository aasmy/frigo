# Frigo on Google Play

English copy for the on-device Android build.

## App name

Frigo

## Short description

Scan grocery receipts, track what you have and plan your next meal.

## Full description

Scan a grocery receipt to start your kitchen list. Check the names, quantities
and prices, then choose which groceries to save. You can also pick a receipt
from your photos or add a single item by hand.

See what needs using

Find food in your fridge, freezer, pantry or on the counter. Add the date
from the package or use an estimate to plan ahead. Choose whether to get
reminders about food coming due. An estimate cannot tell you if food is safe
to eat.

Decide what to cook

Browse a collection of recipes that shows which ingredients you have and
what you still need. Filter by time or food preferences, follow the steps
and add missing ingredients to your shopping list. Plan up to three dinners
and see which nights use the same groceries. Add an ingredient once and
check it off as you shop.

Ask about your kitchen

Use the shortcuts to find a grocery, check dates, review your shopping
list or choose a dinner. Open a recipe to see its ingredients and steps.
For supported raw foods, enter the edible weight in grams to see nutrition
estimates based on USDA FoodData Central. Typing short questions like
“Do I have eggs?” is available in beta.

Your kitchen works without an account. Receipt reading and kitchen answers
run on your device. Online food photos are off unless you enable them in Profile.

## Release notes

Start with a receipt or a single grocery. Review your kitchen, find a meal
that uses what you have and take a shopping list with you.

## Artwork

Use the square Frigo launcher artwork for `icon.png` at 512×512 in 32-bit
RGBA. Leave the corners square. The 1024×500 opaque RGB `feature.png`
pairs the Frigo wordmark and “From receipt to dinner.” with the cooking
illustration. Suggested alt text is “A cook stirs a pot of vegetables.”

Keep each reviewed folder with its own `SHA256SUMS.txt`. Verify the nine
files before upload, then check cropping in the store preview.

```powershell
./scripts/check_store_media.ps1 -Artwork path/to/artwork -Screenshots path/to/captures
```

## Capture guide for the release team

Use a fresh test kitchen with sample groceries, a fictional shop and no
personal information. Keep online photos off. Wait for animations to settle
and dismiss keyboards, alerts and unrelated notifications. Capture the
release build at 1080×1920. Export opaque 24-bit PNG files and compare
decoded pixels with the originals. Keep the captures outside source control.
Choose the vegetable omelette with **Another idea** for Home and leave the
breakfast bowl on Recipes. Use the sample receipt with a fictional store
name and leave unknown amounts unchanged. Discard this preview after capture.

| Order | Screen | Suggested alt text |
| --- | --- | --- |
| 1 | Home | A vegetable omelette uses three ingredients on hand and needs five more. |
| 2 | Receipt review | Nine items are selected. Bananas and chicken have no recorded amount. |
| 3 | Kitchen | Fridge items show quantities and days left. |
| 4 | Recipes | Meal ideas show cooking times and how many ingredients to buy. |
| 5 | Recipe | Tomato and spinach pasta lists tomatoes, spinach and olive oil on hand. |
| 6 | Shopping | Apples are checked off and two groceries remain on the list. |
| 7 | Ask Frigo | Six shortcuts cover meals, dates, shopping, grocery lookup, nutrition and planning. |

Recheck the text and screenshots against the signed build before upload.
See the [release checklist](STORE_RELEASE.md) for the other store assets
and privacy disclosures.
