# Data Quality Cleansing Agent: usage guide

For integrators and operators. Each task starts from a project with the extension installed and ends in a result. Terms: a **proposal** is a finding or run record waiting in the project's Approvals queue; a **finding** is an approved record in the `dq_findings` collection; a **run record** is an approved record in `dq_runs`. Reference for every field and error: [API reference](api-reference.md).

Placeholders in the snippets: `<gateway-url>` (your gateway, read from `K9O_GATEWAY_URL`), `<project-slug>` (the project, read from `K9O_PROJECT_SLUG`), `<run-id>` and `<finding-id>` (ids a response returned), and the `K9O_OPERATOR_TOKEN` environment variable (an operator token with the role each task names).

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

## Create the collections

An operator creates the two collections in the Console (Data > Collections) before the first call; the extension does not create them. Use these exact names:

- `dq_findings`: one record per approved finding. The agent proposes into it, reads it and deletes from it.
- `dq_runs`: one record per approved profile run. The agent proposes into it and reads it.

A route that needs a collection that does not exist answers 409 `COLLECTION_MISSING` with `collection` naming it. Create that collection and call again.

## Tasks

1. [Scan the first row and read the proposal](#1-scan-the-first-row-and-read-the-proposal)
2. [Approve it and read the finding](#2-approve-it-and-read-the-finding)
3. [Profile a batch of rows](#3-profile-a-batch-of-rows)
4. [Read findings and quality history](#4-read-findings-and-quality-history)
5. [Erase a row's findings](#5-erase-a-rows-findings)
6. [Change what the agent is told](#6-change-what-the-agent-is-told)

## 1. Scan the first row and read the proposal

**Goal.** Send one row with its field schema and see the anomalies the agent proposes.

**Before you start.** The extension is installed. You hold an operator token with `PROJECT_EDITOR` or higher in `K9O_OPERATOR_TOKEN`. You have one row of a collection as JSON, the row's document id, the time it was last updated, and a field schema: for each field its `name`, its `type` (`string`, `number`, `boolean`, `datetime`, `enum`, `object` or `array`), and whether it is `required`.

**Steps.**

1. Call [`POST /rows/scan`](api-reference.md#post-rowsscan) with the operator token in the `authorization: Bearer` header. Send `collection`, `document_id`, `fields` (the field schema), `row` and `updated_at`.
2. Read the answer. It is HTTP 200 and carries `finding_id`, `collection`, `document_id`, `status`, `anomalies`, `row_quality_score` and `suggested_action`; the fields are listed under the route's Output in the reference.

**Check.** `status` is `queued`, every anomaly has a type from the six in the reference, and the proposal is in the project's Approvals queue. No finding exists yet, and `customers` is unchanged.

**When it goes wrong.**

- 400 `K9O_VALIDATION_ERROR`: `error` names the field, for example `fields[0].type must be one of string, number, boolean, datetime, enum, object, array`. Fix it and send again.
- 422 `DATA_QUALITY_CLEANSING_AGENT_MODEL_OUTPUT_INVALID`: the model's answer did not pass validation. Send again; nothing was queued.
- 502 `DATA_QUALITY_CLEANSING_AGENT_INFERENCE_FAILED` or `..._WRITE_FAILED`: a step failed before the proposal was queued. Send again.
- 409 `COLLECTION_MISSING`: `collection` names a collection an operator has not created. See [Create the collections](#create-the-collections), then send again.

**Next.** Approve the proposal.

## 2. Approve it and read the finding

**Goal.** Turn the proposal into a stored finding and read it.

**Before you start.** Task 1 is done. A project admin can open the platform approval queue.

**Steps.**

1. Before approval, call [`GET /findings/:finding_id`](api-reference.md#get-findingsfinding_id) with the `finding_id` from task 1. It answers 404 `DATA_QUALITY_CLEANSING_AGENT_FINDING_NOT_FOUND`, because nothing is stored yet.
2. An admin opens the platform approval queue, finds the proposal for collection `dq_findings`, reads the rationale (it gives the number of anomalies, the quality score and the action) and approves it.
3. Read the finding again with `snippets/illustrative/read-a-finding.sh` (curl: `snippets/illustrative/read-a-finding.sh`), with `<finding-id>` replaced by the `finding_id` from task 1:

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Read one approved finding. Replace <finding-id> with the finding_id a scan or profile response returned.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS "$BASE/findings/<finding-id>" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
```

The answer is HTTP 200 with the stored record; its fields are listed under the route's Output in the reference.

**Check.** The 200 response carries `model` (`phi-3-mini` unless an admin set another) and a `dq_at` timestamp. Applying a `suggested_value` to your collection is a step you take in your own system; the agent never does it.

**When it goes wrong.**

- Still 404 after approval: the id is not the one from task 1, or the proposal was rejected. Check the Approvals queue.
- 502 `DATA_QUALITY_CLEANSING_AGENT_READ_FAILED`: the collection could not be read. Read again.

**Next.** Profile a batch.

## 3. Profile a batch of rows

**Goal.** Scan up to 25 rows of one collection in one request, record the run, and find duplicates in the batch.

**Before you start.** Role `PROJECT_EDITOR` or higher. You have the field schema and up to 25 rows, each with a `document_id` that is unique in the batch, a `row` and an `updated_at`. The agent does not read your collection, so you fetch the rows yourself. For a larger collection, send several runs.

**Steps.**

1. Send the batch with `snippets/illustrative/profile-a-batch.sh` (curl: `snippets/illustrative/profile-a-batch.sh`). `dedup_key` names a field; rows with an identical, non-empty value in it are returned as a duplicate group.

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Profile up to 25 rows of one collection in one request. Needs PROJECT_EDITOR or higher.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS -X POST "$BASE/collections/profile" \
  -H "authorization: Bearer $OPERATOR_TOKEN" \
  -H "content-type: application/json" \
  -d '{
    "collection": "customers",
    "fields": [
      { "name": "email", "type": "string", "required": true, "pattern": "^[^@\\s]+@[^@\\s]+\\.[a-z]{2,}$" },
      { "name": "age", "type": "number", "required": false, "min": 0, "max": 120 },
      { "name": "country", "type": "enum", "required": true, "enum_values": ["US", "GB", "NG", "DE"] }
    ],
    "rows": [
      { "document_id": "d1", "row": { "email": "bo@example.com", "age": 41, "country": "US" }, "updated_at": "2026-03-02T08:00:00Z" },
      { "document_id": "d2", "row": { "email": "cy@example.com", "age": 410, "country": "" }, "updated_at": "2026-03-02T08:00:00Z" },
      { "document_id": "d3", "row": { "email": "bo@example.com", "age": 400, "country": "NG" }, "updated_at": "2026-03-02T08:00:00Z" }
    ],
    "dedup_key": "email"
  }'
```

2. The answer is HTTP 200 once every row has been tried or the 25 s budget has ended. Its fields (`run_id`, `status`, the row counts, `quality_score`, `record_status`, `duplicate_groups` and `results`) are listed under the route's Output in the reference. Read `status` and each result's `ok` and `code`: HTTP 200 does not mean every row scanned.
3. An admin approves the run's proposals in the platform approval queue: one `dq_runs` proposal for the run record and one `dq_findings` proposal for each row that scanned.
4. Read the run record with `snippets/illustrative/read-a-run.sh` (curl: `snippets/illustrative/read-a-run.sh`), with `<run-id>` replaced:

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Read one approved profile-run record. Replace <run-id> with the run_id the profile response returned.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS "$BASE/runs/<run-id>/status" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
```

It answers HTTP 200 with the counts and the mean score, no row data; the fields are listed under the route's Output in the reference.

**Check.** `succeeded + failed + not_started` equals `row_count`. `status` is `completed` when every row scanned, `failed` when none did and `partial` otherwise. Before the run record is approved, the status route answers 404 `DATA_QUALITY_CLEANSING_AGENT_PROFILE_RUN_NOT_FOUND`.

**When it goes wrong.**

- 422 `DATA_QUALITY_CLEANSING_AGENT_PROFILE_RUN_TOO_LARGE`: more than 25 rows. Split them.
- 400 `K9O_VALIDATION_ERROR`: for example `dedup_key must name one of the fields` or `rows[1].document_id repeats an earlier row`.
- `not_started` is above 0: the 25 s budget ran out. Send those rows again in a new run.
- `failed` is above 0: read the `code` of each failed row; resend those rows.

**Next.** Read the results.

## 4. Read findings and quality history

**Goal.** List approved findings, narrow them to a run, and see how quality moves day by day.

**Before you start.** Role `PROJECT_VIEWER` or higher. Some findings are approved.

**Steps.**

1. List findings with `snippets/illustrative/list-findings.sh` (curl: `snippets/illustrative/list-findings.sh`). Filters: `collection`, `document_id`, `run_id`, `suggested_action`; the order is newest first.

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# List approved findings, newest first. Add &cursor=<next_cursor> for the next page.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS "$BASE/findings?collection=customers&limit=100" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
```

2. Each page is HTTP 200 with `items` and, while more remain, `next_cursor`, an opaque string you pass back as `cursor`. The item fields are those of a finding in the reference.
3. Read the quality history of a collection with `snippets/illustrative/read-quality-history.sh` (curl: `snippets/illustrative/read-quality-history.sh`):

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Read the mean row quality per day of one collection. Needs PROJECT_VIEWER or higher.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS "$BASE/collections/customers/quality-history?last_n=7" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
```

It answers HTTP 200 with one point per UTC day, oldest first. `quality_score` is the mean `row_quality_score` of that day's approved findings and `row_count` is how many findings it averages.

**Check.** Each finding appears once. The history has a point for each day that has approved findings.

**When it goes wrong.**

- 400 `K9O_VALIDATION_ERROR` with `suggested_action must be one of auto_fix, flag_for_review, delete, ignore`, `limit must be an integer from 1 to 500`, `last_n must be an integer from 1 to 365` or `cursor is not a cursor this route returned`: use a value the message allows, and a cursor exactly as returned.
- A collection with more than 1,000 approved findings: the list and the history read at most 1,000 matching findings.

**Next.** Erase a row's findings when asked.

## 5. Erase a row's findings

**Goal.** Delete every approved finding of one scanned row.

**Before you start.** Role `PROJECT_ADMIN`. You have the `collection` and `document_id` as sent in the scan.

**Steps.**

1. Run `snippets/illustrative/erase-a-rows-findings.sh` (curl: `snippets/illustrative/erase-a-rows-findings.sh`).

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Delete every approved finding of one scanned row. Needs PROJECT_ADMIN.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS -X DELETE "$BASE/collections/customers/documents/cust-1/findings" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
```

2. The answer is HTTP 200 with `collection`, `document_id` and `deleted`, the number of findings deleted.
3. Call again. The second answer is `"deleted": 0`.
4. When the platform erases a subject, it calls the agent's erasure route (`POST /erasure`). The agent holds `scanned_document`, the id of a row in your own collection, which is neither an email address nor a platform user id, so it can match nothing to the subject and answers `deleted: 0`, `not_found: 1`; the receipt shows that answer. Run the call above for the records themselves.

**Check.** A second call returns `deleted` 0, and the row no longer appears in `GET /findings?document_id=...`.

**When it goes wrong.**

- 409 `DATA_QUALITY_CLEANSING_AGENT_ERASE_QUEUED`: a project approval policy on the collection queued the delete. Nothing changed for that record and the erasure is not complete. Approve the queued deletion or lift the policy, then call again. Findings deleted before the queued one stay deleted.
- 502 `DATA_QUALITY_CLEANSING_AGENT_ERASE_FAILED`: the delete stopped part-way. Call again to continue.
- Proposals still in Approvals are not reachable by this route; a checker rejects them there. Run records in `dq_runs` hold no row data and are not deleted by this route.

**Next.** None. The route deletes only this agent's own findings and never touches the scanned collection.

## 6. Change what the agent is told

**Goal.** Control what the model reads for a row.

**Before you start.** Tasks 1 and 3 are done. No request field changes the system prompt, the model or the temperature, and a `model` field in a body is ignored. The model is the one in the `default_inference_model` setting, `phi-3-mini` unless an admin changed it; the outlier settings change the prompt as described in the API reference.

**Steps.**

1. Describe each field in the schema. A field's `required`, `pattern`, `enum_values`, `min` and `max` are written into the prompt as constraints, and the model weighs them. A field you leave out of the schema has no constraint line.
2. Choose the row you send. The model reads the row as JSON up to its first 2,000 characters. Send the fields that matter and drop large ones such as long text.
3. Send a true `updated_at`. The model reads it as the signal for `stale`.

**Check.** Scan the same row with a stricter schema (for example add `max` to `age`) and compare the anomalies.

**When it goes wrong.**

- A real problem in a field near the end of a large row is not reported: it is beyond 2,000 characters. Send fewer fields.
- A rule in `pattern` is not enforced to the letter: the model reads it, the agent does not run it. Check hard rules in your own system.

**Next.** Back to [task 1](#1-scan-the-first-row-and-read-the-proposal).
