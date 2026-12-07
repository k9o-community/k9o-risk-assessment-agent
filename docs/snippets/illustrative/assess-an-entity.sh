#!/bin/sh
# Assess one entity. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/subjects/assess" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "entity_id": "cust-1001",
    "entity_type": "customer",
    "attributes": { "credit_score": 690, "debt_to_income_ratio": 0.32, "employment_years": 4, "annual_income_usd": 75000 },
    "trigger_reason": "customer.created",
    "context_summary": "New retail customer with two missed payments on a previous account."
  }'
