# Risk Assessment Agent: usage guide

For integrators and operators. Each task starts from a project with the extension installed and ends in a result you can see. Do the tasks in order the first time. The [README](README.md) explains what the agent does and the [API reference](api-reference.md) lists every field and error.

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

Every snippet reads your operator token from `K9O_OPERATOR_TOKEN` and uses these placeholders:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your gateway. |
| `<project-slug>` | The slug of the project. |
| `<assessment-id>` | The `assessment_id` from an assess response. |

## Contents

0. [Create the collections](#create-the-collections)
1. [Send the first entity and read the proposal](#1-send-the-first-entity-and-read-the-proposal)
2. [Approve the proposal and read it back](#2-approve-the-proposal-and-read-it-back)
3. [Read an entity's score history](#3-read-an-entitys-score-history)
4. [Assess many entities in one call](#4-assess-many-entities-in-one-call)
5. [Change the facts about an entity](#5-change-the-facts-about-an-entity)
6. [Erase an entity's assessments](#6-erase-an-entitys-assessments)

A concept used throughout: every assessment is a proposal. The agent never writes to `risk_assessments` itself. An admin approves the proposal in the platform approval queue, and only then does the record exist for the read routes.

## Create the collections

An operator creates the collection before the first call; the extension never creates it. In the Console, open Data > Collections and create:

| Collection | Used for |
|---|---|
| `risk_assessments` | Assessment proposals (propose), approved records read back by the get and history routes (read), and the erase route (delete). |

Until it exists, every route that reaches it answers `409` `COLLECTION_MISSING`, with the collection name in `collection` and in `error`.

## 1. Send the first entity and read the proposal

**Goal.** Send one customer to the agent and see the score, tier and recommended action it proposes.

**Before you start**

- The extension is installed and enabled in the project, and the `risk_assessments` collection exists.
- You have an operator token with `PROJECT_EDITOR` or higher in `K9O_OPERATOR_TOKEN`.
- You know `<gateway-url>` and `<project-slug>`.

**Steps**

1. Call `POST /subjects/assess` with an operator token in the `Authorization: Bearer` header and a JSON body. See [`POST /subjects/assess`](api-reference.md#post-subjectsassess).
2. Put these five fields in the body: `entity_id` (1 to 128 characters), `entity_type` (`customer`, `transaction`, `loan_application` or `counterparty`), `attributes` (a JSON object holding the fields the entity type's factors read; the [README](README.md#2a-the-default-factors-and-bands) lists them), `trigger_reason` (1 to 200 characters) and `context_summary` (0 to 2000 characters, may be empty).
3. Read the `200` answer. Its fields are `assessment_id`, `entity_id`, `status`, `score`, `band`, `recommended_action`, `confidence`, `factor_breakdown`, `factor_contributions` and `narrative`; the reference describes each.

**Check.** `status` is `queued`, `score` is a number from 0 to 100 and `band` matches the score (`low` below 30, `medium` from 30 to below 60, `high` from 60 to below 85, `critical` from 85) and the `narrative` names the three factors with the largest `contribution`. Keep `assessment_id`: you need it in task 2.

**When it goes wrong**

- `400` `K9O_VALIDATION_ERROR`: the `error` text names the field. `entity_type` must be exactly `customer`, `transaction`, `loan_application` or `counterparty`.
- `422` `RISK_ASSESSMENT_AGENT_FACTOR_FIELD_MISSING`: `attributes` lacks a field the factors read, or it has the wrong kind; `error` names the fields. No model was called.
- `422` `RISK_ASSESSMENT_AGENT_NARRATIVE_CITATION_MISSING` or `RISK_ASSESSMENT_AGENT_MODEL_OUTPUT_INVALID`: the model's narrative did not cite the top three factors, or was not usable. Nothing was proposed. Run the call again; the score does not change.
- `409` `COLLECTION_MISSING`: the `risk_assessments` collection does not exist. An operator creates it (see [Create the collections](#create-the-collections)), then run the call again.
- `502` `RISK_ASSESSMENT_AGENT_INFERENCE_FAILED` or `RISK_ASSESSMENT_AGENT_WRITE_FAILED`: run the call again.

**Next.** Task 2 approves the proposal.

## 2. Approve the proposal and read it back

**Goal.** Turn the queued proposal into a stored assessment and read it.

**Before you start**

- Task 1 gave you an `assessment_id`.
- An admin can open Approvals in the Console.

**Steps**

1. Run `snippets/illustrative/read-an-assessment.sh` with your `assessment_id` before approval. It answers `404`, because only approved records are readable.
2. Ask an admin to open Approvals in the Console, find the pending change on `risk_assessments`, check the score, tier, factors and rationale, and approve it.
3. Run `snippets/illustrative/read-an-assessment.sh` again. The curl twin is `snippets/illustrative/read-an-assessment.sh`.

`snippets/illustrative/read-an-assessment.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Read one approved assessment. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_VIEWER or higher).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/assessments/<assessment-id>" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** The second read answers `200` with the record, including `factor_breakdown` and `risk_at`.

**When it goes wrong**

- Still `404` after approval: check that `assessment_id` is the one from the assess response and that the approval was of this proposal.
- `502` `RISK_ASSESSMENT_AGENT_READ_FAILED`: run the read again.

**Next.** Task 3 reads every approved assessment of one entity.

## 3. Read an entity's score history

**Goal.** See how an entity's approved scores have moved.

**Before you start**

- The entity has at least one approved assessment (task 2).

**Steps**

1. Open `snippets/illustrative/read-score-history.sh`, set the entity id in the path and `last_n` (1 to 365, default 12).
2. Run it. The curl twin is `snippets/illustrative/read-score-history.sh`.

`snippets/illustrative/read-score-history.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Read an entity's approved assessments, newest first. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_VIEWER or higher).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/subjects/cust-1001/score-history?last_n=5" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** `points` lists the entity's approved assessments, newest first, with at most `last_n` entries.

**When it goes wrong**

- `points` is empty: no assessment of this entity is approved. Check that `subject_id` matches the `entity_id` you sent and that an admin approved the proposals.
- `400` `K9O_VALIDATION_ERROR`: `last_n` is not an integer from 1 to 365.

**Next.** Task 4 assesses many entities.

## 4. Assess many entities in one call

**Goal.** Send up to 25 entities and see which succeeded.

**Before you start**

- An operator token with `PROJECT_EDITOR` or higher.

**Steps**

1. Open `snippets/illustrative/batch-assess.sh` and replace the placeholders. Put your entities in `subjects`.
2. Run it. The curl twin is `snippets/illustrative/batch-assess.sh`.

`snippets/illustrative/batch-assess.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Assess several entities in one call. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/subjects/batch-assess" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "subjects": [
      { "entity_id": "cust-2001", "entity_type": "customer", "attributes": { "credit_score": 690, "debt_to_income_ratio": 0.32, "employment_years": 4, "annual_income_usd": 75000 }, "trigger_reason": "customer.created", "context_summary": "" },
      { "entity_id": "cust-2002", "entity_type": "customer", "attributes": { "credit_score": 690, "debt_to_income_ratio": 0.32, "employment_years": 4, "annual_income_usd": 75000 }, "trigger_reason": "customer.created", "context_summary": "" },
      { "entity_id": "cust-2003", "entity_type": "customer", "attributes": { "credit_score": 690, "debt_to_income_ratio": 0.32, "employment_years": 4, "annual_income_usd": 75000 }, "trigger_reason": "customer.created", "context_summary": "" }
    ]
  }'
```

The call answers `200`. Each entry in `results` has `ok`; for an entry with `ok: false`, `status` is `failed` (with a `code`) or `not_started`.

**Check.** `subject_count` equals `succeeded + failed + not_started`. Each `queued` entry is a proposal waiting for approval (task 2).

**When it goes wrong**

- A `failed` entry: its `code` says why. Send that entity again, alone or in a new batch.
- A `not_started` entry: the call ran out of its 25 s budget. Send those entities again.
- `400` `K9O_VALIDATION_ERROR`: `subjects` is empty, longer than 25 or holds an invalid entry. The `error` text starts with `subjects[<index>]:` for an invalid entry, and no entity was assessed.

**Next.** Task 5 changes what the agent is told.

## 5. Change the facts about an entity

**Goal.** Give the agent different facts about an entity and get a new assessment.

**Before you start**

- Task 1 works for you.

The factors, their weights, the tier bands, the agent's instructions to the model and the model are fixed. No setting changes them. What you control is the content of the request:

- `attributes`: an object. The agent scores the fields the entity type's factors read and ignores the rest. The model does not see the values.
- `trigger_reason`: 1 to 200 characters, for example `loan.application.received`.
- `context_summary`: the model sees the first 800 characters.
- The entity's prior approved assessments, newest first, up to 5. You do not send these; the agent reads them. Approve an earlier proposal and the next assessment of that entity sees it.

**Steps**

1. In `snippets/illustrative/assess-an-entity.sh` (quoted below; the curl twin is `snippets/illustrative/assess-an-entity.sh`), replace the placeholders and change `attributes` and `context_summary`.
2. Run it again. The result is a new proposal with a new `assessment_id`; the earlier one is unchanged.
3. Approve the new proposal (task 2) if you want it stored.

`snippets/illustrative/assess-an-entity.sh`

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

**Check.** The new response has a new `assessment_id`. The `factor_breakdown` and `score` reflect the new facts. The same `attributes` always give the same score, tier and breakdown; the `narrative` wording can differ.

**When it goes wrong**

- The score ignores a fact: no factor of that entity type reads it. Only the fields in the README's factor table are scored. The narrative ignores a fact in `context_summary`: it was beyond the 800th character. Move it earlier.
- `400` `K9O_VALIDATION_ERROR`: `context_summary` is over 2000 characters or `trigger_reason` over 200.

**Next.** Task 6 erases an entity's records.

## 6. Erase an entity's assessments

**Goal.** Remove every approved assessment of one entity.

**Before you start**

- An operator token with `PROJECT_ADMIN` in `K9O_OPERATOR_TOKEN`.
- You know that this deletes approved records and cannot be undone. Pending proposals for the entity are not removed by this call; a checker's rejection removes them.

**Steps**

1. Open `snippets/illustrative/erase-an-entity.sh` and set the entity id in the path.
2. Run it. The curl twin is `snippets/illustrative/erase-an-entity.sh`.

`snippets/illustrative/erase-an-entity.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Remove every approved assessment of one entity. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS -X DELETE \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/subjects/cust-1001/assessments" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** `deleted` is the number of records removed. Call the route again: `deleted` is `0` when nothing is left.

**When the platform erases a person.** The platform calls `POST /erasure`. The agent keys its assessments by the entity id you chose, so it cannot match the person to a document and answers `deleted: 0` with `not_found: 1`: the receipt shows nothing was matched, not that the data is gone. Run this task for each entity of that person.

**When it goes wrong**

- `409` `RISK_ASSESSMENT_AGENT_ERASE_QUEUED`: a project approval policy queued a deletion, and the erasure is not complete. Approve the queued deletion or lift the policy, then call again. Records already deleted stay deleted.
- `502` `RISK_ASSESSMENT_AGENT_ERASE_FAILED`: the removal stopped part-way, or the entity has more than 5,000 records. Call again.
- You still see the entity's data after a `200`: a pending proposal for the entity may be approved later. Reject pending proposals first, or run the erase again after they resolve.

**Next.** None. See the [API reference](api-reference.md) for every field and error.
