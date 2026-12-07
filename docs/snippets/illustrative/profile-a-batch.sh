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
