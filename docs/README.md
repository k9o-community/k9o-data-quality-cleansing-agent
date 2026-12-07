# Data Quality Cleansing Agent

Data Quality Cleansing Agent takes a row of one of your collections together with its field schema, asks a language model to find anomalies in it and to suggest a fix for each, and queues the result as a finding that an admin approves in the platform approval queue before it is stored. It connects to no outside system, and it does not change the collection it scans: you send the rows in the request body.

For evaluators and integrators. Operators also need the [API reference](api-reference.md).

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

You need these in place before the first request:

- The extension is installed and enabled in the project.
- An operator token with `PROJECT_EDITOR` to scan, kept in the `K9O_OPERATOR_TOKEN` environment variable.
- A project admin who can open the platform approval queue. Nothing is stored until an admin approves the proposal, so the first finding you can read back is the one after approval.
- The `dq_findings` and `dq_runs` collections in the project, which the agent proposes into.
- The environment variables `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([section 8](#8-placeholders)) set.
- One row of a collection as JSON, its document id, the time it was last updated, and the field schema for that collection: for each field its `name`, its `type` and whether it is `required`.

The first route you call is `POST /rows/scan`. It requires `collection`, `document_id`, `fields`, `row` and `updated_at`; see [`POST /rows/scan`](api-reference.md#post-rowsscan) in the API reference for their bounds. The answer is `queued` with a `finding_id`. After approval, read the stored record with [`GET /findings/:finding_id`](api-reference.md#get-findingsfinding_id). The [usage guide](usage-guide.md#1-scan-the-first-row-and-read-the-proposal) walks through both calls.

Make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Scan one row. You send the row and its field schema. Needs PROJECT_EDITOR or higher.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS -X POST "$BASE/rows/scan" \
  -H "authorization: Bearer $OPERATOR_TOKEN" \
  -H "content-type: application/json" \
  -d '{
    "collection": "customers",
    "document_id": "cust-1",
    "fields": [
      { "name": "email", "type": "string", "required": true, "pattern": "^[^@\\s]+@[^@\\s]+\\.[a-z]{2,}$" },
      { "name": "age", "type": "number", "required": false, "min": 0, "max": 120 },
      { "name": "country", "type": "enum", "required": true, "enum_values": ["US", "GB", "NG", "DE"] }
    ],
    "row": { "email": "ana(at)example.com", "age": 34, "country": "GB" },
    "updated_at": "2026-03-01T08:00:00Z"
  }'
```

The [usage guide](usage-guide.md) walks through each task, and [snippets/illustrative/scan-a-row.sh](snippets/illustrative/scan-a-row.sh) is the complete script for this call.

## 2. What it does and does not do

**It does**

- Scans one row per call (`POST /rows/scan`) and returns up to 25 anomalies. Each anomaly has a `field`, an `anomaly_type` (`missing_required`, `format_violation`, `outlier`, `stale`, `inconsistent_with_related` or `encoding_issue`), a `suggested_value` and a `confidence` from 0 to 1. It also returns a `row_quality_score` from 0 to 1 (1 means clean) and a `suggested_action` (`auto_fix`, `flag_for_review`, `delete` or `ignore`).
- Profiles up to 25 rows of one collection in one request (`POST /collections/profile`), scanning at most 5 rows at a time, and records the run. With `dedup_key` it reports rows of the batch that hold an identical value in that field.
- Queues every finding and every run record as a proposal. Each answer says `queued`. An admin approves the proposal in the platform approval queue, and only then is the record stored.
- Reads approved findings back (one, or a list newest first), reads a run record, and returns the mean row quality per day of a collection.
- Deletes the findings of one scanned row (`DELETE`), directly, with role `PROJECT_ADMIN`.
- Answers the platform when a subject is erased (`POST /erasure`, called by the platform, no operator role). `dq_findings` is keyed by `scanned_document`, the id of a row in your own collection, which is neither an email address nor a platform user id, so the agent matches nothing to the subject, deletes nothing, and reports that it could not match the collection. A scanned row's records are erased with `DELETE /collections/:collection/documents/:document_id/findings`.

