#!/usr/bin/env bash
#
# Blocks anything that ties this repo to a real AWS estate from being committed.
# This repo is public; a leak in git history is permanent.
#
#   scripts/check-sanitized.sh            # whole working tree
#   scripts/check-sanitized.sh --staged   # staged changes only (the pre-commit hook)
#   scripts/check-sanitized.sh --file F   # one file (the commit-msg hook passes the message)
#
# Placeholders that pass: account IDs made of one repeated digit (111111111111) or AWS's
# documented 123456789012, and emails @example.com / @example.org.
#
# Private patterns (names, domains) go in personal/denylist.txt, one extended regex per
# line, '#' for comments. That file is gitignored, so the denylist itself never publishes
# what it protects. Matching is case-insensitive.

set -uo pipefail
cd "$(git rev-parse --show-toplevel)"

PATTERNS=(
  '\b[0-9]{12}\b'                             # AWS account ID
  '\bo-[a-z0-9]{10,32}\b'                     # organization ID
  '\bou-[a-z0-9]{4,32}-[a-z0-9]{8,32}\b'      # OU ID
  '\br-[a-z0-9]{4,32}\b'                      # org root ID
  '\bp-[a-z0-9]{8,128}\b'                     # org policy ID
  'ssoins-[a-f0-9]{16}'                       # Identity Center instance
  '\bd-[a-f0-9]{10}\b'                        # identity store
  '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'  # email
)
DENYLIST=personal/denylist.txt
if [ -f "$DENYLIST" ]; then
  while IFS= read -r p; do PATTERNS+=("$p"); done < <(grep -vE '^[[:space:]]*(#|$)' "$DENYLIST")
fi
ALLOW='\b([0-9])\1{11}\b|\b123456789012\b|@example\.(com|org)\b|noreply@'

if [ "${1:-}" = "--staged" ]; then
  files=$(git diff --cached --name-only --diff-filter=ACMR)
elif [ "${1:-}" = "--file" ]; then
  files=$2
else
  files=$(git ls-files --cached --others --exclude-standard)
fi

hits=0
for f in $files; do
  [ -f "$f" ] || continue
  for p in "${PATTERNS[@]}"; do
    # BSD grep has no -P, so the allowlist is a second pass over the matched text.
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      echo "$line" | cut -d: -f2- | grep -oiE "$p" | grep -viE "$ALLOW" >/dev/null || continue
      echo "  $f:$line"
      hits=$((hits + 1))
    done < <(grep -niE "$p" "$f" 2>/dev/null)
  done
done

secrets=0
if [ "${1:-}" = "--staged" ]; then
  gitleaks git --pre-commit --staged --no-banner --redact || secrets=1
elif [ "${1:-}" = "--file" ]; then
  gitleaks dir --no-banner --redact "$2" || secrets=1
else
  gitleaks dir --no-banner --redact . || secrets=1
fi

if [ "$hits" -gt 0 ] || [ "$secrets" -ne 0 ]; then
  echo
  echo "BLOCKED: $hits identifying match(es)$([ "$secrets" -ne 0 ] && echo ', plus gitleaks findings')."
  echo "Replace with placeholders (111111111111, lz-, @example.com) before committing."
  exit 1
fi
[ -f "$DENYLIST" ] || echo "note: no $DENYLIST, so only the generic patterns ran"
echo "check-sanitized: clean"
