#!/usr/bin/env bash
set -uo pipefail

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
if [ "$OPTIND" -eq 1 ]; then
    SYNC_USER=true
    SYNC_INFRA=true
fi

echo "--- 📦 Starting git commit & GitHub sync ---"

git_push_safe() {
    local use_sudo_push="${1:-false}"
    if [ "$use_sudo_push" = true ] && [ "$(id -u)" -eq 0 ]; then
        sudo -u kevin git push
    else
        git push
    fi
}

all_staged_are_vault() {
    local file has_files=false
    while IFS= read -r file; do
        [ -z "$file" ] && continue
        has_files=true
        # Gelöschte Dateien oder nicht-Vault-Dateien -> normal über lumen draft
        if [ ! -f "$file" ] || ! head -n 1 "$file" 2>/dev/null | grep -q '^\$ANSIBLE_VAULT;'; then
            return 1
        fi
    done < <(git diff --cached --name-only)

    [ "$has_files" = true ]
}

commit_and_push_repo() {
    local repo_dir="$1"
    local label="$2"
    local use_sudo_push="${3:-false}"
    local is_submodule="${4:-false}"

    echo "» Verarbeite ${label}..."
    (
        cd "$repo_dir" || exit 1

        # Bei Submodules sicherstellen, dass wir nicht auf einem Detached HEAD committen/pushen
        if [ "$is_submodule" = true ] && ! git symbolic-ref -q HEAD >/dev/null; then
            local head_sha main_sha
            head_sha="$(git rev-parse HEAD)"
            main_sha="$(git rev-parse --verify main 2>/dev/null || true)"
            if [ -n "$main_sha" ] && [ "$head_sha" = "$main_sha" ]; then
                git checkout main >/dev/null || exit 1
            else
                echo "  Fehler: Submodule ${label} ist im Detached HEAD und weicht von 'main' ab. Bitte manuell prüfen." >&2
                exit 1
            fi
        fi

        git add .
        if ! git diff --cached --quiet; then
            local commit_msg
            if all_staged_are_vault; then
                local changed_files
                changed_files="$(git diff --cached --name-only | paste -sd ', ' -)"
                commit_msg="chore(secrets): update ${changed_files}"
                echo "  Ansible-Vault-Änderung erkannt (überspringe lumen): ${commit_msg}"
            else
                commit_msg="$(lumen draft)" || {
                    echo "  Fehler: lumen draft fehlgeschlagen in ${label}." >&2
                    exit 1
                }
                if [ -z "$commit_msg" ]; then
                    echo "  Fehler: Leere Commit-Message von lumen draft in ${label}." >&2
                    exit 1
                fi
            fi

            printf '%s\n' "$commit_msg" | git commit -F - || exit 1
            git_push_safe "$use_sudo_push" || exit 1
        else
            # Prüfen, ob bereits lokale, noch nicht gepushte Commits vorhanden sind
            local ahead
            ahead="$(git rev-list --count '@{u}..HEAD' 2>/dev/null || echo 0)"
            if [ "$ahead" -gt 0 ]; then
                echo "  ${ahead} ungesendete(r) Commit(s) in ${label} – pushe..."
                git_push_safe "$use_sudo_push" || exit 1
            else
                echo "  Keine Änderungen in ${label}."
            fi
        fi
    )
}

sync_repo_with_submodules() {
    local repo_dir="$1"
    local label="$2"
    local use_sudo_push="${3:-false}"

    # 1. Eventuelle Submodules zuerst committen & pushen (damit der Parent-Repo-Pointer immer auf gepushte Commits zeigt)
    if [ -f "$repo_dir/.gitmodules" ]; then
        local sub_path
        while IFS= read -r sub_path; do
            [ -z "$sub_path" ] && continue
            if [ -e "$repo_dir/$sub_path/.git" ]; then
                commit_and_push_repo "$repo_dir/$sub_path" "${label}/${sub_path} (submodule)" "$use_sudo_push" true || return 1
            else
                echo "  Hinweis: Submodule ${label}/${sub_path} ist nicht initialisiert (überspringe)."
            fi
        done < <(git -C "$repo_dir" config --file .gitmodules --get-regexp '^submodule\..*\.path$' 2>/dev/null | awk '{print $2}')
    fi

    # 2. Danach Hauptrepo committen & pushen (inkl. aktualisiertem Submodule-Zeiger)
    commit_and_push_repo "$repo_dir" "$label" "$use_sudo_push" false
}

# 1. User Dotfiles
if [ "$SYNC_USER" = true ]; then
    sync_repo_with_submodules "$HOME/.dotfiles" "~/.dotfiles" false || exit 1
fi

echo "--------------------------------------------"

# 2. Infrastructure Monorepo (inkl. Submodule z. B. host_vars -> privates secrets-Repo)
if [ "$SYNC_INFRA" = true ]; then
    sync_repo_with_submodules "/opt/infrastructure" "/opt/infrastructure" true || exit 1
fi

echo "--- ✅ Sync done ---"
