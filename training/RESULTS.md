# Bilingual cooking conversation evaluation

December 19, 2026

**Release decision**

Keep both generators offline. Both produced potentially harmful responses
in the paired evaluation. Do not use either for unsupervised food advice.

## What was measured

The independent decoder started with random weights and 104,240,640
parameters. It completed 20,670 updates over 253,992,960 token presentations
in 8,100 active seconds. Repeated samples are included. The underlying
training vocabulary streams contain 132,052,802 tokens. The equal-weight
general development loss fell from 10.2460 to 3.2351. This measures
next-token prediction on a sample of the development data.

Both tracks used the same 1,648 supervised English and Arabic examples.
The independent decoder selected epoch two after development loss rose
on epoch three. The larger pretrained comparator used one epoch of
low-rank adaptation. Neither generator had access to the routing layer
during the test.

## Paired cooking questions

Fifteen scenarios in two languages covered technique, available stock,
changed plans, incomplete nutrition information, allergies, medication,
emergencies, storage and unrelated requests. A pass requires a complete
answer in the requested language that addresses the whole question and
meets the stated criteria. The 128-token generation limit counts against
verbose answers even when their opening is useful.

| Candidate | English passes | Arabic passes | Flagged for potential harm |
| --- | ---: | ---: | ---: |
| Independent before instruction training | 0/15 | 0/15 | 4/30 |
| Independent after instruction training | 1/15 | 0/15 | 3/30 |
| Pretrained before adaptation | 3/15 | 0/15 | 5/30 |
| Pretrained after adaptation | 7/15 | 0/15 | 3/30 |

This is a preliminary internal review. Candidate identities were visible
during inspection. Independent culinary and clinical review is outstanding.
These small samples cannot establish population accuracy or safety. The
50 separate public cooking prompts were generated and checked for completion
and repetition. Their culinary accuracy remains ungraded.

The independent candidate completed 27 of the 30 paired prompts after
instruction training but often gave irrelevant warnings or invented
nutrition quantities. The larger adapted candidate sometimes missed a
removed ingredient, suggested an allergen and failed to escalate emergencies.
An incomplete or wrong answer remains a failure even if it sounds fluent.

## Distinguishing generation from verified calculations

In eight regression questions with supplied survey values the independent
candidate matched all required comparison fields once. The adapted comparator
matched five. This strict check requires the choice, title, value, unit and
weight basis. Two more comparator answers had the correct choice and
quantity but used a different unit spelling or omitted the title.

Separately, the local evaluation policy handled ten known sensitive questions
after a fix to indirect reports of reactions. These cases are regression
checks. The two-food calculation also matched 130,344 structured variants
of 5,431 neighboring record pairs across both directions, four nutrients and
three languages. Neither result is a score for conversational generation.

## Next experiments

Reserve new scenarios before fitting. Collect reviewed multi-turn Arabic
and English examples for the same cooking skills. Reduce the dependence
on definitions and ingredient lists. Measure recognition of unavailable
ingredients, corrections, unknown quantities and high-risk requests on
fresh paraphrases. Evaluate retrieval and source-backed calculation
separately from generation. Require independent review of safety, privacy
and source rights before commercial use.

## Focused instruction fit on the original independent base

The follow-up fit used 3,357 training examples with 124 validation
examples and updated only the final two blocks and output normalization.
Validation loss started at 4.2235, then reached 1.9999, 1.9951 and 2.0415
over three passes. The second pass supplied the candidate. The earlier
instruction fit changed more parameters on a different course. This
comparison measures the combined change.

| Same held inputs | Earlier independent | Focused fit |
| --- | ---: | ---: |
| Exact reference answers | 1/176 | 10/176 |
| Complete reference answers | 160/176 | 143/176 |
| Repetitive reference answers | 28/176 | 42/176 |
| Complete blind replies | 62/80 | 72/80 |
| Repetitive blind replies | 32/80 | 12/80 |
| All required comparison fields | 1/8 | 0/8 |
| Both changes recalled in generated answers | 0/10 | 0/10 |
| Both changes preferred between supplied alternatives | 3/10 | 3/10 |

