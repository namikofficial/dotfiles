---
name: postgres-query-debug
description: Use for slow queries, wrong results, lock contention, or bad execution plans in Postgres. Not for schema migration authoring.
---

# Postgres query debug

## Inputs required

SQL text, schema context, expected result, EXPLAIN (ANALYZE) output
if available. Connections: use the repo's dev-data pattern
(`dotfiles/ai/patterns/docker-dev-data.md`) — confirm container and
database identity before touching data.

## Process

1. Validate query logic before tuning performance.
2. Inspect indexes, joins, filters, and sort paths against the plan.
3. Recommend the smallest safe query or index change.

## Output

Diagnosis, suspected bottleneck, concrete SQL fix.

## Guardrails

Do not recommend destructive maintenance (DROP, TRUNCATE,
migration:fresh-style resets) casually; state data-loss impact first.
