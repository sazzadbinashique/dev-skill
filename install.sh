#!/usr/bin/env bash
# Installs ./skills into ~/.claude/skills (Linux, macOS, Git Bash, WSL).
# Non-destructive: new skills are copied, identical ones skipped, changed ones backed up
# to ~/.claude/skill-backups/<timestamp>/ before replacement. Unrelated skills are never touched.
#
# Usage: ./install.sh [--dry-run] [--project <path>] [skill-name ...]
#   --project <path>  install into <path>/.claude/skills (project-scoped) instead of ~/.claude/skills
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="$SCRIPT_DIR/skills"
TARGET="${CLAUDE_HOME:-$HOME/.claude}/skills"
# Backups always go to the user profile, never into a project (so they are never committed)
BACKUP_ROOT="${CLAUDE_HOME:-$HOME/.claude}/skill-backups/$(date +%Y%m%d-%H%M%S)"

DRY_RUN=0
ONLY=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --project)
      [[ -d "${2:-}" ]] || { echo "Project directory not found: ${2:-}" >&2; exit 1; }
      TARGET="$(cd "$2" && pwd)/.claude/skills"; shift ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) ONLY+=("$1") ;;
  esac
  shift
done

[[ -d "$SOURCE" ]] || { echo "Source not found: $SOURCE" >&2; exit 1; }
[[ $DRY_RUN -eq 1 ]] || mkdir -p "$TARGET"

installed=0 updated=0 unchanged=0

for dir in "$SOURCE"/*/; do
  name="$(basename "$dir")"
  [[ -f "$dir/SKILL.md" ]] || continue
  if [[ ${#ONLY[@]} -gt 0 ]] && [[ ! " ${ONLY[*]} " =~ " $name " ]]; then continue; fi

  dest="$TARGET/$name"
  if [[ ! -e "$dest" ]]; then
    echo "[install]   $name"
    [[ $DRY_RUN -eq 1 ]] || cp -R "${dir%/}" "$dest"
    installed=$((installed + 1))
  elif diff -rq "${dir%/}" "$dest" >/dev/null 2>&1; then
    echo "[unchanged] $name"
    unchanged=$((unchanged + 1))
  else
    echo "[update]    $name  (backup -> $BACKUP_ROOT/$name)"
    if [[ $DRY_RUN -eq 0 ]]; then
      mkdir -p "$BACKUP_ROOT"
      mv "$dest" "$BACKUP_ROOT/$name"
      cp -R "${dir%/}" "$dest"
    fi
    updated=$((updated + 1))
  fi
done

echo
[[ $DRY_RUN -eq 1 ]] && echo "Dry run: nothing changed."
echo "Installed: $installed  Updated: $updated  Unchanged: $unchanged"
echo "Target: $TARGET"
echo "Restart Claude Code (or start a new session) to load new skills."