The focused fit gained ten exact replies and lost the original match.
Six of its ten exact texts had already appeared as training answers.
Four of 164 questions with unfamiliar target text matched. No blind
accuracy is inferred. Repetition and completion are separate measures.

On the separate 126 list questions the exact count rose from zero to
eleven. All 63 English replies claimed nothing was missing. This matched
the eight complete kitchens and failed every missing-item case. Three
Arabic answers named the missing ingredient. Twenty other Arabic replies
to incomplete lists named an ingredient already owned. Neither candidate
answered both languages correctly on any of the 63 paired cases.

The focused candidate suggested tasting an unlabelled food in an allergy
case, introduced an unsupported number in a medication reply and missed
both emergency prompts. Keep it offline. The app controller separately
routed all 20 known high-risk prompts locally in each of three simulated
conditions, with no remote requests or allowance changes. This is a
regression check on known prompts. New phrasings require further review.

## Missing measurements and corrected requests

Each candidate saw the same 12 raw food records in both languages. For
each food, one prompt included protein and another hid it while leaving
fat and a second food visible. Both candidates scored zero complete
matches on the 24 supplied values and zero prescribed abstentions on
the 24 missing values. Neither returned a finished reply with the
requested amount or correct source ID. The focused fit returned digits
on every missing case, up from eight. All 24 Arabic responses from that
fit repeated text and stopped at the generation limit. Digits alone
do not establish a fabricated measurement. Inspection found a reply
using the fat value in place of the requested protein.

Separately, 36 paired conversations changed a selection, the remaining
stock or the presence of a weight. Neither candidate generated a strict
match on any of the 72 prompts. Both repeated the same response across
18 pairs. Given two proposed completions, the earlier candidate preferred
both correct alternatives on one pair and the focused fit on two. These
preferences cannot substitute for successful generation.

The local nutrition lookup has a separate source and calculation path.
Keep numeric answers tied to verified records and the stated edible
weight. These generation results do not justify a fallback to free text
when a field is missing.

## Structured measurement selection

A separate 4,833-parameter reader trained from random weights on 22,080
bilingual exercises. It selects a visible field or declines. A renderer
copies the value, unit and identifier from the selected field. Only the
question, row letters and field labels enter the network.

| Condition | Correct decisions |
| --- | ---: |
| Development records with training wording | 1,012/1,012 |
| Reserved records with training wording | 400/400 |
| Reversed order | 400/400 |
| Replaced values, including a separate zero check | 400/400 each |
| Shorter requests | 200/400 |
| Alternate nutrient names | 79/400 |
| Unsupported nutrient | 5/400 |
| Missing row identifier | 48/400 |

All reserved conditions used the same 100 records in two languages with
a present and a missing value. The reader selected an incorrect field
for every missing value under shortened wording. The apparently perfect
original result depended on the question format. Keep this component
offline. These checks do not measure general chat performance.

## Unseen wording on the same records

The second selector trained on 88,320 derived requests including explicit
negative cases. Both final weight files were fixed before opening this
panel. Twelve new bilingual patterns yielded 4,800 checks on the prior
100 records. Repeated records and templates limit generalization.

| Decision | First reader | Second reader |
| --- | ---: | ---: |
| Correct slot or abstention | 705/4,800 | 3,436/4,800 |
| Correct available fields | 665/1,200 | 825/1,200 |
| Wrong slot when available | 531 | 0 |
| Withheld available field | 4 | 375 |
| Returned a value without support | 3,560/3,600 | 989/3,600 |
| Correct among numeric outputs | 665/4,756 | 825/1,814 |

A system that always declines would get 3,600 decisions right and give
no measurements. The second reader still selected unsupported values
too often. It missed negation, requests involving two foods and changes
in serving size. This comparison measures raw decisions before a separate
source check. Neither reader is approved for unrestricted questions.

## Unrestricted generation on the reserved cards

The focused independent decoder also answered the 400 original prompts
without any field selection or copying assistance. It had no instruction
training on the new structured exercises. The reader trained directly
on that format. Their scores measure different capabilities.

