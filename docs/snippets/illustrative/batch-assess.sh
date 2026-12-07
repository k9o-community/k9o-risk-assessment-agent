#!/bin/sh
# Assess several entities in one call. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/risk-assessment-agent/api/subjects/batch-assess" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "subjects": [
      { "entity_id": "cust-2001", "entity_type": "customer", "attributes": { "credit_score": 690, "debt_to_income_ratio": 0.32, "employment_years": 4, "annual_income_usd": 75000 }, "trigger_reason": "customer.created", "context_summary": "" },
      { "entity_id": "cust-2002", "entity_type": "customer", "attributes": { "credit_score": 690, "debt_to_income_ratio": 0.32, "employment_years": 4, "annual_income_usd": 75000 }, "trigger_reason": "customer.created", "context_summary": "" },
      { "entity_id": "cust-2003", "entity_type": "customer", "attributes": { "credit_score": 690, "debt_to_income_ratio": 0.32, "employment_years": 4, "annual_income_usd": 75000 }, "trigger_reason": "customer.created", "context_summary": "" }
    ]
  }'
