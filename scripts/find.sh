#!/bin/sh
set -eu

QUERY=${1:-}
if [ -z "$QUERY" ]; then
  echo "usage: find.sh <query> [path ...]" >&2
  exit 2
fi
shift

if ! command -v rg >/dev/null 2>&1; then
  echo "ripgrep (rg) is required" >&2
  exit 1
fi

if [ "$#" -eq 0 ]; then
  set -- .
fi

rg -n --context 2 --smart-case --hidden \
  -g '!bin/**' -g '!obj/**' -g '!node_modules/**' -g '!packages/**' -g '!publish/**' -g '!coverage/**' \
  "$QUERY" "$@" | head -240