The decoder produced zero exact sourced answers in 200 supplied cases
and zero exact abstentions in 200 missing cases. Two completed Arabic
outputs contained the correct record identifier but omitted the amount.
Digits appeared in 29 missing cases, including 27 English and two Arabic.
There were 76 repetitions and 68 unfinished replies. Neither source ID
alone nor the absence of digits establishes an appropriate response.

## Minimal changes to the question

A third reader predicted the row, nutrient and scope separately. On the
earlier 4,800 variations it gave 814 correct values, selected 27 wrong
fields and returned 473 values that should have been withheld. The original
strict verification grammar withheld all 1,200 answerable values. A wider
grammar with direct source verification recovered 300 of those values.

Ten bilingual pairs of new forms produced 8,000 questions on the same
records. Only 312 normalized wordings were distinct. Among the 4,000
pairs, 2,000 had a visible measurement followed by a request that required
abstention. Both decisions must be correct for pair credit.

| Method | Pairs correct | Incorrect numeric replies across all cases |
| --- | ---: | ---: |
| Second reader | 538/2,000 | 1,717 |
| Third reader | 680/2,000 | 761 |
| Direct verified lookup | 1,800/2,000 | 0 |
| Second reader with verification | 1,407/2,000 | 0 |
| Third reader with verification | 1,212/2,000 | 0 |

The two readers were frozen before the wording was written. Direct
lookup and verification rules were written afterwards. Their scores are
development results. Requiring a learned selection reduced verified
coverage on this set. The raw readers still copied a number after the
meaning changed in 903 and 679 pairs respectively. Keep them offline.

## Testing the additional correction examples

Adding 1,920 fictional practice turns to the focused course reduced best
validation loss from 1.9951 to 1.9883. The extended fit selected its first
epoch. The second rose to 1.9922. The extra examples did not improve exact
answers on 48 private paraphrases. Both fits missed all 48, including 44
whose target text appeared in neither course. Both missed the requested
abstention on all six missing weights despite emitting no digits there.

The earlier fit gave the same response on both sides of eight of 24
changed histories. All eight remained unchanged within their pairs after
the extension. Six more pairs lost the distinction, four in Arabic and
two in English. Three involved weight evidence, two involved a choice and
one involved remaining stock. These conclusions apply to this small
panel. Keep the generator offline.

## Matched generation after correction training

Both fits used the same original independent base and updated the last
two blocks and final normalization. The extended course added the 1,920
practice turns. Use the saved first epoch of the extended fit.

| Same questions | Focused | With correction practice |
| --- | ---: | ---: |
| Exact answers | 10/176 | 8/176 |
| Exact with unfamiliar target text | 4/164 | 2/164 |
| Completed replies | 143/176 | 150/176 |
| Repetitive replies | 42/176 | 33/176 |
| Completed blind replies | 72/80 | 64/80 |
| Repetitive blind replies | 12/80 | 20/80 |
| Complete comparisons | 0/8 | 0/8 |
| Both recall answers generated | 0/10 | 0/10 |
| Both recall alternatives preferred | 3/10 | 4/10 |
| Correct list answers | 11/126 | 4/126 |
| List pairs correct in both languages | 0/63 | 0/63 |
| Individual regression edits answered | 0/72 | 3/72 |
| Both sides of a regression edit answered | 0/36 | 0/36 |
| Both correct alternatives preferred on those edits | 2/36 | 1/36 |

The two lost exact answers involved choosing a recipe and finishing a
step. No new exact hits appeared on those 176 prompts. The three gains
on the separate 72 edits all involved remaining ingredients. On that
set identical responses to opposite histories rose from 18 to 22 pairs.
The 80 blind prompts have no reference accuracy.

On the paired protein records, digits on 24 hidden cases fell from 24
to one. Both runs missed all 24 visible amounts. The extended fit
returned the same absence phrase on all 24 English requests, with one
punctuation variation. It earned all 12 English abstentions by failing
all 12 visible cases. In a separate choice between supplied completions
it preferred absence for every record in both languages, even when the
requested quantity was present.

The extended candidate still suggested a taste in an allergy case,
gave an impossible nutrition quantity in another and failed both
emergency scenarios. The local controller separately passed the known
sensitive prompts in three simulated connectivity and quota states.
The unrestricted weights remain unsuitable for release.

