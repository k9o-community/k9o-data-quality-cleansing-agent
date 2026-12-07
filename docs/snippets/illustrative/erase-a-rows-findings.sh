#!/bin/sh
# Delete every approved finding of one scanned row. Needs PROJECT_ADMIN.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS -X DELETE "$BASE/collections/customers/documents/cust-1/findings" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
