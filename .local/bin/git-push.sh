#!/usr/bin/env bash

SYNC_USER=false
SYNC_INFRA=false

# Flag-Verarbeitung
while getopts "ui" opt; do
  case $opt in
    u) SYNC_USER=true ;;
    i) SYNC_INFRA=true ;;
    *) echo "Usage: $0 [-u] [-i]"; exit 1 ;;
  esac
done

# Wenn kein Parameter übergeben wurde, beides auf "true" setzen
if [ $OPTIND -eq 1 ]; then
    SYNC_USER=true
    SYNC_INFRA=true
fi

echo "--- 📦 Starting git commit & GitHub sync ---"

commit_and_push() {
    local repo_dir="$1"
    local label="$2"
    local use_sudo_push="${3:-false}"

    echo "» Verarbeite ${label}..."
    (
        cd "$repo_dir" || exit 1
        git add .
        if git diff --cached --quiet; then
            echo "  Keine Änderungen in ${label}."
            exit 0
        fi

        local commit_msg
        commit_msg="$(lumen draft)" || {
            echo "  Fehler: lumen draft fehlgeschlagen in ${label}." >&2
            exit 1
        }
        if [ -z "$commit_msg" ]; then
            echo "  Fehler: Leere Commit-Message von lumen draft in ${label}." >&2
            exit 1
        fi

        printf '%s\n' "$commit_msg" | git commit -F - || exit 1

        if [ "$use_sudo_push" = true ] && [ "$(id -u)" -eq 0 ]; then
            sudo -u kevin git push
        else
            git push
        fi
    )
}

# 1. User Dotfiles
if [ "$SYNC_USER" = true ]; then
    commit_and_push "$HOME/.dotfiles" "~/.dotfiles" false
fi

echo "--------------------------------------------"

# 2. Infrastructure Monorepo
if [ "$SYNC_INFRA" = true ]; then
    commit_and_push "/opt/infrastructure" "/opt/infrastructure" true
fi

echo "--- ✅ Sync done ---"