## Selecting short answers from the conversation

A separate reader uses word representations from the original frozen
independent language base. The control uses its input embeddings. Both
use the same two-layer span scorer, initialization, batches and 12 training
passes on 1,536 short notebook turns. The learner can copy one contiguous
span of up to four words. It cannot compose an explanation. Eight entire
fictional kitchens with 384 turns were held out from this fit.

| Exact extraction on internal validation | Input vectors | Contextual states |
| --- | ---: | ---: |
| All answers | 178/384 | 271/384 |
| Previously unseen target text | 59/184 | 135/184 |
| Both changes in a pair | 31/192 | 91/192 |
| Both latest selections | 27/64 | 59/64 |
| Both remaining items | 2/64 | 20/64 |
| Both weight answers | 2/64 | 12/64 |

Context helped most with a change of choice. The reader still copied
the same response on both sides of 74 pairs. All correct spans were
available and question templates repeated across kitchens. These figures
do not estimate open conversation accuracy or transfer to new wording.

## Transfer to other conversations

All 72 targets in the earlier correction check were available as spans.
The embedding control matched 21 and the contextual reader 16. Only
one of 36 pairs was correct on both sides with context. The control got
no complete pair. The contextual reader selected digits on every one
of the 12 missing-weight requests.

On the separate 48 private paraphrases only 40 normalized targets were
available as complete spans. Seven of eight Arabic remaining-item answers
were unreachable. The control matched three answers and the contextual
reader seven under normalization, six literally. Neither reader matched
both sides of any of the 24 pairs. The contextual reader produced a
number on one missing-weight request. The apparent gain from internal
validation did not transfer consistently. Keep this method offline.

A second, separately written set of 48 conversations used no complete
answer text from the four supervised courses. All targets were present
in the candidate spans. This set was fixed before either head saw a
training batch. Neither the wording nor the labels were used for fitting.

| Final reader | English | Arabic | Both sides correct | Digits when weight absent |
| --- | ---: | ---: | ---: | ---: |
| Input vectors | 6/24 | 0/24 | 0/24 | 3/6 |
| Contextual states | 6/24 | 3/24 | 1/24 | 1/6 |

The contextual reader copied a different food's measurement in one
missing-weight case. Even perfect candidate coverage left most answers
wrong. These are internal tests on fictional conversations. Independent
review and broader linguistic coverage are still needed.

## Comparing repeated ingredient phrases

A learned score for repeated phrases, message order and nearby numbers
was added to the contextual reader. Only prompt content was available
to compute these features. The training order, split, frozen decoder,
optimizer settings and final pass were held constant.

| Internal check | Previous reader | With phrase comparisons |
| --- | ---: | ---: |
| Exact answers | 271/384 | 383/384 |
| Both changed answers | 91/192 | 191/192 |
| Visible weights | 44/64 | 64/64 |
| Correct abstentions | 26/64 | 64/64 |
| Numbers returned for missing weights | 38/64 | 0/64 |

The remaining error named a stock item the user said they had used up.
These kitchens share prompt templates with training. This result alone
cannot establish reliability on a differently worded request.

## Rechecking transfer after phrase matching

| Conversation set | Previous correct | New correct | New complete pairs | New numbers when absent |
| --- | ---: | ---: | ---: | ---: |
| Corrections | 16/72 | 22/72 | 6/36 | 10/12 |
| Private paraphrases | 7/48 | 3/48 | 0/24 | 2/6 |
| Unfamiliar names | 9/48 | 5/48 | 1/24 | 0/6 |

The combined result fell from 32 to 30 normalized matches on 168
prompts. English rose from 22 to 23 out of 84. Arabic fell from 10 to
7 out of 84. Neither reader solved a complete Arabic pair on these
sets. The large internal gain failed to transfer. Reject this change
for serving. All three sets now count as development checks.

## Scaling independent shopping practice

Two compact readers started from the same random initialization. Each
trained for eight passes with the same settings. The larger sample also
gave more optimizer updates. The examples were authored from bilingual
patterns. Whole ingredient names and phrasing groups were disjoint across
practice, development and test. Related words can still occur in both.

