#!/bin/sh
# Read the mean row quality per day of one collection. Needs PROJECT_VIEWER or higher.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS "$BASE/collections/customers/quality-history?last_n=7" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
