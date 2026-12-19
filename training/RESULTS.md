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
