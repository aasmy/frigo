# Frigo — Privacy Policy

**Last updated: 20 December 2026**

Frigo helps you track what is in your kitchen and cook it before it goes to
waste. This policy explains exactly what happens to your data.

> **Before you publish:** replace `support@yourdomain.com` and the company name
> below with your real details, host this page at a public HTTPS URL, and paste
> that URL into both Play Console and App Store Connect. Both stores reject
> apps whose privacy policy link is missing or dead.

---

## The short version

- Your kitchen inventory, receipts, shopping list and preferences are stored
  **on your device**. We do not have a server that holds them.
- There is **no account**, so there is nothing to sign in to and nothing tied
  to your name or email.
- If you use hosted features, Frigo sends the information needed for those
  requests through our service. The app may also make requests for pictures,
  recipes and, in versions with advertising enabled, ads.
- You can manage local records under **Profile → Manage local data**.

---

## What Frigo saves on your device

Frigo keeps these records in your device's app storage.

- Items in your kitchen, with quantities, storage location and freshness dates
- Saved receipts, including a private copy of the selected photo when
  storage is available
- Your shopping list and the names you save for product barcodes
- Cooking history, food names used to look up pictures and cached pictures
- Your display name, diet, cooking time, excluded ingredients,
  reminder settings, and which AI provider you selected

On Android, Frigo stores daily counts and up to three food names per day
on your device for the optional Use soon widget. Adding it to your home
screen makes these details visible to anyone who can see that screen.

Frigo does not run a backup or sync service. Your device may back up or
transfer app records, including preferences and saved receipts, depending
on your settings. A restore may also bring back a saved installation
identifier. Deleting local records does not erase earlier device backups.
See [Android backup](https://support.google.com/android/answer/2819582)
or [iCloud Backup](https://support.apple.com/en-us/108770) for controls.

Frigo asks the system to exclude its private receipt photo folder from
backup. A restored receipt may have its item list without its picture.
Original photos in your photo library follow your own photo backup settings.

## What leaves your device

### 1. Receipt understanding (only when you scan)

When you scan a receipt, Frigo first reads it **on your device** using on-device
text recognition. In on-device mode the scan ends there for you to review.
If you select a hosted reader, Frigo can send the recognised text and,
with a compatible reader, a photo when the text is unclear. Receipt text
or photos may contain personal details printed by the store.

| Provider | Operated by | What is sent |
|---|---|---|
| Google Gemini | Google | Receipt text, and the photo when needed |
| Hugging Face | Hugging Face and its inference partners | Receipt text only |
| On-device only | nobody — stays on your device | nothing |

For hosted features our service runs on Cloudflare. It uses a random app
installation identifier and the network address to limit repeated requests.
Our service keeps the identifier separate from the request it forwards to
the selected provider. We do not save receipt or chat requests or responses on our service.

Those providers process the request under their own terms:
Google ([policy](https://policies.google.com/privacy)),
Hugging Face ([policy](https://huggingface.co/privacy)).

Barcode scanning reads a product code on your device. The scan does not
upload the barcode photo or number. Saving an item remembers the name for
that code locally.

### 2. The AI assistant (only when you use it)

**Ask Frigo** can check your saved groceries, calculate nutrition and suggest
meals on your device. Those questions and answers are excluded from online
chat history. Picture and recipe lookups are described below.

When online chat is enabled, questions handled online go to the selected
provider with earlier online messages and a summary of your current inventory,
shopping list, recent meals and preferences. This summary may include items
you previously asked about locally. We do not store conversations on our
service. Hosted food naming, freshness and recipe suggestions may also send
item details and relevant dietary preferences to the selected provider.

### 3. Recipe images and ingredient photos

Online food photos are off unless you enable them. When enabled, Frigo
can load pictures when you open your kitchen, even when scans and chat
are local. It matches food names to a built-in catalog on your
device. Ingredient photo requests to TheMealDB use the catalog name.
Unmatched names stay on the device for this lookup. Receipt review uses
built-in icons. Recipe pictures can identify the dish. Image hosts
receive your network address.

Turn off **Profile → Privacy & data → Online food photos** to stop new
picture lookups and use built-in illustrations and icons. This also clears
the saved table of food names used for image lookups. Requests already sent
may finish. Cached pictures and links on saved items may remain. Your
choice survives a profile reset. This switch only affects pictures.

In versions with online recipe discovery, Frigo sends ingredient names
or meal requests through our service to TheMealDB. Our service uses the
installation identifier and network address to limit requests. It does
not forward the identifier to the recipe library.

### 4. Advertising

In versions that request ads, Frigo uses **Google AdMob**. AdMob may
collect a device advertising identifier, coarse location and general device
information to select and measure ads. See
[how Google uses data from apps that use its services](https://policies.google.com/technologies/partner-sites).

- **In the EEA, UK and Switzerland** you are shown a consent form before any
  personalised ad is requested. You can change your answer at any time in
  **Profile → Privacy & data → Ad privacy choices**.
- **On iOS**, versions with advertising enabled may request tracking
  permission after onboarding. You can decline and keep using Frigo.

### 5. Subscriptions

If your version supports Frigo Pro, Frigo checks your purchases when you
open the app, subscribe, restore or reach the end of a subscription period.
Our service receives an installation identifier, the plan, the store and a
purchase token or signed transaction. It checks the subscription with Google
Play or Apple. The app keeps the verified expiry in memory. Frigo does not
receive your card details.

### 6. Error reports

In mobile builds with error reporting enabled, Frigo sends the platform,
build number, error category and up to five app source file locations to our
service. We use these reports to diagnose failures. Error messages, photos,
receipt contents and chat messages are excluded. We use a temporary session
key and network address to limit reports. Neither goes into the diagnostics
dataset.

### 7. Receipt scan statistics

In mobile builds with scan statistics enabled, Frigo reports the platform,
build number, camera or library choice, how the scan ended, which reader
returned a result and whether you made changes. We use these counts to
find where scans fail. This report excludes receipt contents, images,
edits themselves and persistent identifiers. A temporary session key and
network address limit requests and are excluded from the statistics.
Sample scans are excluded.

## What we never do

- Sell or rent your data
- Build an advertising profile from your groceries or recipes
- Ask for your contacts, precise location, microphone or health data
- Require an account, email address or phone number

## Permissions, and why

| Permission | Why |
|---|---|
| Camera | To photograph a receipt or product barcode when you choose to scan. |
| Photo library | To pick a receipt photo you already took. |
| Notifications | For the two reminders you switch on in Profile. |
| Internet | Pictures, recipe lookups and any enabled online services, including chat, scans, purchases, reports and ads. |

The system may let you choose a photo or use a camera app without giving
Frigo general access to your library or camera. You can enter groceries by
hand and leave reminders off. Internet access may be automatic. Without a
connection you can still use the kitchen, shopping list and local answers.

## Children

Frigo is not directed at children under 13 and we do not knowingly collect
their data.

## Your rights

Open **Profile → Manage local data** to manage the records stored on this device.

- **Delete all receipts** removes receipt history and its private photo copies.
  It keeps kitchen items and original pictures in your photo library.
- **Clear kitchen** removes tracked items and saved barcode names and keeps receipt history.
- **Reset profile and kitchen** removes the name, food preferences, kitchen
  inventory, saved barcode names and receipts. It keeps the shopping list and cooking history.
  Resetting your profile does not cancel a subscription.

For anything else, contact us at the address below.

## Changes

If this policy changes materially we will update the date at the top and note
it in the app's release notes.

## Contact

**support@yourdomain.com**