**It does not**

- Read your collection. It takes the schema and the rows in the request body and holds no grant to read a customer collection. To cover a larger collection, send several runs of up to 25 rows.
- Change your data. `auto_fix`, `delete` and every `suggested_value` are text in a finding. Nothing is written to, or deleted from, the scanned collection.
- Scan on a trigger or a schedule. It does not react to document events and has no nightly run; a call scans.
- Check a row against `pattern`, `enum_values`, `min` or `max` itself. It gives the schema to the model, and the model's answer is what you get back.
- Compare a row with other rows. Each row is scanned alone. The one cross-row check is `dedup_key`, an exact match within the batch you send; duplicates are reported, not removed.
- Approve its own proposals. No finding is stored without an admin's approval.
- Take the model from the request. It asks for the model the install setting names on every call.
- Provide a Console page. Its only surface is the eight routes in the [API reference](api-reference.md).

## 3. Requirements

| Need | Detail |
|---|---|
| Project | A project with the extension installed. |
| Roles | An operator token with `PROJECT_EDITOR` to scan, `PROJECT_VIEWER` to read, `PROJECT_ADMIN` to erase. |
| Approver | A project admin to approve each proposal in the platform approval queue. |
| Model | `phi-3-mini` unless an admin sets `default_inference_model` to `mistral-7b`. A request cannot choose the model. |
| Credentials | None in the Vault. The extension calls no external service. |
| To run the snippets | `curl`. |

## 4. Install and configure

