#!/bin/sh
# Read one approved finding. Replace <finding-id> with the finding_id a scan or profile response returned.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS "$BASE/findings/<finding-id>" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
