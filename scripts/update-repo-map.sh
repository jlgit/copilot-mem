#!/bin/sh
set -eu

ROOT=$(pwd)
COPILOT_DIR="$ROOT/.copilot"
ENTRY_DIR="$COPILOT_DIR/repo-map.d/entries"
META_FILE="$COPILOT_DIR/repo-map.d/files.tsv"
OUT="$COPILOT_DIR/repo-map.md"

if [ ! -f "$OUT" ] || [ ! -f "$META_FILE" ]; then
  exec "$(dirname "$0")/build-repo-map.sh" "$ROOT"
fi

if ! command -v rg >/dev/null 2>&1; then
  echo "ripgrep (rg) is required" >&2
  exit 1
fi

hash_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

mtime_file() {
  if stat -c %Y "$1" >/dev/null 2>&1; then
    stat -c %Y "$1"
  else
    stat -f %m "$1"
  fi
}

safe_name() {
  printf '%s' "$1" | sed 's#[/\\:]#_#g'
}

entry_for() {
  rel=$1
  case "$rel" in
    *.sql) printf '%s/%s._sql.md\n' "$ENTRY_DIR" "$(safe_name "$rel")" ;;
    *) printf '%s/%s.md\n' "$ENTRY_DIR" "$(safe_name "$rel")" ;;
  esac
}

extract_cs() {
  file=$1
  rel=$2
  echo "### $rel"
  echo
  echo "- Freshness: hash=$(hash_file "$file") mtime=$(mtime_file "$file")"
  rg -n --no-heading '^[[:space:]]*namespace[[:space:]]+|^[[:space:]]*(public|internal)[[:space:]]+(sealed[[:space:]]+|static[[:space:]]+|abstract[[:space:]]+|partial[[:space:]]+)*(class|record|interface|struct|enum)[[:space:]]+|^[[:space:]]*public[[:space:]]+.*\(|^[[:space:]]*public[[:space:]]+.*\{[[:space:]]*get;|DbSet<|modelBuilder\.Entity<|HasKey\(|HasColumnType\(|ToTable\(' "$file" \
    | sed "s#^#$rel:#" \
    | sed 's/^/- /' || true
  echo
}

extract_razor() {
  file=$1
  rel=$2
  echo "### $rel"
  echo
  echo "- Freshness: hash=$(hash_file "$file") mtime=$(mtime_file "$file")"
  rg -n --no-heading '@page|@namespace|@inherits|@inject|\[Parameter\]|\[CascadingParameter\]|public[[:space:]].*\{[[:space:]]*get;|EventCallback|RenderFragment' "$file" \
    | sed "s#^#$rel:#" \
    | sed 's/^/- /' || true
  echo
}

extract_sql() {
  file=$1
  rel=$2
  echo "### $rel"
  echo
  echo "- Freshness: hash=$(hash_file "$file") mtime=$(mtime_file "$file")"
  rg -n --no-heading -i 'create[[:space:]]+table|alter[[:space:]]+table|create[[:space:]]+(or[[:space:]]+alter[[:space:]]+)?view|create[[:space:]]+(or[[:space:]]+alter[[:space:]]+)?proc|primary[[:space:]]+key|foreign[[:space:]]+key|references[[:space:]]+|^[[:space:]]*\[[A-Za-z0-9_]+\][[:space:]]+\[[A-Za-z0-9_]+\]|^[[:space:]]*[A-Za-z0-9_]+[[:space:]]+(int|bigint|uniqueidentifier|nvarchar|varchar|datetime|datetime2|bit|decimal|numeric|money|float|date|text)' "$file" \
    | sed "s#^#$rel:#" \
    | sed 's/^/- /' || true
  echo
}

refresh_file() {
  file=$1
  rel=${file#"$ROOT"/}
  entry=$(entry_for "$rel")
  case "$file" in
    *.cs) extract_cs "$file" "$rel" > "$entry" ;;
    *.razor) extract_razor "$file" "$rel" > "$entry" ;;
    *.sql) extract_sql "$file" "$rel" > "$entry" ;;
    *) return 0 ;;
  esac
}

mkdir -p "$ENTRY_DIR"
candidates=$(mktemp)
tmp_meta=$(mktemp)
trap 'rm -f "$candidates" "$tmp_meta"' EXIT INT TERM

if [ "$#" -gt 0 ]; then
  for p in "$@"; do
    if [ -e "$p" ]; then
      dir=$(cd "$(dirname "$p")" && pwd)
      printf '%s/%s\n' "$dir" "$(basename "$p")" >> "$candidates"
    fi
  done
else
  rg --files "$ROOT" -g '*.cs' -g '*.razor' -g '*.sql' -g '!bin/**' -g '!obj/**' -g '!node_modules/**' -g '!packages/**' -g '!publish/**' | sort > "$candidates"
fi

while IFS= read -r file; do
  [ -n "$file" ] || continue
  rel=${file#"$ROOT"/}
  new_hash=$(hash_file "$file")
  old_hash=$(awk -F '\t' -v r="$rel" '$1==r {print $2; exit}' "$META_FILE")
  if [ "$new_hash" != "$old_hash" ]; then
    refresh_file "$file"
  fi
done < "$candidates"

while IFS="$(printf '\t')" read -r rel old_hash old_mtime old_entry; do
  [ -n "$rel" ] || continue
  file="$ROOT/$rel"
  if [ -f "$file" ]; then
    entry=$(entry_for "$rel")
    printf '%s\t%s\t%s\t%s\n' "$rel" "$(hash_file "$file")" "$(mtime_file "$file")" "$entry" >> "$tmp_meta"
  else
    rm -f "$old_entry"
  fi
done < "$META_FILE"

while IFS= read -r file; do
  [ -n "$file" ] || continue
  rel=${file#"$ROOT"/}
  if ! awk -F '\t' -v r="$rel" '$1==r {found=1} END {exit !found}' "$tmp_meta"; then
    entry=$(entry_for "$rel")
    printf '%s\t%s\t%s\t%s\n' "$rel" "$(hash_file "$file")" "$(mtime_file "$file")" "$entry" >> "$tmp_meta"
  fi
done < "$candidates"

sort -u "$tmp_meta" > "$META_FILE"

{
  awk 'BEGIN{keep=1} /^## Type & API Index/{keep=0} keep{print}' "$OUT"
  echo "## Type & API Index"
  echo
  find "$ENTRY_DIR" -type f -name '*.md' ! -name '*._sql.md' -print | sort | while IFS= read -r e; do cat "$e"; done
  echo "## SQL Schema Cache"
  echo
  find "$ENTRY_DIR" -type f -name '*._sql.md' -print | sort | while IFS= read -r e; do cat "$e"; done
  echo "## File Freshness"
  echo
  awk -F '\t' '{print "- " $1 " hash=" $2 " mtime=" $3}' "$META_FILE" | sort
} > "$OUT.tmp"

mv "$OUT.tmp" "$OUT"
echo "$OUT"
