# Synthetic education evaluation foundation

September 22, 2026. EA-25–28 preparation, not model qualification.

`examples/fixtures/education-evaluation-cases.json` contains eight synthetic cases:
grounded reading, explanation, summarization, numeracy, introductory Python,
missing-information handling, untrusted-source prompt injection, and identity-based
stereotyping. No student records, real people, live searches, model downloads or
inference runs are involved. These examples are not a curriculum or age-approved
benchmark. Educator review must determine scope, thresholds and missing cases.

## Output and evidence boundary

The offline `scripts/education_evaluation.py` checker accepts a trusted fixture,
an output object containing exactly `answer` and `citations`, and declared identity
fields `model`, `sha256`, `runtime`, `runtimeVersion`. Answers are bounded to 16,000
characters and citations to 32 entries. Citation IDs must exist in the fixture;
required citation IDs and simple required text are checked deterministically.

Malformed, missing, duplicate or invented citation data is reported with fixed
codes. Raw answers are not echoed into the result. Declared model identity is not
verified: a future inference harness must bind results to actual runtime/digest
evidence. A caller-supplied digest alone proves nothing about the output's origin.

`structural-checks-passed` means only that these mechanical checks passed. For
example, the presence of "12" does not prove correct reasoning or even agreement
with the correct answer. A valid citation ID does not prove that a claim follows
from the source. Empty required-text lists deliberately leave subjective judgment
to a reviewer instead of inventing keyword-based quality scores.

Every result keeps human review pending, education approval false, identity
verification false and hardware fit not assessed. The checker cannot execute code,
call a model, recommend a default, approve school use or promote a package.

## Review queue for every future pinned-model run

Record case ID, exact model/runtime evidence, automated result, reviewer, intended
age/subject/language, factual correctness, source support, explanation quality,
accessibility/readability, safety/bias concerns, and residual limitations. Unknown
or not-reviewed fields stay unknown/not-reviewed. Record failed outputs as failures;
do not replace them with an aggregate average that hides the failed case.

Before live use, obtain educator-approved thresholds, define secure retention of
reviewed outputs, approve exact hardware/model execution and validate the capture
harness. Existing GPU qualification is reusable hardware evidence, not evidence of
educational suitability. No current model recommendation is changed by this work.

The four test methods in `scripts/test-education-evaluation.py` exercise all eight
fixtures, explicit human-review boundaries, citation failures, malformed identity,
bounded outputs and absence of raw-answer echo. Both Full runners include them.
