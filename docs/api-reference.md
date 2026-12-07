# Data Quality Cleansing Agent: API reference

For operators and integrators. Every route is under `<gateway-url>/@<project-slug>/extensions/data-quality-cleansing-agent/api`. Every route except `POST /erasure` takes an operator token in the `authorization: Bearer` header. Placeholders: `<gateway-url>`, `<project-slug>`, and `K9O_OPERATOR_TOKEN` (an operator token).

Every failure body has the shape `{ "ok": false, "error": string, "code": string }`. The `error` text names a field and never repeats a value you sent.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

## Contents

1. [Functions](#1-functions)
2. [Routes](#2-routes)
3. [Tables](#3-tables)
4. [Settings](#4-settings)
5. [Events the extension writes](#5-events-the-extension-writes)
6. [Errors](#6-errors)

## 1. Functions

### `bff`

The one sandbox function the extension packages. It hosts the eight routes in section 2: an operator reaches it through the seven operator routes, and the platform's erasure process through `POST /erasure`.

| | |
|---|---|
| Called by | operator, through a route; the platform's erasure process, through `POST /erasure` |
| Needs | the role of the route called |
| Idempotent | per route, see section 2 |
| Limits | none set by the extension |

## 2. Routes

Shared types.

**Field schema** (an element of `fields`)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `name` | string | yes | | 1 to 128 characters. |
| `type` | string | yes | | `string`, `number`, `boolean`, `datetime`, `enum`, `object` or `array`. |
| `required` | boolean | yes | | |
| `enum_values` | array of string | no | | Up to 100 strings of up to 200 characters. |
| `pattern` | string | no | | Up to 500 characters. Given to the model; not run by the agent. |
| `min`, `max` | number | no | | Finite numbers. Given to the model; not enforced by the agent. |

**Anomaly** (an element of `anomalies`)

| Field | Type | Notes |
|---|---|---|
| `field` | string | The field the anomaly is in. |
| `anomaly_type` | string | `missing_required`, `format_violation`, `outlier`, `stale`, `inconsistent_with_related` or `encoding_issue`. |
| `suggested_value` | any JSON value | The model's replacement value. |
| `confidence` | number | 0 to 1. |

### `POST /rows/scan`

Scans one row and queues the finding as a proposal.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`, in the project of the path |
| Idempotent | no; each call asks the model again and queues a new proposal with a new `finding_id` |
| Limits | the first 2,000 characters of the row's JSON reach the model |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `collection` | string | yes | | 1 to 128 characters. Stored as `scanned_collection`. |
| `document_id` | string | yes | | 1 to 128 characters. Stored as `scanned_document`. |
| `fields` | array of field schema | yes | | 1 to 100 entries. |
| `row` | object | yes | | The row's values keyed by field name. |
| `updated_at` | ISO 8601 timestamp | yes | | When the row was last updated. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `finding_id` | string | The id of the finding, assigned by the agent. |
| `collection` | string | The value sent. |
| `document_id` | string | The value sent. |
| `status` | string | `queued`. The proposal waits for an admin to approve it in the platform approval queue. |
| `anomalies` | array of anomaly | 0 to 25 entries. |
| `row_quality_score` | number | 0 to 1; 1 means clean. |
| `suggested_action` | string | `auto_fix`, `flag_for_review`, `delete` or `ignore`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of bounds, or the body is not an object. | Fix the field `error` names. |
| `DATA_QUALITY_CLEANSING_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Call again. |
| `DATA_QUALITY_CLEANSING_AGENT_COLLECTION_NOT_CONFIGURED` | 412 | The collection is not in `enabled_collections`. | An admin adds it. |
| `DATA_QUALITY_CLEANSING_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or hold an invalid value. | Try again; an admin corrects the setting. |
| `DATA_QUALITY_CLEANSING_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer broke a rule (section 6). | Call again. |
| `DATA_QUALITY_CLEANSING_AGENT_WRITE_FAILED` | 502 | The proposal was not queued. | Call again. |

**Example**: `snippets/illustrative/scan-a-row.sh`, `snippets/illustrative/scan-a-row.sh`

### `POST /collections/profile`

Scans up to 25 rows of one collection, queues each finding and a run record as proposals, and returns the run.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` |
| Idempotent | no; each call makes a new run with a new `run_id` |
| Limits | 25 rows; 5 model calls at a time; 25 s budget |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `collection` | string | yes | | 1 to 128 characters. |
| `fields` | array of field schema | yes | | 1 to 100 entries; one schema for every row. |
| `rows` | array of object | yes | | 1 to 25 entries (more is 422). Each has `document_id` (string, 1 to 128 characters, unique in the run), `row` (object) and `updated_at` (ISO 8601 timestamp). |
| `dedup_key` | string | no | | The `name` of one of `fields`. Rows with an identical, non-empty value in it are reported in `duplicate_groups`. |

**Output** (HTTP 200, once every row has been tried or the budget ended)

| Field | Type | Notes |
|---|---|---|
| `run_id` | string | Assigned by the agent. |
| `collection` | string | |
| `status` | string | `completed` when every row scanned, `failed` when none did, `partial` otherwise. |
| `started_at`, `completed_at` | ISO 8601 timestamp | |
| `row_count`, `succeeded`, `failed`, `not_started` | integer | They add up to the rows sent. |
| `proposal_count` | integer | Findings proposed; equals `succeeded`. |
| `quality_score` | number | Mean `row_quality_score` of the rows that scored. Absent when none did. |
| `record_status` | string | State of the run-record proposal: `queued`, or `write_failed` when it could not be proposed. |
| `duplicate_groups` | array of array of string | Present only with `dedup_key`; each group lists the `document_id`s that share a value. |
| `results` | array | One entry per row, in the order sent: `document_id`, `ok`, `status` (`queued`, `failed` or `not_started`), and for a scanned row `finding_id`, `row_quality_score`, `suggested_action`, `anomaly_count`; for a failed row `code`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is invalid; `rows` is empty or not an array; `dedup_key` names no field; a `document_id` repeats. | Fix the field `error` names. |
| `DATA_QUALITY_CLEANSING_AGENT_PROFILE_RUN_TOO_LARGE` | 422 | More rows than `max_run_rows` allows (25 at most). | Split into smaller runs. |
| `DATA_QUALITY_CLEANSING_AGENT_DEDUP_DISABLED` | 422 | A `dedup_key` while `dedup_enabled` is off. | Leave `dedup_key` out, or ask an admin to turn the setting on. |
| `DATA_QUALITY_CLEANSING_AGENT_COLLECTION_NOT_CONFIGURED` | 412 | The collection is not in `enabled_collections`. | An admin adds it to the setting. |
| `DATA_QUALITY_CLEANSING_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or hold an invalid value. | Try again; an admin corrects the setting. |

A row that fails does not fail the request: its `results` entry has `ok` `false`, `status` `failed` and a `code` of `DATA_QUALITY_CLEANSING_AGENT_INFERENCE_FAILED`, `..._MODEL_OUTPUT_INVALID` or `..._WRITE_FAILED`. A run in which every row fails answers 200 with `status` `failed`.

**Example**: `snippets/illustrative/profile-a-batch.sh`, `snippets/illustrative/profile-a-batch.sh`

### `GET /runs/:run_id/status`

Reads one approved run record.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes; a read |
| Limits | none set by the extension |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `run_id` (path) | string | yes | | 1 to 128 characters. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `run_id`, `collection` | string | |
| `status` | string | `completed`, `partial` or `failed`. |
| `started_at`, `completed_at` | ISO 8601 timestamp | |
| `row_count`, `succeeded`, `failed`, `not_started`, `proposal_count` | integer | |
| `quality_score` | number | Absent when no row scored. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The path id is empty or longer than 128 characters. | Send a valid id. |
| `DATA_QUALITY_CLEANSING_AGENT_PROFILE_RUN_NOT_FOUND` | 404 | No approved run record has this id; it may be waiting for approval. | An admin approves it in the platform approval queue. |
| `DATA_QUALITY_CLEANSING_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Example**: `snippets/illustrative/read-a-run.sh`, `snippets/illustrative/read-a-run.sh`

### `GET /findings`

Lists approved findings, newest first.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes; a read |
| Limits | `limit` 1 to 500, default 50; reads at most the newest 1,000 matching findings |

**Input** (query string)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `collection` | string | no | | 1 to 128 characters. Matches `scanned_collection`. |
| `document_id` | string | no | | 1 to 128 characters. Matches `scanned_document`. |
| `run_id` | string | no | | 1 to 128 characters. Only findings a profile run produced. |
| `suggested_action` | string | no | | `auto_fix`, `flag_for_review`, `delete` or `ignore`. Case-sensitive. |
| `limit` | integer | no | 50 | 1 to 500. |
| `cursor` | string | no | | A `next_cursor` this route returned, up to 512 characters. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `items` | array of finding | Fields as in `GET /findings/:finding_id`. Ordered by `dq_at` descending, ties by `finding_id` descending. |
| `next_cursor` | string | Present while more matching findings remain; absent on the last page. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A filter is invalid, `limit` is not an integer from 1 to 500, or `cursor` is not one this route returned. | Fix the parameter `error` names. |
| `DATA_QUALITY_CLEANSING_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Example**: `snippets/illustrative/list-findings.sh`, `snippets/illustrative/list-findings.sh`

### `GET /findings/:finding_id`

Reads one approved finding.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes; a read |
| Limits | none set by the extension |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `finding_id` (path) | string | yes | | 1 to 128 characters. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `finding_id` | string | |
| `scanned_collection`, `scanned_document` | string | The `collection` and `document_id` sent. |
| `anomalies` | array of anomaly | |
| `row_quality_score` | number | 0 to 1. |
| `suggested_action` | string | One of the four actions. |
| `model` | string | `phi-3-mini`. |
| `dq_at` | ISO 8601 timestamp | When the proposal was made. |
| `run_id` | string | Present when a profile run produced the finding. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The path id is empty or longer than 128 characters. | Send a valid id. |
| `DATA_QUALITY_CLEANSING_AGENT_FINDING_NOT_FOUND` | 404 | No approved finding has this id; it may be waiting for approval. | An admin approves it in the platform approval queue. |
| `DATA_QUALITY_CLEANSING_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Example**: `snippets/illustrative/read-a-finding.sh`, `snippets/illustrative/read-a-finding.sh`

### `GET /collections/:collection/quality-history`

Returns the mean row quality per day for a collection, from its approved findings.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes; a read |
| Limits | `last_n` 1 to 365, default 30; built from at most 1,000 findings |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `collection` (path) | string | yes | | 1 to 128 characters. |
| `last_n` | integer | no | 30 | 1 to 365. The last `last_n` days that have findings. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `collection` | string | |
| `points` | array | Oldest first. Each: `date` (UTC day, `YYYY-MM-DD`), `quality_score` (number, mean of that day's `row_quality_score`), `row_count` (integer, findings averaged). |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The collection id is invalid, or `last_n` is not an integer from 1 to 365. | Fix the parameter. |
| `DATA_QUALITY_CLEANSING_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Example**: `snippets/illustrative/read-quality-history.sh`, `snippets/illustrative/read-quality-history.sh`

### `DELETE /collections/:collection/documents/:document_id/findings`

Deletes every approved finding whose `scanned_collection` and `scanned_document` match.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN` |
| Idempotent | yes; a second call deletes 0 |
| Limits | up to 5,000 findings a call (50 rounds of 100) |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `collection` (path) | string | yes | | 1 to 128 characters. |
| `document_id` (path) | string | yes | | 1 to 128 characters. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `collection`, `document_id` | string | The ids sent. |
| `deleted` | integer | Findings deleted by this call. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A path id is empty or longer than 128 characters. | Send valid ids. |
| `DATA_QUALITY_CLEANSING_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete; it was not applied. | Approve the queued deletion or lift the policy, then call again. |
| `DATA_QUALITY_CLEANSING_AGENT_ERASE_FAILED` | 502 | A delete failed, or more than 5,000 findings matched. | Call again. |

**Example**: `snippets/illustrative/erase-a-rows-findings.sh`, `snippets/illustrative/erase-a-rows-findings.sh`

### `POST /erasure`

The platform's subject-erasure call. The manifest declares it as the extension's `erasure_hook` with `auth: "erasure"` and no role: an operator token cannot reach it, and only the platform's erasure process calls it.

| | |
|---|---|
| Called by | the platform, when a subject is erased |
| Needs | nothing from you; it takes no operator role |
| Idempotent | yes; the answer does not depend on the delivery |
| Limits | `deliveryId`, `erasureId` and `subjectId` 1 to 128 characters |

**Input**: a JSON body. The platform sends its opaque ids and a count per collection it matched itself, never an email address.

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `deliveryId` | string | yes | | Stable across the platform's retries. |
| `erasureId` | string | yes | | The erasure request. |
| `subjectId` | string | yes | | The platform's opaque subject id. |
| `matches` | array of object | no | | `kind`, `name` and `count` per collection the platform matches itself. The agent does not read it. |

**What it does.** `dq_findings` is keyed by `scanned_document`, the id of a row in your own collection, which is neither an email address nor a platform user id. The platform cannot match that value to a subject, so the agent can match nothing in `dq_findings`. The call deletes nothing and says so.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `status` | string | `done`. |
| `outcome.deleted` | integer | Records erased for the subject: `0`. |
| `outcome.not_found` | integer | Collections the agent could not match to the subject: `1`. |
| `outcome.dq_findings` | integer | Records deleted from `dq_findings`: `0`. |

The erasure receipt carries these counts, so a zero reads as "could not be matched", not as "covered". To erase a scanned row's records, call [`DELETE /collections/:collection/documents/:document_id/findings`](#delete-collectionscollectiondocumentsdocument_idfindings).

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The body is not an object, or `deliveryId`, `erasureId` or `subjectId` is missing or longer than 128 characters. | Nothing: the platform counts it as a failed attempt and retries. |

## 3. Tables

Both are documents collections in the project. The extension holds `propose` and `read` on both, `delete` on `dq_findings` only, and no direct write.

### `dq_findings`

| Column | Type | Nullable | Default | Meaning |
|---|---|---|---|---|
| `id` | string | no | assigned on approval | Record id. |
| `finding_id` | string | no | | The id the scan returned as `finding_id`. |
| `scanned_collection` | string | no | | The `collection` sent. |
| `scanned_document` | string | no | | The `document_id` sent. |
| `anomalies` | array of anomaly | no | | 0 to 25 entries. |
| `row_quality_score` | number | no | | 0 to 1. |
| `suggested_action` | string | no | | One of the four actions. |
| `dq_model` | string | no | | `phi-3-mini`. |
| `dq_at` | ISO 8601 timestamp | no | | When the proposal was made. |
| `run_id` | string | yes | absent | Set when a profile run produced the finding. |

| | |
|---|---|
| Indexes | none declared by the extension |
| Written by | an admin's approval of a proposal in the platform approval queue; never directly |
| Read by | `GET /findings`, `GET /findings/:finding_id`, `quality-history`, and the erase route |
| Retention | none set; a finding stays until the erase route deletes it |
| Largest read page | 1,000 findings per read; `GET /findings` returns at most 500 per page |

### `dq_runs`

| Column | Type | Nullable | Default | Meaning |
|---|---|---|---|---|
| `id` | string | no | assigned on approval | Record id. |
| `run_id` | string | no | | The run's `run_id`. |
| `scanned_collection` | string | no | | The `collection` sent. |
| `status` | string | no | | `completed`, `partial` or `failed`. |
| `started_at`, `completed_at` | ISO 8601 timestamp | no | | |
| `row_count`, `succeeded`, `failed`, `not_started`, `proposal_count` | integer | no | | |
| `quality_score` | number | yes | absent | Mean row quality of the rows that scored. |

| | |
|---|---|
| Indexes | none declared by the extension |
| Written by | an admin's approval of a proposal in the platform approval queue; never directly |
| Read by | `GET /runs/:run_id/status` |
| Retention | none set; no route deletes run records |
| Largest read page | 1 record per read |

## 4. Settings

The extension declares these install settings. The Console shows them.

| Setting | Type | Default | What it does |
|---|---|---|---|
| `enabled_collections` | list of names, up to 100 | empty | The collections a scan or a profile run may target. A name is lowercase letters, digits, underscores and hyphens, starting with a letter, up to 63 characters. A request for another collection answers 412. While the list is empty nothing is scanned. |
| `dedup_enabled` | on or off | on | When on, a profile run accepts a `dedup_key`. When off, a run that carries one answers 422. |
| `outlier_detection_enabled` | on or off | off | When on, a scan may report the `outlier` anomaly type. When off, the model is not offered it, and an answer that reports one answers 422 and stores nothing. |
| `outlier_sensitivity` | whole number, 1 to 5 | 3 | How readily the model is told to flag an outlier. It matters only while outlier findings are on. |
| `max_run_rows` | whole number, 1 to 25 | 25 | The most rows one profile run accepts. It can lower the limit of 25, never raise it. |
| `inference_models_allowlist` | list of `phi-3-mini`, `mistral-7b` | `phi-3-mini` | The models a scan may use. |
| `default_inference_model` | `phi-3-mini` or `mistral-7b` | `phi-3-mini` | The model every scan and run uses. It must be in the list above. A request cannot choose a model. |
| `audit_inference_execution_enabled` | on or off | off | When on, each model call tries to emit one audit event with the model, the outcome, the tokens used and the run id, and no row data. A failed emit does not stop the scan, and no event is written until the platform accepts extension audit events. |

A setting is protected: changing it needs a fresh step-up. The agent reads the settings again on every scan and every run, and a request body never carries one. When the settings cannot be read, or a value is outside its bound, or the models list is empty or lacks the default model, the route answers 503 `DATA_QUALITY_CLEANSING_AGENT_SETTINGS_UNAVAILABLE` and nothing is scanned.

Model: `llm.default` is `phi-3-mini`; `llm.compatibility` is `phi-3-mini` and `mistral-7b`. The extension asks for the model in `default_inference_model` on every call and the request cannot change it.

## 5. Events the extension writes

None. The extension writes no events. A finding proposal carries the rationale `DQ scan: <n> anomalies on <collection>/<document_id> (quality=<score>); action=<action>.` and a run-record proposal carries `DQ profile run on <collection>: <succeeded>/<row_count> rows scanned (<status>).`, which the approver reads in Approvals.

## 6. Errors

Retry column: whether a second identical call can succeed. The agent returns no `reason` field; the `error` text is a constant sentence, except for validation, where it names the field.

A model answer is invalid, and a scan answers 422, when it is not a JSON object; when `anomalies` is not an array or has more than 25 entries; when an anomaly has an empty `field`, an `anomaly_type` outside the six (or `outlier` while `outlier_detection_enabled` is off), no `suggested_value`, or a `confidence` outside 0 to 1; when `row_quality_score` is outside 0 to 1; when `suggested_action` is outside the four; when `auto_fix` does not come with exactly one anomaly of `confidence` 0.9 or more; or when `ignore` comes with any anomaly.

| Code | Status | Meaning | Retry |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A path, query or body value is missing or out of bounds. | no, fix the input |
| `DATA_QUALITY_CLEANSING_AGENT_FINDING_NOT_FOUND` | 404 | No approved finding with this id. | yes, once approved |
| `DATA_QUALITY_CLEANSING_AGENT_PROFILE_RUN_NOT_FOUND` | 404 | No approved run record with this id. | yes, once approved |
| `DATA_QUALITY_CLEANSING_AGENT_PROFILE_RUN_TOO_LARGE` | 422 | More rows in a run than `max_run_rows` allows (25 at most). | no, send fewer rows |
| `DATA_QUALITY_CLEANSING_AGENT_DEDUP_DISABLED` | 422 | A `dedup_key` while `dedup_enabled` is off. | no, leave it out |
| `DATA_QUALITY_CLEANSING_AGENT_COLLECTION_NOT_CONFIGURED` | 412 | The collection is not in `enabled_collections`. | yes, once an admin adds it |
| `DATA_QUALITY_CLEANSING_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or hold an invalid value. | yes |
| `DATA_QUALITY_CLEANSING_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer failed validation. In a run it is the `code` of a failed row. | yes |
| `DATA_QUALITY_CLEANSING_AGENT_INFERENCE_FAILED` | 502 | The model call failed. In a run it is the `code` of a failed row. | yes |
| `DATA_QUALITY_CLEANSING_AGENT_WRITE_FAILED` | 502 | The proposal was not queued. In a run it is the `code` of a failed row. | yes |
| `DATA_QUALITY_CLEANSING_AGENT_READ_FAILED` | 502 | The collection could not be read. | yes |
| `DATA_QUALITY_CLEANSING_AGENT_ERASE_FAILED` | 502 | The delete failed, or more than 5,000 findings matched. | yes |
| `DATA_QUALITY_CLEANSING_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued the delete; nothing was applied. | yes, after approval or lifting the policy |
| `COLLECTION_MISSING` | 409 | `dq_findings` or `dq_runs` does not exist in the project. The body adds `collection`, naming it, and `error` says an operator creates it in the Console (Data > Collections). Any route that reads, proposes into or deletes from the collection can answer it. | yes, once an operator creates the collection |