Install the extension from the catalogue into the project. Then an admin sets its install settings; `enabled_collections` is empty at first, so nothing is scanned until a collection is added to it. The settings and their defaults are in the [API reference](api-reference.md#4-settings).

What the model is told is fixed in the code: the system prompt names the six anomaly types and four actions, the answer is a JSON object, the temperature is 0.1 and the answer is capped at 768 tokens. What you control is the field schema and the row you send.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| 400 `K9O_VALIDATION_ERROR` | A field is missing or outside its bounds. `error` names it, for example `fields[0].type`. | Correct the field named; see section 7. |
| 412 `DATA_QUALITY_CLEANSING_AGENT_COLLECTION_NOT_CONFIGURED` | The collection is not in the `enabled_collections` setting. | An admin adds it. |
| 503 `DATA_QUALITY_CLEANSING_AGENT_SETTINGS_UNAVAILABLE` | The install settings could not be read or hold an invalid value. | Try again; an admin corrects the setting. |
| 422 `DATA_QUALITY_CLEANSING_AGENT_PROFILE_RUN_TOO_LARGE` | More rows in a run than `max_run_rows` allows (25 at most). | Split the rows into smaller runs. |
| 422 `DATA_QUALITY_CLEANSING_AGENT_DEDUP_DISABLED` | A `dedup_key` while `dedup_enabled` is off. | Leave `dedup_key` out. |
| A profile run answers 200 with `status` `partial` or `failed` | Some rows failed or were not started. Each `results` entry has `ok` and a `code`. | Send the failed and `not_started` rows again in a new run. |
| `record_status` is `write_failed` | The run record could not be proposed; the response still holds the run. | Run again if you need the record. |
| `GET` answers 404 right after a scan | The proposal is not approved yet. | An admin approves it in the platform approval queue. |
| 422 `DATA_QUALITY_CLEANSING_AGENT_MODEL_OUTPUT_INVALID` | The model's answer was not valid JSON, or broke a rule: `auto_fix` needs exactly one anomaly with `confidence` 0.9 or more, `ignore` needs none. | Call again; nothing was stored. |
| 502 `..._INFERENCE_FAILED` or `..._WRITE_FAILED` | The model call or the proposal failed. | Call again. |
| 409 `..._ERASE_QUEUED` | A project approval policy queued the delete. Nothing was deleted by that call. | Approve the queued deletion or lift the policy, then call again. |

## 6. What it stores and where it sends data

**Stored.** Two collections in the project's documents, each record created by an approved proposal.

`dq_findings`, one record per approved scan:

| Field | Holds |
|---|---|
| `finding_id` | The finding's id. |
| `scanned_collection`, `scanned_document` | The `collection` and `document_id` you sent. |
| `anomalies` | The array of anomalies, with each `suggested_value`. |
| `row_quality_score`, `suggested_action` | The score and the action. |
| `dq_model`, `dq_at` | The model asked for, `phi-3-mini`, and the time of the proposal, ISO 8601. |
| `run_id` | Present when a profile run produced the finding. |

`dq_runs`, one record per approved profile run: `run_id`, `scanned_collection`, `status`, `started_at`, `completed_at`, `row_count`, `succeeded`, `failed`, `not_started`, `proposal_count`, and `quality_score` when at least one row scored. A run record holds counts and a mean score, no row data.

The row itself is not stored. A `suggested_value` is, and it can repeat part of a value you sent. `dq_findings` is declared as personal data about the people the scanned rows describe: `scanned_document` is the row id the erase route works from, and `anomalies` can repeat values from the row. **Subject erasure.** The platform's erasure of a subject does not reach `dq_findings`: the agent answers its erasure call with `deleted: 0` and `not_found: 1`, and the receipt shows it. Erase the records with `DELETE /collections/:collection/documents/:document_id/findings`. `dq_runs` holds none. The agent sets no retention period: a record stays until `erase` deletes a finding. Run records are not deleted by any route.

**Sent.** The collection name, the document id, `updated_at`, the field schema and the first 2,000 characters of the row as JSON go to the model through the platform's model call (`k9o.ai.generate`). The extension calls no other host.

**Permissions held.** `documents` propose and read on `dq_findings` and `dq_runs`, `documents` delete on `dq_findings`, and `ai` generate for the two models it declares, `phi-3-mini` and `mistral-7b`. It holds no write grant: every write is a proposal.

## 7. Limits

| Limit | Value |
|---|---|
| `collection`, `document_id`, field `name` | 1 to 128 characters |
| Fields per request | 1 to 100 |
| `enum_values` | up to 100 strings of up to 200 characters |
| `pattern` | up to 500 characters |
| Row sent to the model | the first 2,000 characters of its JSON |
| Rows per profile run | 1 to 25, each `document_id` unique in the run |
| Concurrent model calls in a run | 5 |
| Time budget of a run | 25 s; no new row starts once less than 8 s of it remain, and unstarted rows come back `not_started` |
| Model answer | up to 768 tokens, up to 25 anomalies |
| List page | default 50, maximum 500; at most the newest 1,000 matching findings are read |
| Quality history | `last_n` default 30, maximum 365 days; built from at most 1,000 findings |
| One erase call | up to 5,000 findings (50 rounds of 100) |
| Rate limit | none set by the extension |

## 8. Placeholders

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your gateway. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `<operator-token>` | An operator token. The snippets read it from `K9O_OPERATOR_TOKEN`. It is the access token from a Console sign-in or from CLI device login. A personal access token is refused. |
| `<run-id>`, `<finding-id>` | Ids returned by a profile or scan response. |

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | `<gateway-url>` |
| `K9O_PROJECT_SLUG` | `<project-slug>` |
| `K9O_OPERATOR_TOKEN` | The operator token. |

Every route is under `<gateway-url>/@<project-slug>/extensions/data-quality-cleansing-agent/api`.

## 9. Where to go next

- [Usage guide](usage-guide.md): send a first row, profile a batch, approve and read results, erase a row's findings, and what the agent is told.
- [API reference](api-reference.md): every route, the collections, the settings and the errors.
