#!/bin/sh
# Read an entity's approved assessments, newest first. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_VIEWER or higher).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/subjects/cust-1001/score-history?last_n=5" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
