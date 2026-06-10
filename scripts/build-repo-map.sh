#!/bin/sh
set -eu

ROOT="${1:-$(pwd)}"
COPILOT_DIR="$ROOT/.copilot"
ENTRY_DIR="$COPILOT_DIR/repo-map.d/entries"
META_FILE="$COPILOT_DIR/repo-map.d/files.tsv"
OUT="$COPILOT_DIR/repo-map.md"

mkdir -p "$ENTRY_DIR"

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

role_for() {
  case "$1" in
    *Test*|*Tests*|test|tests) echo "tests" ;;
    *Api*|*Web*|*Server*) echo "web/api host" ;;
    *Client*|*Blazor*) echo "Blazor/client UI" ;;
    *Data*|*Persistence*|*Repository*|*Repositories*) echo "data access" ;;
    *Domain*|*Core*) echo "domain/core" ;;
    *Service*|*Services*) echo "services" ;;
    *Migration*|*Migrations*) echo "database migrations" ;;
    *) echo "project/folder" ;;
  esac
}

emit_tree() {
  echo "## Folder Tree"
  echo
  find "$ROOT" -path "$ROOT/.git" -prune -o -path "$ROOT/bin" -prune -o -path "$ROOT/obj" -prune -o -path "$ROOT/node_modules" -prune -o -path "$ROOT/packages" -prune -o -type d -print \
    | sed "s#^$ROOT/##" \
    | awk 'NF && gsub("/", "/") <= 2 { print }' \
    | sort \
    | while IFS= read -r d; do
        base=$(basename "$d")
        depth=$(printf '%s\n' "$d" | awk -F/ '{print NF-1}')
        indent=$(awk -v n="$depth" 'BEGIN { for (i = 0; i < n * 2; i++) printf " " }')
        printf '%s- %s/ (%s)\n' "$indent" "$d" "$(role_for "$base")"
      done
  echo
}

emit_conventions() {
  echo "## Conventions"
  echo
  projects=$(rg --files "$ROOT" -g '*.csproj' -g '!bin/**' -g '!obj/**' | sed "s#^$ROOT/##" | paste -sd ', ' - || true)
  echo "- Projects: $projects"
  echo "- DI registrations:"
  rg -n --no-heading 'AddScoped|AddTransient|AddSingleton|TryAdd|Configure<|AddDbContext|AddHttpClient' "$ROOT" -g '*.cs' -g '!bin/**' -g '!obj/**' 2>/dev/null | sed "s#^$ROOT/##" | head -80 | sed 's/^/  - /' || true
  echo "- Error handling:"
  rg -n --no-heading 'try[[:space:]]*\{|catch[[:space:]]*\(|ILogger|LogError|Problem\(|Results\.Problem|throw new' "$ROOT" -g '*.cs' -g '!bin/**' -g '!obj/**' 2>/dev/null | sed "s#^$ROOT/##" | head -80 | sed 's/^/  - /' || true
  echo "- Test layout:"
  rg --files "$ROOT" -g '*Test*.cs' -g '*Tests*.cs' -g '!bin/**' -g '!obj/**' 2>/dev/null | sed "s#^$ROOT/##" | head -80 | sed 's/^/  - /' || true
  echo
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

extract_file() {
  file=$1
  rel=${file#"$ROOT"/}
  entry="$ENTRY_DIR/$(safe_name "$rel").md"
  case "$file" in
    *.cs) extract_cs "$file" "$rel" > "$entry" ;;
    *.razor) extract_razor "$file" "$rel" > "$entry" ;;
    *.sql) entry="$ENTRY_DIR/$(safe_name "$rel")._sql.md"; extract_sql "$file" "$rel" > "$entry" ;;
    *) return 0 ;;
  esac
  printf '%s\t%s\t%s\t%s\n' "$rel" "$(hash_file "$file")" "$(mtime_file "$file")" "$entry" >> "$META_FILE.tmp"
}

rm -rf "$ENTRY_DIR"
mkdir -p "$ENTRY_DIR"
: > "$META_FILE.tmp"

rg --files "$ROOT" -g '*.cs' -g '*.razor' -g '*.sql' -g '!bin/**' -g '!obj/**' -g '!node_modules/**' -g '!packages/**' -g '!publish/**' \
  | sort \
  | while IFS= read -r file; do
      extract_file "$file"
    done

mv "$META_FILE.tmp" "$META_FILE"

{
  echo "# Repo Map"
  echo
  echo "Generated: $(date -u +'%Y-%m-%dT%H:%M:%SZ')"
  echo
  emit_tree
  echo "## Type & API Index"
  echo
  find "$ENTRY_DIR" -type f -name '*.md' ! -name '*._sql.md' -print | sort | while IFS= read -r e; do cat "$e"; done
  echo "## SQL Schema Cache"
  echo
  find "$ENTRY_DIR" -type f -name '*._sql.md' -print | sort | while IFS= read -r e; do cat "$e"; done
  emit_conventions
  echo "## File Freshness"
  echo
  awk -F '\t' '{print "- " $1 " hash=" $2 " mtime=" $3}' "$META_FILE" | sort
} > "$OUT"

echo "$OUT"
