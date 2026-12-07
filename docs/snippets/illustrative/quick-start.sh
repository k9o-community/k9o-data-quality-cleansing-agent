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