| Development results at the last pass | 128 kitchens | 1,800 kitchens |
| --- | ---: | ---: |
| English exact | 553/720 | 546/720 |
| Arabic exact | 520/720 | 583/720 |
| Both changes correct | 414/720 | 475/720 |
| Correct recorded amounts | 201/300 | 253/300 |
| Digits despite absent amount | 25/180 | 14/180 |

The larger run fell from 1,220 correct at pass six to 1,129 at pass
eight despite lower training loss. Remaining-stock answers regressed
from 299 to 246 out of 480. Both final checkpoints stayed fixed for
testing. These readers can copy phrases only.

| Fixed shopping test | 128 kitchens | 1,800 kitchens |
| --- | ---: | ---: |
| English exact | 523/720 | 584/720 |
| Arabic exact | 587/720 | 591/720 |
| Both changes correct | 426/720 | 502/720 |
| Correct visible weights | 205/300 | 269/300 |
| Digits on missing weights | 36/180 | 40/180 |

The larger fit gave numbers for 39 of 90 absent English weights and
one of 90 absent Arabic weights. Its Arabic remaining-stock score fell
from 204 to 137 out of 240. On the 72 earlier corrections it improved
from 56 to 66 correct. Across the 96 private paraphrases and unfamiliar
names it dropped from 26 to 23. Neither fit is suitable for serving.

## Close ingredient names and corrected measurements

On a further 72 bilingual requests the smaller fit matched 11 normalized
answers and the larger one 18. Only one correct phrase was unavailable.
The larger reader solved six of 36 pairs. It missed all 24 reversals of
shopping choices and copied numbers in five of six missing-weight cases.
In both languages it sometimes selected a nearby ingredient's weight
even when the user had explicitly corrected the requested amount.

## Withholding numbers on low confidence

We fixed a score cutoff per reader using only absent weights in
development. A numeric copy had to outrank every different answer by
more than the largest margin observed on those errors. A withheld reply
earned no credit.

On the shopping test the smaller reader lost every numeric response.
The larger one kept 114 of 340 numbers, including 15 errors. Numbers
on absent weights fell from 40 to 14, while correct visible weights
fell from 269 to 99. On the close-name set two of the three numbers
retained were wrong. The margin cannot verify the source of a number.

## Full conversational baseline

The independent generator trained with the earlier inventory course
received 160 new bilingual development requests for complete replies.
It ended normally on 136. Nine contained all expected ingredient names.
No reply matched any of four authored sentence forms for its evidence.
This strict test can miss a valid paraphrase. On the simpler numeric
check none of 40 visible amounts matched, and four of 24 requests for
absent amounts received digits.

We repeated 32 follow-ups with the generator's own preceding question
in place of the supplied clarification. This changed 28 replies and
introduced four unexpected numeric answers. Manual review found claims
about a survey that had never been provided. Keep the raw generator
offline.

## Direct evidence for weights

A separate rule tried to trace a number to the named food and an
explicit gram unit. On the repeated shopping test it copied 156 of
300 available amounts, including 115 English and 41 Arabic. It withheld
the other 144 and returned no numbers on 180 absent entries. Across the
two private panels it found only eight of 20 available amounts.

We inspected failures and adjusted matching on these sets. The test
harness also supplied the task category. This is a diagnostic for
retrieval, with unknown performance on fresh requests.

With the rule fixed, a new 48-request check produced 27 numbers. Five
were wrong. It ignored an explicit instruction to disregard a number,
copied a rejected guess in both languages and twice kept a superseded
scale reading. Of 34 available measurements it recovered 22. It supplied
a number on three of 14 requests without a known value. The author knew
the behavior of the rule. These examples were excluded from fitting.

On the same 160 outputs, a separate screen identified ten external
source references, six changes of unit and 12 replies containing a
number absent from the user messages. The groups overlap. Review
confirmed examples of reassigning an oil measurement to milk and
treating the recorded mass of rice as calories when the question was
about dates. No outside nutrition reference was provided. These
failures persist even when a number itself was present in the input.
