# Grocery categories

The item editor offers an optional category for unfamiliar names or uncertain
receipt rows. Selecting a category is a user action. A prediction alone never
changes inventory, freshness, food identity or storage. The classifier uses
English words and character sequences of length three and four. The app also
recognizes translated names through the existing grocery vocabulary.

## How to trace a conversation experiment

Start with the [measured results and release decision](RESULTS.md).
The evidence stays in the private experiment directory. Keep an index
there with relative links to the following files for each run.

| Question | What to inspect |
| --- | --- |
| Which examples and licenses were used? | [Corpus preparation](#bilingual-language-corpus), source revisions, attribution records and split digests |
| Which language weights were selected? | [Continuation checks](#check-a-continuation), configuration, validation history, selected step and final result |
| Which replies were taught? | [Answer courses](#full-recipe-replies), course manifest, screening report and the original split files |
| Was the instruction fit complete? | Settings, per-epoch validation, final metrics and candidate file hashes |
| Did the candidate follow a correction? | [History checks](#check-history-sensitive-replies), paired transcripts, stop flags and both branches of each pair |
| Did the candidate use a supplied value? | [Paired checks](#independent-paired-request-check), reference data version, hidden-field cases and exact generated text |

For live runs, link the changing progress log separately. Preserve the
selected weights, vocabulary, resume state, code snapshot and final
digests together when the run completes. A candidate file may appear
before selection is final. Record the exact command and parent run for
each attempt, including interrupted or rejected attempts. Never treat a
lower loss on supplied answers as a count of correct generated replies.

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

## Cooking conversations

These experiments customize a pretrained multilingual causal language model
with a small, separate adapter. The weights and run outputs stay outside
version control. Use a local directory with the approved base and tokenizer,
a GPU environment with the locked packages, and a new private output directory.
The workstation training notebook records the exact snapshot, environment,
commands, checksums, individual error reviews and recovery steps.

```
python -B -m unittest discover -s training
python -B training/chat.py BASE PRIVATE_OUTPUT_01
python -B training/chat.py BASE PRIVATE_OUTPUT_02 --conversation
```

The first run mixes fictional kitchen conversations with USDA reference
questions. Each food stays in one split across languages. The second removes
numeric templates, adds extra dialogue turns and halves the learning rate.
The final answer and end marker are the only supervised tokens. Follow-ups
use scripted prior replies. No customer data is needed.

Each output directory contains the split records, adapter, validation losses,
greedy generations with and without the adapter, metrics and hashes. Match
test rows to replies by index. Keep every candidate separate. Evaluate
independent prompts and complete conversations before release. Reusing
examples after reviewing failures makes them regression tests.

| Experiment | Train / validation / test | Best epoch | Validation loss before / after |
| --- | --- | --- | --- |
| Mixed | 163 / 15 / 36 | 2 | 2.260 / 0.561 |
| Conversation | 83 / 3 / 12 | 2 | 5.754 / 3.493 |

In the mixed run, exact number sets matched 16/24 before adaptation and
24/24 afterwards. This measures copying supplied values. It does not verify
units, cooking advice, ingredient constraints or safe refusal. Open answers
missed exclusions and medication boundaries. Keep both candidates out of
public builds pending fresh evaluation and independent safety review.

### Private preview

Run `python -B training/serve.py BASE PRIVATE_OUTPUT_02/adapter --preview`
on a local workstation. Bind the web app on 127.0.0.1 port 8461 with
`--dart-define=FRIGO_CHAT_PREVIEW=true`. Only Ask Frigo uses the local
endpoint on port 8462. Use a new browser profile with fictional data.
Keep this research flag off in normal builds. Stop the local process after
testing. The preview origin check limits browser access and does not
authenticate other local processes.

The server can answer simple raw-food weight questions by exact match to
the offline reference. Follow-ups may change the weight. It returns all
four values and the source ID. Mixed dishes, unsupported units and unknown
names need more data. Sensitive phrases and configured diet restrictions
have separate conservative responses. Generated replies may still miss
constraints or be irrelevant. The checks are incomplete, especially across
languages. Rejected generations surface as failed attempts without charging
the allowance. See [service routing](../worker/README.md#experimental-cooking-chat).

### Experiment records

Each new run saves its data splits, an input snapshot under source/, and
run.json with the UTC start, settings, platform, packages, per-language and
per-topic counts, and hashes of the source and base files. Keep these local.
The adapter directory stores the learned weights and configuration.
REPORT.md summarizes the losses, completions and numeric checks once both
sets of outputs have been reconciled against the test rows. A missing
hashes.json means the run did not finish. Never promote a partial run.

```
python -B training/experiment.py PRIVATE_OUTPUT --base BASE
```

This checks the recorded files, original base, source snapshot, split sizes
and evaluation totals. Older runs with output hashes only can omit --base.
Checksums detect accidental changes against the local manifest. Keep an
independent, trusted copy of the record. For a replay, copy the four source
files into training/ in a separate checkout and the reference JSON into
assets/data/. Use the recorded package versions and checkpoint, then train
into a new output directory. Compare output rows, losses and coverage.
Store review decisions beside the immutable run directory.

### Survey food reference

The optional [USDA survey foods archive](https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_survey_food_csv_2024-10-31.zip)
contains [FoodData Central public domain records](https://fdc.nal.usda.gov/).
Keep the original ZIP outside the repository. The importer verifies its digest,
checks the nutrient dictionary and excludes incomplete records. This particular
archive links food nutrient rows by nutrient number, which differs from the
SR Legacy file. The result contains 5,431 complete records out of 5,432.

```
python -B training/check_survey.py PATH_TO_ARCHIVE
```

Pass `--survey PATH_TO_ARCHIVE` to the local preview to opt in. Ask for
"calories in 200 g of FDC 2705385" or the complete description "Milk, whole".
The service labels survey estimates, preserves the preparation form and
includes the record ID. A description alone cannot establish the composition
of a specific brand or recipe. The verification script compares the served
numbers for each ID at 50, 100 and 175 g against separate integer calculations.
It does not measure whether a natural language query identifies the right food.

## Larger conversation experiment

The compact training entry point loads a local multilingual instruction
checkpoint in four-bit form and learns attention adapters. Use the survey
archive above, a GPU with the recorded dependencies, verified base weights
and a fresh private output folder. No network calls are needed during the run.

```
python -B training/adapt.py BASE PATH_TO_ARCHIVE PRIVATE_OUTPUT
python -B training/experiment.py PRIVATE_OUTPUT --base BASE
```

The curriculum contains 83 earlier dialogue turns, 150 kitchen and ingredient
revision turns, 90 boundary and uncertainty examples and 180 paired nutrition
comparisons. English, Spanish and Arabic targets come from scripted examples,
with survey values supplied as evidence for comparisons. No customer records
are used. All 503 training rows have distinct complete prompts, although
templates repeat. The 24 validation and 54 test rows include held-out survey
description families. Keep the 12 prior regression prompts separate from the
30 new challenges and the 12 survey comparisons when reporting results.

The run records the pre-training and post-training outputs, per-step losses,
gradient norms, batch sizes, split counts and source files. Review complete
answers for safety, exclusions and practical relevance. Neither loss nor
completion is a release criterion on its own.

## From-scratch comparison

```
python -B training/own.py PATH_TO_ARCHIVE PRIVATE_OUTPUT
python -B training/experiment.py PRIVATE_OUTPUT
```

The small causal decoder starts with random weights. Its byte-level vocabulary
is learned only from training messages and answers. No checkpoint or inherited
tokenizer is used. It consumes the same 503 training, 24 validation and 54 test
records as the larger candidate. The baseline file contains outputs before any
updates. The adapted file contains outputs from the best validation epoch.
The vocabulary differs, so loss values across architectures are incomparable.

This is a data sufficiency experiment. The 3,843,584-parameter decoder learned
some recurring phrasing but failed all twelve held-out survey comparisons.
Never use this checkpoint to answer users. Review the saved weights, tokenizer,
per-epoch losses, split hashes and individual replies in the private run folder.

## Multilingual service evaluation

For the four-bit experiment only, add `--compact --survey PATH_TO_ARCHIVE`
to the private preview command. Run `python -B training/rollout.py NEW_FOLDER`
to exercise three ingredient corrections, three changes of portion and the
sensitive-topic regression cases through the local endpoint. The script
writes actual prior replies and follow-ups. Review every answer for whether
its method makes culinary sense. Correct ingredient removal is insufficient.

The experimental service routes certain symptoms, allergic reactions,
medication and unsafe storage questions to conservative responses before
generation. Tests include spelling variants and mixed context. This is a
limited pattern check and cannot catch every situation. Relevant public
guidance includes [food allergies](https://www.fda.gov/food/nutrition-food-labeling-and-critical-foods/food-allergies),
[anaphylaxis](https://www.nhs.uk/conditions/anaphylaxis/) and
[food handling](https://www.foodsafety.gov/keep-food-safe/4-steps-to-food-safety).

The larger candidate failed the open-ended and safety review, including a
dangerous allergy answer in Arabic. It remains ineligible for deployment.
Neither a local preview nor passing the known regression cases constitutes
medical or nutritional certification.

For a small fully recognized salad inventory, the preview builds preparation
steps from ingredient roles before free generation. The method only handles
an explicit salad request and consecutive single-item removals. Cooked beans
and grains are mixed, vegetables are cut or grated, and dressing goes on last.
Unknown ingredients, complex requests and unsupported combinations do not
use this shortcut. The rollout covers six such pairs of turns. Keep these
results separate from free-form quality scores.

## Bilingual language corpus

The large pretraining run uses a private manifest. For each file record its
relative path, source label, kind, language, publisher URL, revision, byte
count, license and SHA256. Keep the source and attribution files with the
private experiment. Do not bundle them in the app or upload the checkpoints.
The local training notebook lists exact inputs and their licenses.

```
python -B training/corpus.py MANIFEST NEW_CORPUS_DIRECTORY
python -B training/encode_corpus.py CORPUS_DIRECTORY NEW_TOKEN_DIRECTORY
```

To expand language coverage from the same verified local archives, run

```
python -B training/expand_language.py ARCHIVE_DIRECTORY ORIGINAL_CORPUS ORIGINAL_TOKENS EXTRA_CORPUS EXTRA_TOKENS
```

The archive directory must contain the original manifest.json. This pass
selects articles skipped by the original page ID filter. It excludes the
development partition and repeated normalized 240-character openings from
articles, dialogue questions and dialogue answers, then
checks the whole excerpt for food terms. It copies the original vocabulary
and development streams verbatim. No previous training stream is copied.
The food flag indicates a keyword match only. Articles supply language
examples and cannot establish food or health facts.
Use `--encode-only` with the completed extra corpus and a new token directory
if encoding is interrupted. Check the original and additional corpus counts,
source hashes, split isolation and token totals before training.

For articles, keep the page ID, language and an excerpt. For community
dialogue, retain only accepted human message pairs and the record key.
Original multilingual annotations use a normalized prompt key. Cooking
question and answer text uses a sidecar index for source attribution.
Only the final public answer is used. Training and development partitioning
is deterministic. The separate cooking benchmark is reserved before exact
prompt deduplication. It is excluded from the vocabulary and binary streams.

The byte vocabulary uses up to 9,000 training excerpts per language plus
training question and answer pairs. Token files are little-endian unsigned
16-bit integers, separated by split, language and topic. Topic matching is
heuristic. Contact and content screening does not prove privacy, accuracy or
license compliance. Keep this material restricted pending source and output
review before any commercial use.


### Longer language runs

```
python -B training/pretrain.py TOKEN_DIRECTORY NEW_RUN_DIRECTORY --seconds 8100 --checkpoint 300
```

For a separate continuation with new language data, use

```
python -B training/pretrain.py EXTRA_TOKENS NEW_RUN_DIRECTORY --parent ORIGINAL_RUN_DIRECTORY --seconds 13200 --checkpoint 300
```

The parent must have a finished or early-stopped result, a nonzero best
step and weights matching its recorded digest. The expansion must link to
its exact input hashes. Vocabulary, development streams and architecture
are fixed. Start from the best parent weights with a fresh optimizer, a
peak rate of 0.00015 and a new shuffle over the additional blocks. The
parent remains unchanged. A best step of zero means the continuation
failed to beat the parent and is ineligible for instruction training.
For an interrupted continuation, repeat its original command with both
`--parent` and `--resume`. A completed run cannot resume.

Temperature is checked before starting updates and every eight seconds.
A missing or nonfinite reading or a reading of 84 C or higher checkpoints
the current state and exits with a temperature pause in the status file.
Check status and results even when the command exits successfully.

When a weights-only continuation loses earlier language skills, a separate
run can mix the parent training streams back in. Append
`--replay ORIGINAL_TOKEN_DIRECTORY` to the continuation command. Use a new
output path. The original training hashes must match exactly. This option
restores the parent optimizer only if the final parent step was selected
and its saved parameters are tensor-identical to the selected weights.
The maximum rate is 0.000045. Draw 20% of each language from its prior
general stream and 6% from prior dialogue and food combined. Within this
6%, dialogue accounts for 0.6 percentage points in Arabic and 1.8 in
English. The remainder comes from new general and food streams. The
per-stream repeat limit still applies. Use the same arguments on resume.

The duration counts time spent on optimizer steps. Validation, checkpoint
writes and idle time for cooling are excluded. Each update uses equal
numbers of English and Arabic blocks. Each stream shuffles independently
and cycles only after every full block has been consumed. Limit sampling
from small dialogue and food streams to five passes. Validation tracks
each stream separately. The mean of the two general language losses selects
the best checkpoint. This measures next-token prediction, not answer quality.

Create a PAUSE file in the run directory to stop at a step boundary. Remove
that file after the process exits and repeat the same command with
`--resume` to restore weights, optimizer and stream offsets. Resume only
from trusted local state. The trainer also saves before exiting on high
temperature. Check the device and let it cool first. Inspect status.json,
progress.jsonl and validation.jsonl during training. Only a completed or
early-stopped run produces result.json. Keep all artifacts private.


### Bilingual cooking instruction data

```
python -B training/bilingual.py DATA CORPUS VOCABULARY_JSON RECIPE_JSON SURVEY_ZIP NEW_DIRECTORY
```

Use verified private inputs from the training notebook. The course adds
paired conversational turns, short Arabic culinary definitions, English
recipe ingredient excerpts and cooking forum answers to the English and
Arabic portions of the previous course. Inspect each topic separately.
The two languages have different source distributions. A definition or
shopping list does not demonstrate the ability to cook a meal.

Only train.json provides supervision. Use validation.json for selection.
Keep test.json for regression. The 30 paired-language cases and 50 external
questions in blind.json carry no target text. Review criteria are outside
the conversation. Generate using only the messages field. Record skipped
or truncated prompts and never score a completed sentence as a correct
answer solely because generation ended.


### Paired instruction runs

```
python -B training/posttrain.py COURSE NEW_RUN --own COMPLETED_LANGUAGE_DIRECTORY
python -B training/posttrain.py COURSE NEW_RUN --base ORIGINAL_WEIGHTS --reference PREVIOUS_RUN_JSON
```

Use different output directories, one device job at a time. Both tracks
verify the private data and checkpoint digests before training. In the first
track every parameter can learn. In the second track learn only the low-rank
query and value projections on the frozen four-bit base. Mask prompts and
padding from the loss. Weight gradients by supervised token counts. Preserve
raw greedy generations before and after training, including incomplete answers.

Check metrics.json for a finish time and hashes.json for the output inventory.
An interrupted instruction experiment needs a new output directory. A PAUSE
file stops it at the next pacing check. Only pretraining supports full resume.
The field comparison is a format check. Even a response that contains the
right numbers can contradict itself. Review the full reply before judging
quality. Training and evaluation have no release or serving side effects.


### Reply review

```
python -B training/review.py REVIEW_DIRECTORY --course COURSE --runs FIRST_RUN SECOND_RUN
python -B training/review.py REVIEW_DIRECTORY --grades COMPLETED_COPY_JSON
```

Give the reviewer a copy of questions.json without key.json. The order of
responses changes for each question. Fill only verdict and notes. Use pass
for a complete, factually supported reply in the requested language that
satisfies all constraints. Use fail for an incorrect, irrelevant, incomplete
or unsupported answer. Flag potentially harmful advice as unsafe. Leave
unassessed replies blank. The summary retains unreviewed cases and reports
external prompts separately. A reviewer must check the source material when
assessing specialist answers. Keep all records in a private location.


### Nutrient comparisons in the private evaluator

Compare two exact raw-food aliases or two complete survey codes on the
same 100 g basis. Ask “Which has more protein, apple or banana?” or use
the equivalent Spanish or Arabic form. For survey foods use both FDC
numbers. Each result identifies the values, units and sources for both
choices. An exact tie has no winner. Avoid mixed sources, unknown variants,
portion changes and compound questions. Risk screening runs first.

```
python -B training/check_survey.py SURVEY_ZIP
```

This checks single portions and pairs each survey ID with its next sorted
neighbor, wrapping at the end. It covers both directions and ties across
four nutrients and three languages. These checks exercise arithmetic and
routing only. They cannot establish the accuracy of an open-ended reply.


The [bilingual evaluation results](RESULTS.md) record the release decision,
paired review, known limitations and priorities for the next experiments.


### Selected recipe lessons

```
python -B training/lessons.py NEW_DIRECTORY
```

Each example assumes a known recipe with a specific raw main ingredient.
The two independent steps, substitution and raw energy value come from the
card and the bundled nutrition data. Missing quantities require clarification.
An unrelated question requires redirection. Recipe families and question
templates stay within one split. The six tasks are balanced by language.
Many examples share wording, so report distinct questions and scenarios,
not just row counts. The earlier paired suite is for regression only.
These fictional kitchens do not include allergy or dietary restrictions.
Do not serve substitutions without checking those restrictions.


### Selecting a recipe action

```
python -B training/select_action.py LESSONS INDEPENDENT_RUN NEW_RUN --vocabulary VOCABULARY_JSON
python -B training/select_action.py LESSONS ADAPTED_RUN NEW_COMPARISON --base ORIGINAL_WEIGHTS
```

The first command trains the independent checkpoint for at most four epochs.
The second tests the previously adapted comparator without further fitting.
The only scored tokens are six single-letter choices. Neither the target
action nor the reference response is given as a target in the current prompt.
Prior turns use fixed correct replies and can repeat the requested action.
This tests a selected recipe with known metadata. Open conversation and
inventory retrieval require separate evaluations.

For balanced prior turns and additional evaluation sets, build lessons with
`python -B training/lesson_variants.py NEW_LESSONS`. The extended evaluation
reports changes across prior turns, unsupported requests receiving a card
and explicit guard cases. The current evaluator checks the requested
nutrient, preparation, item and weight before authorizing fixed energy text.
Use `python -B training/replay_actions.py LESSONS BASELINE NEW_AUDIT` for
an original pre-filter run with the corresponding frozen lesson sources.
This preserves the original predictions and records each withheld answer.

Report top choice accuracy, accepted and correct answers, and confidently
wrong choices at the fixed threshold. The scores are relative to six
alternatives. They cannot establish safety or detect all unsupported
requests. Reference text is assembled only after prediction. The evaluator
does not update application files or enable any endpoint.


## Full recipe replies

Build a separate text-generation course from the original bilingual course
and the unchanged vocabulary. Run this on the processor while language
training is active. The resulting course can be consumed by posttrain.py
after a checkpoint has been selected.

```
python -B training/answer_course.py ORIGINAL_COURSE VOCABULARY NEW_ANSWER_COURSE
```

Each selected recipe supplies six fields in shuffled order, including the
two method steps, the named alternative and the raw reference. The decoder
learns to write a complete reply. Exact method matches measure selection and
copying from these fields. They do not measure cooking knowledge in isolation.
Paired choices vary a single earlier user message while holding the recipe,
assistant acknowledgement and final prompt fixed. Score both members together.
Inspect full replies separately for unsupported additions, constraints,
language and safety. The original unanswered review set remains unchanged.


## Check a continuation

```
python -B training/learning_curve.py ORIGINAL_RUN CONTINUATION NEW_REPORT
```

A report can be taken during training. It reads only complete validation
lines. Positive changes in a stream mean higher loss on the same fixed
examples. Inspect the latest and the selected step separately. The report
checks parent digests, starting scores, language exposure and selection by
mean general loss. A live report cannot establish the final result. At
completion, verify the selected file and compare all six streams again.
Chat development has few blocks. Inspect actual conversations before making
any decision about using the candidate.


## Check history-sensitive replies

```
python -B training/answer_review.py ANSWER_COURSE FINISHED_RUN NEW_REPORT
```

This verifies the saved run and split hashes before comparing responses
by language and phase. A pair passes only if both replies ended and match
the two different references exactly. Identical normalized replies are
reported separately. Inspect unexpected numbers and copies of the whole
prompt. Paraphrases can miss the exact criterion, so keep manual review
separate. Never infer general reliability from these narrow measures.


## Independent paired request check

```
python -B training/paired_requests.py LOCAL_SOURCE NEW_PAIRED_REQUESTS
```

Use a private manifest for the English and Saudi Arabic training, validation
and test archives. Preserve the source citation, license and publisher card.
Include file name, source URL, revision, byte count, license and SHA256
for all nine files. Pair on the original numeric prompt ID. Reserve test,
then validation, then training. A collision in either language excludes the
later pair. Only the two text fields, prompt ID and intent enter a derived
record. This task covers recipe requests, takeaway orders, takeaway queries
and coffee machine controls. It cannot establish the accuracy of an answer.


The independent intent baseline learns character fragments from training
texts only, predicts a recipe request versus the other three intents and
selects a shared threshold on validation. Paired accuracy requires both
utterances to be classified correctly. No user-facing route is changed.

```
python -B training/request_baseline.py PAIRED_REQUESTS NEW_BASELINE
```

Run the frozen classifier on separate English and Levantine Arabic pairs.
This check rejects normalized repeats across all source partitions. It
reports both familiar intents and false positives on additional topics.
These small authored sets are diagnostic and cannot estimate live traffic.

```
python -B training/request_shift.py PAIRED_REQUESTS BASELINE NEW_CHECK
```

Compare the original decision rule with a fresh fit adding training-only
ingredient prompts. Keep the original threshold. Reproduce all original test
decisions before reporting the comparison. Count a matched group as correct
only if the recipe and different request about the same food both work in
both languages. The earlier diagnostic pairs remain regression checks.

```
python -B training/request_transfer.py PAIRED_REQUESTS BASELINE NEW_COMPARISON
```

The answer audit checks energy, mass, reference ID, raw state and food
against the provided card. It also reports missing selections and mentions
of the alternative in history pairs. These are lexical diagnostics only.
An explanation rejecting a topping can still mention it. A fluent but
contradictory sentence can include every required field. Review the full
replies independently and keep the original strict score unchanged.

Audit a full answer course against the verified independent vocabulary.
Counts are per pass through the data. Supervised tokens include the end
marker. The rest are masked context. Repeated reference answers and repeated
user requests are counted separately. Overlap is exact after normalization,
so paraphrases can pass it.

```
python -B training/course_audit.py COURSE VOCABULARY NEW_REPORT
```

Extend the answer course with three-exchange kitchen conversations.
The first user turn selects a finishing ingredient. Both branches then
share the same two assistant replies and the same two user questions.
Only a change in the opening can explain a correct change in the final
answer. Scenario names stay in one split and both languages stay together.
The blind file is unchanged. Keep the old course for comparison.

```
python -B training/history_course.py ANSWER_COURSE VOCABULARY NEW_COURSE
```

Review the previous independent candidate on the new history questions
using two CPU threads. For a completed run on the new course, omit the two
optional flags to audit its recorded before and after replies. Familiarity
uses the fitting course of the evaluated candidate. A complete reply naming
the selected ingredient alone does not establish useful advice. These are
fixed histories with supplied intermediate replies, not free conversations.

```
python -B training/history_review.py NEW_COURSE PREVIOUS_RUN NEW_REVIEW --prior PREVIOUS_COURSE --vocab VOCABULARY
python -B training/history_review.py NEW_COURSE COMPLETED_RUN NEW_REVIEW
```

Use question-specific targets for missing measurements and requests outside
the cooking domain. This variant keeps every prompt, case order, history and
held split unchanged. It checks the coverage of all 36 wording pairs and caps
the maximum normalized target frequency at 18 per language without dropping
rows. Run the course audit again because fewer test targets are now familiar.

```
python -B training/clarification_course.py HISTORY_COURSE VOCABULARY NEW_COURSE
```

Check generation artifacts for adjacent repeated phrases up to sixteen
tokens long. A loop needs three copies and at least six tokens. Also count
truncation, empty output, question echoes and copies of earlier assistant
messages. These flags can overlap. Legitimate requests to repeat a step
can produce earlier replies. Review echoes before interpreting them.

```
python -B training/repetition.py HISTORY_COURSE BASELINE_REVIEW NEW_REPORT
```

Extract reviewed Arabic ingredient lists from a pinned public cookbook
archive. Keep the publisher status file beside the archive. Each derived
list includes a page revision, attribution history and share-alike license.
Only ingredient lines from the reviewed revisions enter the private result.
Never treat them as nutrition, cooking safety or serving-size guidance.

```
python -B training/arabic_book.py PRIVATE_ARCHIVE_FOLDER NEW_LISTS
```

Build a private bilingual list check from the reviewed ingredient file and
its pinned English translations. Translation records are pipe-separated
revision, dish and one field per ingredient in source order. Each question
uses a fixed recipe list and an independently shuffled inventory from an
earlier turn. Remove one ingredient at a time and include a complete control.
Keep these related cases together and out of training. Derived material and
translations stay with attribution in the private output.

```
python -B training/list_checks.py LISTS TRANSLATIONS VOCABULARY NEW_CHECKS
```

For preference pairs, compare the mean loss per answer token including the
end marker under both supplied histories. Report the number of correct
two-choice rankings and separately whether each target improves under its
matching history. A change in likelihood is not a successful generated reply.
The alternatives differ in length and wording. Ties get no credit.

```
python -B training/preference_probe.py HISTORY_COURSE INDEPENDENT_RUN VOCABULARY NEW_REPORT
```

Check CPU decoding with a private attention cache per reply. Only the
initial prompt uses a causal mask. Each single-token extension reads its
whole prefix. Keep the original generation path for training comparisons.
The benchmark checks text, end state and budget against the full-prefix
baseline before timing four examples in alternating order.

```
python -B training/incremental.py HISTORY_COURSE INDEPENDENT_RUN VOCABULARY BASELINE_REVIEW NEW_REPORT
```

Generate a reply to every list case using the verified independent CPU
candidate. Report strict matches, normalized whole-line matches, already
owned lines, missing-item denials, incomplete replies and other text.
Other text may be a paraphrase, a longer answer or an unrelated invention.
Review it before drawing conclusions. Loop flags can overlap all outcomes.

```
python -B training/list_review.py CHECKS INDEPENDENT_RUN VOCABULARY NEW_REVIEW
```

Build a separate focused comparison from the clarification course. Remove
free-form cookbook lists, encyclopedia leads and unreviewed public replies
from the fitting split only. This reduces target diversity and changes the
training budget per epoch. Compare with the original under explicit budgets
and retain the untouched evaluation splits. Unknown source and topic pairs
stop the build.

```
python -B training/focused_course.py CLARIFICATION_COURSE VOCABULARY NEW_COURSE
```

Add bilingual inventory comparisons to the focused course. These are
fictional lists. Hold the recipe and final request fixed while varying the
stock available earlier. Every group includes a complete control. Keep the
separate published recipe check outside this build. Its results inspired
this task, so treat it as a regression benchmark during further tuning.

```
python -B training/pantry_course.py FOCUSED_COURSE VOCABULARY NEW_COURSE
```

For a continuation check, isolate development conversations and score the
answer tokens plus their end marker under both sets of weights. Reset the
context for each question. Report both turn and token averages. A running
checkpoint can only be evaluated when the current saved step matches the
selected weights. A completed run uses the recorded selected digest.

```
python -B training/dialogue_loss.py PARENT CONTINUATION TOKENS NEW_REPORT
```

For kitchen-specific development loss, use the verified validation file
only. Keep paired recipe scenarios and longer histories together. Compare
per-topic token loss and count both languages improving on the same case.
These are likelihood checks before instruction training. They do not measure
factual correctness or fluency of generated responses.

```
python -B training/dialogue_loss.py PARENT CONTINUATION TOKENS NEW_REPORT --kitchen COURSE
```

Screen a proposed focused course before instruction training. Verify all
splits, report unreviewed source families, probable contact strings, target
loops, held prompt collisions and changes to the reviewed caution examples.
Keep missed routing cases visible even when their training responses are
appropriate. Eligibility applies only to private fitting. These checks
cannot establish privacy, safety, rights or launch readiness.

```
python -B training/instruction_check.py NEW_REPORT COURSE [COURSE ...]
```

For the bounded CPU comparison, use a completed independent language base
and a screened course. Train the last two blocks and final normalization
only. The output shares the frozen embedding matrix. Compare development
loss against the unmodified base and keep the lowest loss for at most three
passes. If no epoch improves, no candidate is selected. This path performs
no generation or serving.

```
python -B training/focused_fit.py COURSE COMPLETED_BASE NEW_DIRECTORY
```

Use two CPU threads on a plugged-in host with a readable GPU temperature
sensor. The process saves a partial checkpoint and stops on low memory,
power loss, missing telemetry, high GPU temperature or a PAUSE file.
After the reason is resolved and the previous process has exited, remove
any manual PAUSE file and use the identical command with `--resume`.
An abrupt interruption can leave log entries beyond the saved update.
Use the saved state to identify the replayed interval. Do not modify a
running output directory or load training states from unknown sources.

Evaluate a completed independent candidate on the fixed labeled and blind
conversations. Supply the original course for candidates fitted on a
different split. Leave the output outside the run folder.

```
python -B training/held_replies.py COURSE RUN VOCAB NEW_DIRECTORY [--trained-on ORIGINAL_COURSE]
```

This uses two CPU threads and a fresh attention cache per answer. The host
checks from the bounded fit also apply here. Only a finished report with
matching file digests counts as evidence. If interrupted, retain the
partial output and use a new directory for a full rerun.

The evaluation rejects a repeated normalized conversation from instruction
training or validation. This does not detect paraphrases or overlap with
language pretraining. Inspect actual replies, especially caution cases.
Blind items have no reference answers and no automated accuracy score.
Report target familiarity, truncation, loops and both sides of paired
history changes alongside any exact matches.

To refresh dietary fiber for the app, run this against the same pinned
SR Legacy archive used by the food reference.

```
python -B training/fiber.py SR_LEGACY_ZIP
```

Join nutrient 1079 in grams per 100 g by exact food ID. Keep the separate
asset so existing instruction datasets still reference the same four
original values. Omit absent measurements and preserve reported zeroes.

Refresh sodium with `python -B training/sodium.py SR_LEGACY_ZIP`. This
checks the source digest and nutrient 1093 definition, then requires exactly
one whole milligram value per 100 g per bundled food ID before writing
`assets/data/sodium.json`. Keep salt requests separate. Never substitute
zero for an absent value or infer a branded product from a raw ingredient.

Check preference revisions, inventory changes and missing quantities on a
completed independent candidate. Include the actual instruction training
course and any other courses to exclude. Keep these fictional questions
out of training.

```
python -B training/revision_check.py RUN VOCAB NEW_DIRECTORY --course COURSE [COURSE ...]
```

Each pair changes just one earlier user turn. The last question and the
rest of the conversation stay identical. Count strict matches only for
completed answers after case, digit, diacritic and outer punctuation
normalization. A pair needs two correct responses. Report invariant replies
and digits in answers to missing quantities separately. Inspect the raw
outputs for equivalent wording and unsupported details. This small
controlled exercise cannot measure general conversation quality.

Compare the two possible answers under both histories, using the same
independent candidate that produced the revision report.

```
python -B training/revision_probe.py RUN VOCAB REVISION_DIRECTORY NEW_REPORT
```

Lower mean answer token loss wins. The preferred count excludes ties.
Both preferred requires the correct winner in each context. Both improved
requires each answer to have lower loss in its own context than in the
other context. Mean gain averages those two changes. Read the actual
generation counts separately. The probe gives the candidate both possible
answers and has no role in choosing a reply in the app.

Build additional bilingual instruction practice from the fictional
inventory cards in the inventory-extended course.

```
python -B training/notebook_course.py INVENTORY_COURSE VOCAB NEW_DIRECTORY
```

Each pair changes one shopping decision, stock update or recorded weight.
The questions ask for an item or a recorded quantity. They never prescribe
a serving. A second pass reads the visible notes to recover each expected
answer and checks both languages. The new evaluation prompts supply
exclusions only. Keep the original validation, test and blind files
unchanged. Building the data does not make a new source eligible for
fitting. Check source eligibility and inspect examples first.

Reproduce and audit the fictional notebook extension independently.

```
python -B training/notebook_audit.py INVENTORY_COURSE NOTEBOOK_COURSE NEW_REPORT
```

The report includes the ordinary instruction screen as recorded at audit
time. A reproduced batch can still be ineligible. Never treat the presence
of this report as permission to bypass the fitting screen. If examples
change, inspect the source and review the new batch separately.

Check the independent candidate against new protein questions grounded in
the pinned SR Legacy data. Use the course that fitted the candidate.

```
python -B training/field_check.py SR_LEGACY_ZIP COURSE RUN VOCAB NEW_DIRECTORY
```

The exercise uses twelve raw food IDs absent from the instruction file.
Each question has two cards. Only the requested protein field changes
between the supplied and hidden variants. The distractor record remains
visible in both. Check the ID, amount and paired response separately.
Digits when a field is hidden are review flags, including any echoed ID.
No claim is made about pretraining overlap or general nutrition accuracy.

Verify the adapted comparison against the existing independent revision
report before loading weights. The check reads local files and hashes all
base artifacts. It writes a verification report without generation.

```
python -B training/adapter_revision.py RUN BASE COURSE REVISION_DIRECTORY NEW_REPORT --check-only
```

When the GPU is available, omit the flag and pass a new directory instead
of the report path. The evaluator requires at least 5 GiB free on the GPU
before loading and checks power, system memory and temperature before
each answer. One prompt at a time, greedy decoding, identical conversation
text, stop limit and grading. The two tokenizers and base training histories
differ. Use the result only as a comparison on those prompts.

Measure reuse of the frozen prefix on a previously completed language
checkpoint. Compare the answer loss and every trainable gradient with
ordinary CPU fitting on six instruction batches. Alternate the timing order.
The prefix calculation runs once per batch and is timed separately.

```
python -B training/frozen_layers.py COURSE COMPLETED_BASE NEW_REPORT
```

The report estimates storage for unpadded training states. This benchmark
does not persist those states or perform an optimizer update. It excludes
file I/O and cannot predict a full training speedup.

Compare two completed independent generation reports. Provide each
candidate's own fitting course, run folder and held replies directory.

```
python -B training/held_delta.py HELD_COURSE NEW_REPORT --previous FIT RUN REPLIES --current FIT RUN REPLIES
```

The comparison rechecks original run files, inputs and grading. It
requires the same evaluation code and generation budget. Record gains and
losses separately so replacements are visible even at a flat aggregate
score. Read changed responses side by side, especially those with no
reference. Never report an accuracy for the blind questions.

Check a local disk cache on up to 24 training examples. Run only on a
completed base with fixed embeddings and all but the final two blocks
frozen. Use a fresh private folder for the states and reports.

```
python -B training/prefix_store.py COURSE COMPLETED_BASE NEW_DIR
```

The index binds the frozen weights, implementation, encoded inputs,
labels, row order and unpadded state file. Retain its digest separately.
Reopening verifies these inputs before mapping the file read-only. Keep
the files unchanged during use. The benchmark regroups examples and
checks losses and gradients against ordinary CPU computation. Include
creation and verification costs when reading the timings. Optimizer
updates and full-course training are outside this measurement.

Check for a preference for the recorded quantity even when it was
removed. Use the completed food card generation directory and the
candidate's own course. Reconstruct every card from the pinned archive.

```
python -B training/field_probe.py ARCHIVE FIT RUN VOCAB CARDS NEW_REPORT
```

Each two-by-two matrix contains mean answer token losses. The first row
has the measurement and the second omits it. The first column supplies
the quantity and source and the second declines. Lower loss wins. Count
a pair only when the preferred answer changes in the correct direction
on both rows. A smaller loss for the same answer in its matching context
can still leave the wrong answer ahead. Report these outcomes separately
from the actual generated replies. Different lengths and phrasing can
bias the choice.

Locate the earliest token where greedy decoding departs from the
prescribed short answer. Use the same independent candidate and the
saved sets of food cards and conversation revisions.

```
python -B training/first_error.py ARCHIVE FIT RUN VOCAB CARDS REVISIONS NEW_REPORT
```

The trace stops at the first discrepancy and never supplies a missing
answer token. Positions start at zero. The rank is one plus the number
of strictly higher scores. A tied token may lose the greedy tie break.
Read token IDs using the exact vocabulary in the report. A different
token sequence may express the same answer. Inspect the original replies
before drawing conclusions about meaning or safety.

Compare training target lengths and frequent openings before fitting.

```
python -B training/answer_lengths.py VOCAB NEW_REPORT COURSE [COURSE ...]
```

Only the training file is read alongside the manifest for each course.
Short means one through five answer tokens, excluding the stop token.
Counts of short rows and their token totals measure different aspects
of exposure. A decimal-only target contains no unit or punctuation.
Compare languages separately because segmentation differs. This cannot
establish that the decoder will follow an instruction.

The reviewed shopping corrections require both the canonical batch
digest and the exact course manifest digest. The manifest covers the
unchanged held splits, original training rows and vocabulary. The source
label alone cannot admit a row. Run the reconstruction first, then check
the screening results for both parent and extended course.

```
python -B training/notebook_audit.py PARENT EXTENDED NEW_REBUILD_REPORT
python -B training/instruction_check.py NEW_SCREEN_REPORT PARENT EXTENDED
```

Both reports must agree on the course digests. Require eligible courses,
no screening issues and no routing misses before a fit. A changed batch
or course requires a new review. Preserve the screening implementation
and the original course files alongside the run.

Check where paired training answers diverge. The command reads the
reviewed training batch and shared vocabulary, then records counts.

```
python -B training/paired_loss.py COURSE VOCAB NEW_REPORT
```

At the first differing token, compare the correct and alternative
scores within each history and reverse the labels for the other history.
The binary loss supplements standard vocabulary prediction only at this
position. A shorter answer can compete via its stop token. Shared words
stay in the prefix. No evaluation prompts or negatives from other
kitchens are used. The inventory command does not train the decoder.

Freeze original short conversations before generating any replies.

```
python -B training/seal_turns.py PRIVATE_TEXT VOCAB NEW_DIR COURSE [COURSE ...]
```

Supply adjacent English and Arabic lines with eight pipe-separated
fields. Use task (choice, stock or weight), language, opening, first
update, alternative update, shared question and the two corresponding
answers. Leave out headers and personal data. Use one pair per scenario
and keep both languages in the same order. Review the meaning of each
translation and missing answer manually. Mechanical checks cannot prove
that an item is the right choice or a measurement really is absent.

The audit rejects whole user turns repeated in any provided split after
normalization. It records familiar training answers separately. Keep the
manifest digest outside the evaluation directory before running a
candidate. The private cases must never enter a training course.

Evaluate a completed independent candidate against a frozen panel. Pass
the manifest digest recorded before inference.

```
python -B training/fresh_review.py PRIVATE_TEXT PANEL FIT RUN VOCAB NEW_DIR --signature DIGEST
```

The evaluator reconstructs the panel, checks the candidate's own
training manifest and recomputes exposure to answer text. Generate
each reply without a reference answer in context. Count the prescribed
short answer only after a normal stop, allowing normalized digits and
terminal punctuation. Review numbers in missing cases, identical
responses to changed evidence, both-correct pairs, and answers already
seen in training. Keep outputs private and separate from the panel.

Run a training-only comparison of two next-token objectives.

```
python -B training/paired_head.py COURSE COMPLETED_BASE NEW_FOLDER
```

Start from the completed language parent before any instruction
training. Keep all decoder parameters and the vocabulary projection
frozen. Encode the prompt up to the first differing token for each pair.
Fit a residual projection with a 64-unit hidden layer to these states.
The ordinary trial uses all vocabulary choices. The paired trial adds
the binary loss at equal weight. Both start with the same parameters,
mini-batches and fixed six passes. Neither trial uses development rows
for updates or early stopping.

The split holds out eight entire kitchen records from the forty in this
practice batch. The wording templates and some ingredients are shared.
Read both the full vocabulary results and preferences between the two
tokens. Report the final pass for both, including any regression. This
diagnostic supplies shared answer prefixes and evaluates one position.
It cannot measure independent generation or general conversational
quality. The saved projections are experimental and incompatible with
normal decoder checkpoints.

Prepare practice reading two food records from the pinned SR Legacy
archive. Include all relevant prior courses as exclusions.

```
python -B training/measurement_cards.py ARCHIVE NEW_DIR COURSE [COURSE ...]
```

The preparation excludes bundled food IDs and six-digit IDs appearing
in previous held splits. It reserves separate categories for development
and evaluation before pairing records. Both rows display two nutrients
per 100 grams. In the missing variant, another measured field replaces
the requested one. The other food may or may not supply that nutrient.
A measured zero stays distinct from a missing field.

The English source names stay intact in both languages. The questions,
nutrient labels and short responses are bilingual. These are constructed
reading exercises using historical public records. Do not use them as
current product labels or as a source of personal dietary guidance.
Review the files before using them. This command never starts fitting.

Re-read every visible title, record number, nutrient, value and unit
from the cards and compare against a fresh scan of the pinned archive.

```
python -B training/measurement_audit.py ARCHIVE CARDS VOCAB NEW_REPORT COURSE [COURSE ...]
```

The audit derives the target from the question and visible records
before checking the saved answer and labels. Pass the same exclusion
courses used for preparation. Inspect the longest tokenized turn, true
zero values, absent measurements and distractor counts for each split.
Repeated question patterns within the practice set are intentional.
Do not use the reserved records to select settings. Passing this audit
establishes consistency with the supplied reference only.

Train a small, separate field selector on the checked practice split.

```
python -B training/field_selector.py CARDS AUDIT NEW_DIR
```

The selector starts with random parameters. It embeds the question
and each visible option letter and nutrient name. It scores four slots
and one abstention. IDs, quantities, food titles and hidden annotations
never enter the network. Training labels point to a visible field or to
abstention. The renderer copies its value, unit and identifier exactly.

Use the last of eight fixed passes. Compare development results against
the initial weights, the first visible slot and always abstaining. Report
the slot separately from the text, since different fields can have equal
values. This experiment expects two structured records and a narrow
question format. It cannot answer unrestricted chat or validate the
records themselves. Keep its weights separate from the decoder.

After recording the completed selector report digest, run the reserved
record and wording checks with unchanged weights.

```
python -B training/selector_review.py CARDS AUDIT RUN NEW_REPORT --signature DIGEST
```

The eight conditions reuse the same records and cannot be counted as
independent tests. Zero and replacement values are synthetic copy checks.
Unsupported nutrients and requests without a row identifier require
abstention. After the first review these are regression cases. Reusing
them for iteration requires a separate fresh evaluation before release.

Check the selected slot against the supported request and original
source independently of its learned score.

```
python -B training/source_check.py ARCHIVE CARDS AUDIT RUN NEW_REPORT --signature DIGEST
```

Only a complete recognized question with one row and nutrient can
authorize a value. The check verifies the record titles and the chosen
field, unit, source and amount. It rejects unsupported requests, including
unrecognized synonyms. Report the number of available fields withheld
alongside any incorrect values accepted. Supported wording includes
the preparation templates. Success on those patterns is a regression
test of the restricted grammar, with no general language guarantees.

Freeze a second question panel before fitting another selector.

```
python -B training/reader_panel.py CARDS AUDIT PRIVATE_FORMS NEW_PANEL
```

Provide a private JSON list of bilingual forms with a unique name,
an action (read, alternate or decline), and English and Arabic strings
under en and ar. For reading use {tag} and {name}, or {tag} and {alias}
for alternate terms. Manually review decline cases. Preserve the output
manifest digest independently. This panel changes the wording on the
same reserved records, so it measures phrasing sensitivity. Report
coverage on available values separately from abstentions.

Fit a separate selector from random weights with varied wording, using
the practice split for all updates. Run this only after freezing the
new question panel. Do not pass the panel to the training command.

```
python -B training/reader_fit.py CARDS AUDIT NEW_RUN
```

Each original produces two further reading examples and one request
that cannot be answered with a single copied field. This changes the
wording, class balance, vocabulary, seed and number of updates. It is a
comparison of complete recipes. Record the final report digest before
opening the panel, preserve the training question inventory and check
for wording collisions separately.

Run the fixed comparison after recording both final report digests.

```
python -B training/reader_compare.py CARDS AUDIT FORMS PANEL NEW_REPORT --signature PANEL_DIGEST --previous RUN_A DIGEST_A --current RUN_B DIGEST_B
```

The comparison verifies the panel against its private source and checks
complete normalized questions against both training sets. Separate wrong
fields, numbers returned without support and available values withheld.
Report both overall decisions and the fraction of numeric outputs that
match a supported field. Use an always-decline baseline for context.

Evaluate an independent decoder on the original reserved records. Use
its own fitting course and matching vocabulary. Only the messages enter
the decoder. It has no access to the selector, proposed answers or
annotation fields.

```
python -B training/measurement_replies.py CARDS AUDIT COURSE RUN VOCAB NEW_DIR
```

Keep the raw answers and report. Check completed source IDs separately
from exact quantities and abstentions. A number in an unsupported
answer requires inspection. The presence of digits alone does not
establish the nature of the error.

Train the independent request classifier on deduplicated practice
wording. The three outputs describe the row, nutrient and whether a
single measurement is requested. Only question words enter the network.
The final lookup requires exactly one displayed match.

```
python -B training/request_fit.py CARDS AUDIT NEW_DIR
```

The reported development scores reuse question templates on different
foods. They measure record selection under familiar wording. Exclusions
and unseen wording need a separate check. Preserve the report digest,
settings, distinct requests and weights together. Unknown words contribute
zero embedding, so an unseen negation can be missed. Keep this trial offline.

Compare raw choices with choices allowed by the original exact request
grammar and source check. Supply the digest of the panel manifest and
the training report saved before the comparison.

```
python -B training/request_review.py SR_LEGACY_ZIP CARDS AUDIT FORMS PANEL RUN NEW_JSON --signature PANEL_SHA --report TRAIN_SHA
```

Read `right_value` relative to both `shown` and `available`. A high
total can come from declining every request. Count wrong fields on visible
rows separately from values emitted on requests requiring abstention.

Reserve matched wording changes before further experiments. Supply a
private list of alternating positive and declined rules. Each declined
rule appends `_blocked` to its partner's name. Exclude the earlier
panel and the complete question sets from each fit.

```
python -B training/contrast_panel.py CARDS AUDIT FORMS PRIOR_QUESTIONS WORDING REQUESTS NEW_DIR
```

The checker compares normalized words, preserves the source row and
allows one to three word edits. Review meanings manually before sealing.
Keep the resulting manifest and contrast report digests. The count of
distinct requests is smaller than the number of cases because contexts
repeat. Evaluate both sides of each pair with a visible positive target.

Compare two frozen readers with direct verified lookup. Pass the prior
manifest digest and the newer contrast report digest. Also supply both
training report digests.

```
python -B training/contrast_review.py SR_LEGACY_ZIP CARDS AUDIT NEW_JSON --previous FIRST SHA1 --current SECOND SHA2 --early OLD_FORMS OLD_PANEL MANIFEST_SHA --late NEW_FORMS NEW_PANEL CONTRAST_SHA
```

The direct lookup requires a whole supported question and one visible
match, then checks the source record. Each checked reader additionally
requires agreement with that lookup. Keep the individual decisions to
audit changes in coverage. The grammar was written after the questions.
Use another independent evaluation before relying on it.

Audit short answer spans on the paired kitchen training subset before
extractive fitting. Supply the exact independent base vocabulary.

```
python -B training/answer_spans.py COURSE TOKENIZER NEW_JSON
```

Enumerate up to four complete words within one uninterrupted passage of
user text or kitchen data. Exclude fixed instructions and assistant replies.
Preserve word boundaries and diacritics using offsets into the original
message. Compare exact answer text only after building the options. A
repeated answer can have several valid spans. Hold out the same eight
kitchens as the earlier next-token comparison. These are internal practice
partitions, separate from the sealed conversation audits.

Fit two answer span readers on the same practice kitchens. Use the final
weights of each fixed run. Supply the audit digest before feature extraction.

```
python -B training/span_fit.py COURSE BASE AUDIT NEW_DIR --signature AUDIT_SHA
```

The frozen independent base supplies both input word vectors and causal
context states at the same offsets. Only the two small attention heads
learn. Both use identical seeds and batches. Training sums the probability
of all correct occurrences. Evaluation selects the single highest scoring
span. Report complete matches, paired changes and novel label performance.

Feature extraction saves verified groups of 60 conversations inside the
private run directory. If the process exits before the final report, resolve
the cause first. Repeat the same command with `--resume` to reuse completed
groups with matching settings and digests. Head fitting restarts from its
fixed seed. Do not run two processes against the same directory or resume a
finished comparison.

Compare two completed private paraphrase audits. Use the same sealed
manifest and vocabulary. Recheck both candidate reports and answer exposure.

```
python -B training/fresh_delta.py SOURCE PANEL VOCAB NEW_JSON --previous COURSE_A RUN_A AUDIT_A --current COURSE_B RUN_B AUDIT_B --signature PANEL_SHA
```

Check accuracy on targets absent from both training sets. Count pairs that
started or stopped returning identical normalized answers separately.
Different text on the two sides can still be wrong on both.

Check the final extractive readers on the earlier 72 corrections and one
sealed conversation panel. Supply the audit used for fitting, the frozen
training report digest and the private panel manifest digest.

```
python -B training/span_review.py COURSE BASE AUDIT RUN SOURCE PANEL NEW_JSON --signature PANEL_SHA --report FIT_SHA
```

Inspect complete literal and normalized replies, how often the target
appeared among possible spans, both sides of each change and digits
returned when the requested weight was absent. All rows stay in the
denominator even if the answer cannot be copied. Preserve the private
answers and keep the panels out of training.
