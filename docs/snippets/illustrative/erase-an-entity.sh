#!/bin/sh
# Remove every approved assessment of one entity. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS -X DELETE \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/subjects/cust-1001/assessments" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
