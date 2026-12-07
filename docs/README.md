# Risk Assessment Agent

Risk Assessment Agent takes one entity (a customer, transaction, loan application or counterparty) in a request, scores its risk by fixed rules, asks a language model to write the explanation, and queues the result as a proposal that an admin approves in the platform approval queue before it is stored in your project. It calls no external system.

For evaluators (sections 2 and 3), integrators (sections 1, 4 and 8) and operators (sections 5 to 7). Task walkthroughs are in the [usage guide](usage-guide.md); every route, field and error is in the [API reference](api-reference.md).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

You need these in place before you call the agent:

- The extension is installed and enabled in the project.
- An operator token with `PROJECT_EDITOR` or higher, held in `K9O_OPERATOR_TOKEN`. Reading needs `PROJECT_VIEWER`; erasing needs `PROJECT_ADMIN`.
- An admin who can open Approvals in the Console. Every assessment is a proposal, and nothing is stored or readable until that admin approves it.
- The `risk_assessments` collection exists in the project. The agent proposes into it and reads from it; the extension does not create it.
- Your values for `<gateway-url>` and `<project-slug>` (section 8).

The first route to call is `POST /subjects/assess`. It requires five fields: `entity_id`, `entity_type`, `attributes`, `trigger_reason` and `context_summary`. See [`POST /subjects/assess`](api-reference.md#post-subjectsassess) in the API reference for the types, ranges and errors. The call answers `200` with `status: "queued"`; after an admin approves the proposal in the platform approval queue, `GET /assessments/<assessment-id>` returns the stored record. Before approval that read answers `404` with `RISK_ASSESSMENT_AGENT_ASSESSMENT_NOT_FOUND`.

Set `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([Placeholders](#8-placeholders)), then make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Assess one entity. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/subjects/assess" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "entity_id": "cust-1001",
    "entity_type": "customer",
    "attributes": { "credit_score": 690, "debt_to_income_ratio": 0.32, "employment_years": 4, "annual_income_usd": 75000 },
    "trigger_reason": "customer.created",
    "context_summary": "New retail customer with two missed payments on a previous account."
  }'
```

Next: the [usage guide](usage-guide.md) and the [snippets](snippets/).

## 2. What it does and does not do

**Does**

- Scores one entity per call (`POST /subjects/assess`) or up to 25 per call (`POST /subjects/batch-assess`).
- Scores each factor of the entity's type by a fixed scoring function (threshold, range or lookup) over the request's `attributes`. No model is involved in the scores.
- Computes the overall risk score from 0 to 100 as the weighted sum of the factor scores, the risk tier from fixed bands, and a recommended action fixed by the tier (`low` approve, `medium` additional_review, `high` request_documentation, `critical` decline). It returns the factor breakdown it computed, a confidence from 0 to 1 (the share of factors scored, always 1 for a returned assessment) and a narrative of at most 600 characters.
- Asks the model once, only for the narrative. The model receives the computed result and is never asked for a score. The narrative must cite the three factors that contribute most by their ids; a narrative that does not returns `422` `RISK_ASSESSMENT_AGENT_NARRATIVE_CITATION_MISSING` and proposes nothing.
- Reads the entity's most recent approved assessments (up to 5) and gives them to the model, so the narrative can refer to the trend.
- Queues every assessment as a proposal. Nothing is written to `risk_assessments` until an admin approves it in the platform approval queue.
- Reads approved assessments back by id and as a score history per entity.
- Erases one entity's approved assessments on request (`DELETE /subjects/:subject_id/assessments`, `PROJECT_ADMIN`).
- Answers the platform's subject-erasure call (`POST /erasure`, platform only). The agent holds no email address and no platform user id, so it cannot match an erased subject to a document and erases nothing there. The answer says so: `deleted` 0 and `not_found` 1 (the one collection keyed by an entity id, `risk_assessments`). Erase an entity's assessments with the `DELETE` route above.

**Does not**

- Does not decide. The recommended action is advice; a person decides. "Reviewed" means an admin approved the proposal in the platform approval queue, not that a named compliance role did.
- Does not approve anything itself, at any tier. A `low` assessment is queued the same way as a `critical` one.
- Takes the entity's data in the request body. It does not read the entity from a collection, call an enrichment service or receive a webhook.
- Does not apply risk rules you define. It has no factor list, weights, scoring functions or tier thresholds to configure yet: it ships the default factors in section 2a and fixed tier bands, and every input must carry the fields they read.
- Does not retry a narrative that fails the citation check. You call again.
- Does not re-assess on a schedule or raise score-change alerts. You call it when you want an assessment.
- Writes no audit events unless the audit switch is on; then each model call tries to emit one, and the platform stores none yet.
- Does not add Console pages. It has no dashboard, review queue or history view; approval happens in the Console's Approvals page, which belongs to the platform.
- Does not choose its model from the request. The model is the `default_inference_model` install setting (`phi-3-mini` until you change it).
- Does not remove pending proposals. A checker's rejection removes a pending proposal.

### 2a. The default factors and bands

| Entity type | Factors (id: field, weight, scoring function) |
|---|---|
| `customer` | `credit_score` 40: range 300 (100) to 850 (0). `debt_to_income_ratio` 30: range 0.1 (0) to 0.6 (100). `employment_years` 15: range 0 (80) to 10 (0). `annual_income_usd` 15: threshold 40000, below 70, at or above 20. |
| `loan_application` | `credit_score` 35, `debt_to_income_ratio` 25 (as above). `loan_to_value_ratio` 25: range 0.5 (0) to 1.0 (100). `employment_years` 15 (as above). |
| `transaction` | `amount_usd` 30: range 100 (0) to 10000 (100). `payment_channel` 20: lookup `card_present` 10, `card_not_present` 50, `bank_transfer` 40, `crypto` 90. `destination_country_risk` 30: lookup `low` 10, `medium` 50, `high` 90. `account_age_days` 20: range 0 (90) to 730 (0). |
| `counterparty` | `jurisdiction_risk` 35: lookup `low` 10, `medium` 50, `high` 90. `years_in_operation` 20: range 0 (80) to 10 (10). `adverse_media_hits` 25: range 0 (0) to 5 (100). `ownership_transparency` 20: lookup `transparent` 10, `partial` 50, `opaque` 90. |

A score is 0 (no risk) to 100. A range is linear between its two ends and clamped outside them; a threshold has two scores; a lookup is an exact, case-sensitive table and a value not in it is refused. A field that is missing or of the wrong kind (a number where the function reads a string, or the reverse) is refused with `422` `RISK_ASSESSMENT_AGENT_FACTOR_FIELD_MISSING`.

Scores are plain numbers, rounded half up to one decimal. The composite is the sum of each factor's score times its weight, divided by the total weight, rounded once at the end (the weights above add up to 100). Each row's `contribution` is rounded the same way on its own, so the rounded contributions can differ from the composite by up to 0.1 per factor. The tier comes from the composite: `low` from 0 up to but not including 30, `medium` from 30 up to 60, `high` from 60 up to 85, `critical` from 85 to 100; a composite exactly on a boundary takes the upper tier.

## 3. Requirements

| Need | Detail |
|---|---|
| Operator token | A token for a project operator. `PROJECT_EDITOR` to assess, `PROJECT_VIEWER` to read, `PROJECT_ADMIN` to erase. Routes accept no other credential. |
| Approver | An admin approves each proposal in the platform approval queue. |
| Grants | The manifest requests `documents propose`, `documents read` and `documents delete` on `risk_assessments`, and `ai generate`, used with `phi-3-mini` and `mistral-7b`. It requests no write grant, no file, user or webhook access. |
| Model | `phi-3-mini` unless the install settings choose `mistral-7b`, served by the gateway. `llm.compatibility` lists `phi-3-mini` and `mistral-7b`. |
| Network | None. The agent calls no host of its own. |
| To run the snippets | `curl`. |

## 4. Install and configure

Installing needs no input. The agent has three install settings, all with defaults (below); changing them needs `PROJECT_ADMIN`.

The model writes only the narrative. Every assessment asks for the install's default model (`phi-3-mini` until changed) with temperature 0.15 and at most 768 output tokens. No request field changes this.

| Setting | Type | Default | Effect |
|---|---|---|---|
| `inference_models_allowlist` | list of `phi-3-mini`, `mistral-7b` (up to 2) | `["phi-3-mini"]` | The models an assessment may call. If the default model is not on it, or the list is empty, assess and batch-assess answer `409` and send nothing to the model. |
| `default_inference_model` | `phi-3-mini` or `mistral-7b` | `phi-3-mini` | The model that writes every narrative; the stored assessment names it. |
| `audit_inference_execution_enabled` | boolean | `false` | When on, each model call tries to emit one audit event (model, outcome, tokens used; no entity data). The platform stores none yet; a refused emit adds `audit: "failed"` to the answer and changes nothing else. |

The settings are read on every assess and batch-assess request. If they cannot be read, or one is not valid, the request answers `503` and nothing is sent to the model. A value in a request body never changes a setting.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| Assess answered `200` with `status: "queued"`, but the read answers `404` | The proposal waits for an admin to approve it. | Approve it in the platform approval queue, then read again. |
| `score-history` returns `points: []` | No assessment of that entity is approved. | Approve the pending proposals; check `subject_id` matches `entity_id`. |
| `422` `RISK_ASSESSMENT_AGENT_MODEL_OUTPUT_INVALID` | The model's answer was not the JSON `{ "narrative": "..." }` or the narrative was empty. Nothing was proposed. | Send the call again. |
| `422` `RISK_ASSESSMENT_AGENT_NARRATIVE_CITATION_MISSING` | The narrative did not cite the three factor ids with the largest contribution. Nothing was proposed. | Send the call again. The score is the same each time; only the narrative varies. |
| `422` `RISK_ASSESSMENT_AGENT_FACTOR_FIELD_MISSING` | `attributes` lacks a field the entity type's factors read, or it has the wrong kind. No model call was made. | Add the fields named in `error` (section 2a). |
| `502` `RISK_ASSESSMENT_AGENT_INFERENCE_FAILED` | The model call failed. | Send the call again. |
| `502` `RISK_ASSESSMENT_AGENT_WRITE_FAILED` | The gateway did not answer the proposal as pending. | Send the call again. If it repeats, check the extension's `documents propose` grant on `risk_assessments`. |
| `502` `RISK_ASSESSMENT_AGENT_HISTORY_FAILED` | The prior assessments could not be read. | Send the call again. |
| `409` `RISK_ASSESSMENT_AGENT_ERASE_QUEUED` | A project approval policy queued the deletion. Nothing was deleted. | Approve the queued deletion or change the policy, then call again. |
| `502` `RISK_ASSESSMENT_AGENT_ERASE_FAILED` | The removal stopped part-way. | Call again. Deleted records stay deleted. |
| Batch has `not_started` above 0 | The batch ran out of its 25 s budget. | Send those entities again. |
| `400` `K9O_VALIDATION_ERROR` | A field is missing or out of range. The `error` text names the field. | Fix the field. |
| The gateway refuses the call before the agent runs | The token's role is below the route's role. | Use a token with the role in section 3. |

## 6. What it stores and where it sends data

**Stored.** An approved assessment is a document in the project's `risk_assessments` collection. The extension declares no table and no migration of its own. The agent proposes into this collection and reads and deletes from it. Fields:

| Field | Type |
|---|---|
| `assessment_id` | string (UUID) |
| `entity_id` | string, 1 to 128 characters |
| `entity_type` | string, one of `customer`, `transaction`, `loan_application`, `counterparty` |
| `trigger_reason` | string, 1 to 200 characters |
| `overall_risk_score` | number, 0 to 100 |
| `risk_tier` | string, `low`, `medium`, `high` or `critical` |
| `factor_breakdown` | array of `{ factor, label, score, weight, contribution }`, computed by the agent |
| `recommended_action` | string |
| `risk_confidence` | number, 0 to 1 |
| `rationale` | string, at most 600 characters; the model's narrative |
| `risk_model` | string, the model that wrote the narrative |
| `risk_at` | ISO 8601 timestamp |

The agent does not store or send the entity's `attributes`, and does not store `context_summary`. It sets no retention period: a record stays until the erase route or a project admin removes it.

**Erasing a person's data.** Assessments are keyed by the entity id you chose, not by an email address or a platform user id, so the platform's subject-erasure process cannot find a person's assessments by itself. When it runs, it calls `POST /erasure`; the agent answers `status: done` with `deleted: 0` and `not_found: 1`, so the receipt shows that nothing was matched. Erase each entity of that person with `DELETE /subjects/<entity-id>/assessments`. Pending proposals sit in the platform's approvals queue until an admin approves or rejects them.

**Sent.** Each assessment sends one prompt to the gateway's model call (`ai generate`): the entity id and type, the trigger reason, the first 800 characters of `context_summary`, the computed score, tier and factor rows (id, label, score, weight, contribution) and, for up to 5 prior approved assessments, their time, tier and score. The agent contacts no other host.

## 7. Limits

| Limit | Value |
|---|---|
| Entities per batch | 25 |
| Model calls at once in a batch | 5 |
| Time budget for one batch | 25 s. No new entity starts once less than 8 s of the 25 s remain; entities not started return `not_started`. |
| `entity_id` | 1 to 128 characters |
| `trigger_reason` | 1 to 200 characters |
| `context_summary` | 0 to 2000 characters (the model sees the first 800) |
| Prior assessments the model sees | up to 5, newest first |
| Factors per assessment | 4 (the default set of the entity type) |
| Rationale | 600 characters, cut if longer |
| Score history `last_n` | 1 to 365, default 12 |
| Erase per call | up to 5,000 records (50 pages of 100); a larger entity needs a second call |
| Call rate | The agent sets none. |

## 8. Placeholders

Placeholders used in the docs:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your gateway. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `<assessment-id>` | The `assessment_id` returned by an assess call. |
| `<operator-token>` | Your operator token. Put it in the `K9O_OPERATOR_TOKEN` environment variable; the snippets read it from there. It is the access token from a Console sign-in or from CLI device login. A personal access token is refused. |

Every route is under `<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api`.

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | The value of `<gateway-url>`. |
| `K9O_PROJECT_SLUG` | The value of `<project-slug>`. |
| `K9O_OPERATOR_TOKEN` | An operator token for the project. |

## 9. Where to go next

- [Usage guide](usage-guide.md): send the first entity, approve it, read it back, run a batch, erase an entity.
- [API reference](api-reference.md): every route, field, setting and error.
