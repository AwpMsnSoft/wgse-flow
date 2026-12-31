#!/usr/bin/env bash
# run.sh - run the whole test suite. Needs jq on PATH; clones bats-core into
# .bats-core on first use (or point BATS at an existing bats binary).
set -euo pipefail
cd "$(dirname "$0")/.."

command -v jq >/dev/null 2>&1 || { echo "test/run.sh: jq is needed on PATH" >&2; exit 1; }

BATS="${BATS:-}"
if [[ -z "$BATS" ]]; then
  if command -v bats >/dev/null 2>&1; then
    BATS=bats
  else
    root="${BATS_CORE_DIR:-$PWD/.bats-core}"
    [[ -d "$root" ]] || git clone --depth 1 https://github.com/bats-core/bats-core.git "$root"
    BATS="$root/bin/bats"
  fi
fi

chmod +x git-wgse-flow install.sh test/fake-bin/gh 2>/dev/null || true
exec "$BATS" --print-output-on-failure test/*.bats
