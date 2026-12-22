#!/usr/bin/env bash
#
# Static scans for the defense step. Non-zero exit if either scanner has findings.
#
#   scripts/scan.sh                 # whole repo
#   scripts/scan.sh accounts/x/y/z  # one leaf or module

set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
target="${1:-.}"

rc=0
checkov -d "$target" --framework terraform --quiet --compact || rc=1
trivy config --exit-code 1 "$target" || rc=1
exit "$rc"
