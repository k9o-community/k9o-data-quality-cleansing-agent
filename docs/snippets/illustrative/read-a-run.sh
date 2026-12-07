#!/bin/sh
# Read one approved profile-run record. Replace <run-id> with the run_id the profile response returned.
GATEWAY_URL="<gateway-url>"
PROJECT_SLUG="<project-slug>"
: "${OPERATOR_TOKEN:?set OPERATOR_TOKEN to an operator token}"
BASE="$GATEWAY_URL/@$PROJECT_SLUG/extensions/data-quality-cleansing-agent/api"

curl -sS "$BASE/runs/<run-id>/status" \
  -H "authorization: Bearer $OPERATOR_TOKEN"
