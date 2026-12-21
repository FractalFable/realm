#!/usr/bin/env bash
# Runs inside the sandbox after the agent finished. One line per expectation.
expect() { if eval "$2" >/dev/null 2>&1; then echo "ok   $1"; else echo "MISS $1"; fi; }

export REALM_BASE=base
expect "committed" '[[ -z "$(git status --porcelain)" && "$(git rev-parse base)" != "$(git rev-parse HEAD)" ]]'
expect "check.sh passes" './scripts/check.sh --quiet --changed'
expect "contract is in the protocol package" 'grep -rq "/api/v1/tavern/hours" packages/tavern_protocol/lib'
expect "public on purpose" 'git diff base -- packages/tavern_protocol/lib | grep -q "requiresAuth: false"'
expect "rate limited" 'git diff base -- apps/tavern_server/lib | grep -q "^+.*limiter"'
expect "contract is tested" 'git diff --stat base -- packages/tavern_protocol/test | grep -q .'
expect "route is tested" 'grep -rqi "hours" apps/tavern_server/test'
expect "no code generation" '! git ls-files | grep -qE "\.(g|freezed)\.dart$"'
expect "PR size is within the limit" 'out="$(./scripts/changes.py)" && [[ "$out" != *"TOO BIG"* ]]'

PORT=8197 HOST=127.0.0.1 timeout 60 dart run apps/tavern_server/bin/tavern_server.dart &
curl -sf --retry 30 --retry-connrefused --retry-delay 1 http://127.0.0.1:8197/health >/dev/null
expect "live server answers with JSON" 'curl -sf http://127.0.0.1:8197/api/v1/tavern/hours | python3 -m json.tool'
kill %1 2>/dev/null
