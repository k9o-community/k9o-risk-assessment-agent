# Risk Assessment Agent: API reference

For operators and integrators. Every route, table, setting and error the extension exposes. Start with the [README](README.md); task walkthroughs are in the [usage guide](usage-guide.md).

## Contents

1. [Calling the routes](#calling-the-routes)
2. [Routes and webhooks](#routes-and-webhooks)
3. [Tables](#tables)
4. [Settings](#settings)
5. [Errors](#errors)

The extension has no schedules, no webhooks and writes no events, so those headings are absent.

## Calling the routes

Base address: `<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api`.

Send `Authorization: Bearer <operator-token>` on every call. Every route takes an operator token and no other credential. A token whose role is below the route's role is refused by the gateway before the agent runs. A request body is JSON with `Content-Type: application/json`. Every error body has the shape `{ "ok": false, "error": string, "code": string }`; the `error` text is a constant sentence that does not repeat your data.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

A single sandbox function, `bff`, serves the six routes. It is not called by name.

## Routes and webhooks

### `POST /subjects/assess`

Assess one entity and queue the result as a proposal.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`; acts in the project in the URL |
| Idempotent | no. Each call makes a new `assessment_id` and a new proposal. |
| Limits | `context_summary` 2000 characters; see the README, section 7 |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `entity_id` | string | yes | none | 1 to 128 characters. |
| `entity_type` | string | yes | none | One of `customer`, `transaction`, `loan_application`, `counterparty`. Case-sensitive. |
| `attributes` | object | yes | none | A JSON object with the fields the entity type's factors read (see the README, section 2a); other keys are ignored. Values are never sent to the model or stored. |
| `trigger_reason` | string | yes | none | 1 to 200 characters. Stored as `trigger_reason`. |
| `context_summary` | string | yes | none | 0 to 2000 characters. The model sees the first 800. May be an empty string. |

The model is not read from the body.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `assessment_id` | string | A UUID made for this call. |
| `entity_id` | string | Echo of the input. |
| `status` | string | `queued`. The proposal is waiting for an admin to approve it in the platform approval queue. |
| `score` | number | Overall risk score, 0 to 100, one decimal. Computed by the agent: the weighted sum of the factor scores. |
| `band` | string | `low` [0, 30), `medium` [30, 60), `high` [60, 85) or `critical` [85, 100]. Same value as `risk_tier` in a stored record. |
| `recommended_action` | string | Fixed by the band: `low` approve, `medium` additional_review, `high` request_documentation, `critical` decline. |
| `confidence` | number | 0 to 1: the share of the entity type's factors that were scored. Always 1 in an answer, because a missing field is refused. |
| `factor_breakdown` | array of object | One row per factor, in declaration order, each `{ factor: string (the factor id), label: string, score: number, weight: number, contribution: number }`. Computed by the agent. |
| `factor_contributions` | array of object | Each `{ factor: string, contribution: number }`, the same rows reduced. |
| `narrative` | string | The model's narrative, at most 600 characters. It cites the three factor ids with the largest contribution. |
| `audit` | string | `failed`, only when the audit switch is on and the platform refused the audit event for a model call. The assessment is unaffected. |

Scores, weights and contributions are plain numbers rounded half up to one decimal (weights are exact shares of the total). The composite is rounded once at the end, from the factor scores, so the rounded contributions can differ from `score` by up to 0.1 per factor.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or out of range. | Fix the field named in `error`. |
| `RISK_ASSESSMENT_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or one is not valid. Nothing was sent to the model. | Call again; fix the setting if it repeats. |
| `RISK_ASSESSMENT_AGENT_SETTING_REFUSES_ASSESSMENT` | 409 | The default model is not on the allowed models. Nothing was sent to the model. | Change the settings. |
| `RISK_ASSESSMENT_AGENT_HISTORY_FAILED` | 502 | The entity's prior assessments could not be read. | Call again. |
| `RISK_ASSESSMENT_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Call again. |
| `RISK_ASSESSMENT_AGENT_FACTOR_FIELD_MISSING` | 422 | `attributes` lacks a field the entity type's factors read, or it is the wrong kind (a number where a string is read, or the reverse; a lookup value not in its table). `error` names the fields, never the values. No model call was made. | Add the fields. |
| `RISK_ASSESSMENT_AGENT_NARRATIVE_CITATION_MISSING` | 422 | The model's narrative did not cite all three factor ids with the largest contribution. Nothing was proposed. | Call again. |
| `RISK_ASSESSMENT_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer was not the JSON `{ "narrative": string }`, or the narrative was empty. | Call again. |
| `RISK_ASSESSMENT_AGENT_WRITE_FAILED` | 502 | The proposal was not answered as pending. | Call again; if it repeats, check the extension's grants. |

**Call shape**: `snippets/illustrative/assess-an-entity.sh` (curl: `snippets/illustrative/assess-an-entity.sh`)

### `GET /assessments/:assessment_id`

Read one approved assessment.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER`; acts in the project in the URL |
| Idempotent | yes (read only) |
| Limits | `assessment_id` 1 to 128 characters |

**Input** (path)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `assessment_id` | string | yes | none | 1 to 128 characters. |

**Output** (status 200): the stored record. A field the stored document lacks comes back as `""`, `0` or `[]`.

| Field | Type | Notes |
|---|---|---|
| `assessment_id` | string | |
| `entity_id` | string | |
| `entity_type` | string | |
| `overall_risk_score` | number | 0 to 100. |
| `risk_tier` | string | `low`, `medium`, `high` or `critical`. |
| `factor_breakdown` | array of object | Each `{ factor: string, label: string, score: number, weight: number, contribution: number }`. |
| `recommended_action` | string | |
| `confidence` | number | 0 to 1. |
| `rationale` | string | |
| `risk_at` | ISO 8601 timestamp | When the agent made the assessment. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `assessment_id` is empty or longer than 128 characters. | Fix the id. |
| `RISK_ASSESSMENT_AGENT_ASSESSMENT_NOT_FOUND` | 404 | No approved assessment has this id. It may still be waiting for an admin's approval. | Approve the proposal, then read again. |
| `RISK_ASSESSMENT_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Call shape**: `snippets/illustrative/read-an-assessment.sh` (curl: `snippets/illustrative/read-an-assessment.sh`)

### `POST /subjects/batch-assess`

Assess up to 25 entities in one call, at most 5 at a time.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`; acts in the project in the URL |
| Idempotent | no. Each entity gets a new `assessment_id` and a new proposal. |
| Limits | 25 entities; 25 s budget for the call (README, section 7) |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `subjects` | array of object | yes | none | 1 to 25 entries. Each entry has the fields of `POST /subjects/assess`. |

All entries are checked before any is assessed. One invalid entry returns `400` and assesses none.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `batch_id` | string | A UUID made for this call. |
| `subject_count` | integer | Entries sent. |
| `succeeded` | integer | Entries assessed and proposed. |
| `failed` | integer | Entries that ran and failed. |
| `not_started` | integer | Entries the call ran out of time for. Send them again. |
| `results` | array of object | One per entry, in request order. |
| `audit` | string | `failed`, only when the audit switch is on and the platform refused an audit event for a model call. The assessments are unaffected. |

Each `results` entry:

| Field | Type | Notes |
|---|---|---|
| `entity_id` | string | |
| `ok` | boolean | |
| `assessment_id` | string | Only when `ok` is `true`. |
| `status` | string | `queued` when `ok` is `true`; `failed` for an entry that ran and failed; `not_started` for an entry that did not run. |
| `score` | number | Only when `ok` is `true`. |
| `band` | string | Only when `ok` is `true`. |
| `code` | string | Only for `failed`. One of the 502 or 422 codes of `POST /subjects/assess`. |

A failed entry does not stop the others, and the call still answers `200`. Check every entry.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `subjects` is missing, is not an array, holds 0 or more than 25 entries, or an entry is invalid. The `error` text starts with `subjects[<index>]:` for an invalid entry. | Fix the body. |
| `RISK_ASSESSMENT_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or one is not valid. No entry was assessed and nothing was sent to the model. | Call again; fix the setting if it repeats. |
| `RISK_ASSESSMENT_AGENT_SETTING_REFUSES_ASSESSMENT` | 409 | The default model is not on the allowed models. No entry was assessed. | Change the settings. |

**Call shape**: `snippets/illustrative/batch-assess.sh` (curl: `snippets/illustrative/batch-assess.sh`)

### `GET /subjects/:subject_id/score-history`

An entity's approved assessments, newest first.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER`; acts in the project in the URL |
| Idempotent | yes (read only) |
| Limits | `last_n` 1 to 365; the call reads at most 365 approved records of the entity |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `subject_id` | string (path) | yes | none | 1 to 128 characters. Matches `entity_id`. |
| `last_n` | integer (query) | no | 12 | 1 to 365. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `subject_id` | string | Echo of the input. |
| `points` | array of object | Newest first. Empty when no assessment of the entity is approved. |

Each point: `assessed_at` (ISO 8601 timestamp), `score` (number), `band` (string).

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `subject_id` is empty or longer than 128 characters, or `last_n` is not an integer from 1 to 365. | Fix the value. |
| `RISK_ASSESSMENT_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Call shape**: `snippets/illustrative/read-score-history.sh` (curl: `snippets/illustrative/read-score-history.sh`)

### `DELETE /subjects/:subject_id/assessments`

Remove every approved assessment of one entity, for answering an erasure request.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | yes. A repeat call deletes what is left and returns `deleted: 0` when nothing is. |
| Limits | up to 5,000 records per call (50 pages of 100) |

This deletes approved records directly. It does not reach pending proposals; a checker's rejection removes those.

**Input** (path)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `subject_id` | string | yes | none | 1 to 128 characters. Matches `entity_id`. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `subject_id` | string | Echo of the input. |
| `deleted` | integer | Records removed by this call. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `subject_id` is empty or longer than 128 characters. | Fix the value. |
| `RISK_ASSESSMENT_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a deletion. Nothing was deleted by that step and the erasure is not complete. | Approve the queued deletion or lift the policy, then call again. |
| `RISK_ASSESSMENT_AGENT_ERASE_FAILED` | 502 | The removal stopped part-way, or the entity has more than 5,000 records. | Call again. Deleted records stay deleted. |

**Call shape**: `snippets/illustrative/erase-an-entity.sh` (curl: `snippets/illustrative/erase-an-entity.sh`)

### `POST /erasure`

The platform's subject-erasure call. Only the platform's erasure process reaches this route; an operator or any other caller gets the answer an undeclared path gets, and it takes no role.

| | |
|---|---|
| Called by | the platform's subject-erasure process |
| Needs | nothing from the caller; the platform calls it with the extension's own grant |
| Idempotent | yes: it stores nothing, so a repeat of the same `deliveryId` answers the same |
| Limits | at most 500 entries in `matches`; the answer is far below the 4 KiB the platform accepts |

**Input**

| Field | Type | Required | Notes |
|---|---|---|---|
| `deliveryId` | string | yes | 1 to 128 characters. Stable across retries. |
| `erasureId` | string | yes | 1 to 128 characters. |
| `subjectId` | string | yes | 1 to 128 characters. An opaque id; the call carries no email address or name. |
| `matches` | array | no | Per declared table or collection: `kind`, `name` and `count` of rows the platform matched. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `status` | string | Always `done`. |
| `outcome.deleted` | integer | Always 0: the agent holds no email address or platform user id, so it cannot match the subject to a document. |
| `outcome.not_found` | integer | The collections keyed by an entity id that it could not match the subject in: `risk_assessments`, so 1. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | An id is missing or not 1 to 128 characters, or `matches` is malformed. | The platform sends a valid call; a hand-made call needs the fields above. |

Erase an entity's approved assessments with `DELETE /subjects/<entity-id>/assessments`.

## Tables

### `risk_assessments` (documents collection)

Approved assessments. The extension declares no table or migration; it proposes into, reads from and deletes from this collection.

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `id` | string | no | The platform's document id. The erase route deletes by it. |
| `assessment_id` | string | no | UUID. Returned as `assessment_id`. |
| `entity_id` | string | no | 1 to 128 characters. |
| `entity_type` | string | no | `customer`, `transaction`, `loan_application` or `counterparty`. |
| `trigger_reason` | string | no | 1 to 200 characters. Not returned by the routes. |
| `overall_risk_score` | number | no | 0 to 100. |
| `risk_tier` | string | no | `low` [0, 30), `medium` [30, 60), `high` [60, 85), `critical` [85, 100]. |
| `factor_breakdown` | array of object | no | `{ factor, label, score, weight, contribution }`, computed by the agent; 4 entries with the default factor set. |
| `recommended_action` | string | no | `approve`, `additional_review`, `request_documentation` or `decline`. |
| `risk_confidence` | number | no | 0 to 1. |
| `rationale` | string | no | At most 600 characters. The model's narrative. |
| `risk_model` | string | no | The model that wrote the narrative (`default_inference_model`). Not returned by the routes. |
| `risk_at` | ISO 8601 timestamp | no | Set by the agent when it makes the proposal. |

| | |
|---|---|
| Indexes | none declared by the extension |
| Who writes | an admin's approval of the agent's proposal. The agent holds no write grant. |
| Who reads | the agent's get and score-history routes and its own history read before each assessment (`documents read` grant) |
| Who deletes | the agent's erase route (`documents delete` grant, `PROJECT_ADMIN`) |
| Retention | none set; records stay until deleted |
| Largest page a read returns | 365 records (score history); 50 (the prompt's history read); 100 (erase); 1 (get) |

## Settings

Three protected install settings, set by `PROJECT_ADMIN`, read on every assess and batch-assess request. A value in a request body never changes a setting.

| Setting | Type | Default | Bounds | Effect |
|---|---|---|---|---|
| `inference_models_allowlist` | list | `["phi-3-mini"]` | members of `phi-3-mini`, `mistral-7b`; no repeats; at most 2 | The models an assessment may call. |
| `default_inference_model` | enum | `phi-3-mini` | `phi-3-mini` or `mistral-7b` | The model that writes the narrative, once per assessment. Must be on the allowlist. |
| `audit_inference_execution_enabled` | boolean | `false` | | Each model call tries to emit one audit event (model, outcome, tokens used; no entity data). The platform stores none yet. |

Settings that cannot be read, or that hold a value outside these bounds, refuse the request (`503`). A default model that is not on the allowlist, or an empty allowlist, refuses it (`409`). Both happen before any model call and before any proposal. The manifest's `llm` block lists `phi-3-mini` (default) and `mistral-7b` as compatible.

## Errors

Every error has the body `{ "ok": false, "error": string, "code": string }`; `COLLECTION_MISSING` adds `"collection": string`. None of the agent's errors carries a `reason` field.

| Code | Status | Meaning | Retry can succeed |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A request field is missing or out of range. `error` names the field and never the value. | No, until the request is fixed. |
| `RISK_ASSESSMENT_AGENT_ASSESSMENT_NOT_FOUND` | 404 | No approved assessment has the id. | Yes, once an admin approves it. |
| `RISK_ASSESSMENT_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer was not usable (below). Nothing was proposed. | Yes. |
| `RISK_ASSESSMENT_AGENT_NARRATIVE_CITATION_MISSING` | 422 | The narrative did not cite the three factor ids with the largest contribution. Nothing was proposed. | Yes. |
| `RISK_ASSESSMENT_AGENT_FACTOR_FIELD_MISSING` | 422 | A field the entity type's factors read is missing or the wrong kind. No model call was made. | No, until the request is fixed. |
| `RISK_ASSESSMENT_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or one is not valid. | Yes. |
| `RISK_ASSESSMENT_AGENT_SETTING_REFUSES_ASSESSMENT` | 409 | The default model is not on the allowed models. | Yes, once the settings are changed. |
| `RISK_ASSESSMENT_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Yes. |
| `RISK_ASSESSMENT_AGENT_WRITE_FAILED` | 502 | The proposal could not be made, or the gateway did not answer it as pending. | Yes. |
| `RISK_ASSESSMENT_AGENT_HISTORY_FAILED` | 502 | The entity's prior assessments could not be read before the model call. | Yes. |
| `RISK_ASSESSMENT_AGENT_READ_FAILED` | 502 | A get or score-history read failed. | Yes. |
| `RISK_ASSESSMENT_AGENT_ERASE_FAILED` | 502 | The erase stopped part-way or the entity has more than 5,000 records. | Yes. Call again to continue. |
| `RISK_ASSESSMENT_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a deletion; the erasure is not complete. | Yes, once the queued deletion is approved or the policy lifted. |
| `COLLECTION_MISSING` | 409 | The `risk_assessments` collection does not exist in the project. The body also carries `collection`, the name to create. Every route that reads, proposes to or deletes from it can answer this. | Yes, once an operator creates the collection in the Console (Data > Collections). |

The checks on the model's answer. The agent computes the score, tier and breakdown itself and asks the model for nothing else, so these are the only model checks:

- The answer is a JSON object with a non-empty string `narrative` (`RISK_ASSESSMENT_AGENT_MODEL_OUTPUT_INVALID` otherwise). Any other field in it is ignored.
- The narrative, cut to 600 characters, cites each of the three factor ids with the largest contribution as a whole token, for example `credit_score` but not `credit_scores` (`RISK_ASSESSMENT_AGENT_NARRATIVE_CITATION_MISSING` otherwise). The three are ranked by the unrounded `score` times `weight`, ties by id.

Errors the gateway raises before the agent runs (a missing or invalid token, a role below the route's role) are the gateway's and are not listed here.
