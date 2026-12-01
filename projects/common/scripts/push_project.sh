#!/usr/bin/env bash
# push_project.sh - Tests, Sync, Vorschau, Passwort-Check, Commit & Push
# Aufruf: common/scripts/push_project.sh [-n] [--no-test] -m "Titel" [-b "Text"] PROJ ...
#   PROJ = Ordnername in der WSL-Arbeitskopie (z. B. 18_d_flipflop, common)
#   -n         nur Vorschau, kein Commit
#   --no-test  sim.sh / test_sw.sh nicht ausfuehren
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${BASE:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
REPO="${REPO:-$HOME/git/MYD-C7Z020}"
SYNC="$SCRIPT_DIR/sync_to_repo.sh"
[[ -x "$SYNC" ]] || { echo "FEHLER: $SYNC fehlt" >&2; exit 1; }
if [[ "$(realpath "$BASE")" == "$(realpath -m "$REPO/projects")" ]]; then
    echo "FEHLER: aus der Repo-Kopie gestartet - nur aus der WSL-Arbeitskopie verwenden" >&2; exit 1
fi
DRY=0; TEST=1; TITLE=""; BODY=""; PROJS=()

usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-1}"; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--dry-run) DRY=1 ;;
        --no-test)    TEST=0 ;;
        -m) TITLE="${2:-}"; shift ;;
        -b) BODY="${2:-}"; shift ;;
        -h|--help) usage 0 ;;
        -*) echo "Unbekannte Option: $1" >&2; usage ;;
        *)  PROJS+=("$1") ;;
    esac
    shift
done
[[ ${#PROJS[@]} -gt 0 ]] || { echo "FEHLER: kein Projekt angegeben" >&2; usage; }
[[ $DRY -eq 1 || -n "$TITLE" ]] || { echo "FEHLER: -m \"Titel\" fehlt" >&2; usage; }

g() { git -C "$REPO" "$@"; }
step() { printf '\n=== %s ===\n' "$*"; }

PATHS=()
for p in "${PROJS[@]}"; do
    [[ -d "$BASE/$p" ]] || { echo "FEHLER: $BASE/$p fehlt" >&2; exit 1; }
    PATHS+=("projects/$p")
done

if [[ $TEST -eq 1 ]]; then
    for p in "${PROJS[@]}"; do
        [[ "$p" == common ]] && continue
        for t in sim.sh test_sw.sh; do
            [[ -x "$BASE/$p/scripts/$t" ]] || continue
            step "Test $p/$t"
            log="/tmp/push_${p}_${t%.sh}.log"
            if ! "$BASE/$p/scripts/$t" >"$log" 2>&1; then
                tail -20 "$log"; echo "ABBRUCH: $p/$t fehlgeschlagen ($log)" >&2; exit 1
            fi
            grep -E "Summary|_OK$" "$log" || tail -1 "$log"
        done
    done
fi

step "Sync nach $REPO"
SRC="$BASE" REPO="$REPO" "$SYNC" "${PROJS[@]}"
for p in "${PROJS[@]}"; do rm -rf "$REPO/projects/$p/build"; done

step "Aenderungen (wuerden gestaged)"
CHANGES=$(g add --sparse -A --dry-run -- "${PATHS[@]}")
if [[ -z "$CHANGES" ]]; then echo "Keine Aenderungen - nichts zu tun."; exit 0; fi
echo "$CHANGES"
g diff --stat -- "${PATHS[@]}" | tail -1

OTHER=$(g status --porcelain | grep -vE "^.. ($(IFS='|'; echo "${PATHS[*]}"))/" || true)
if [[ -n "$OTHER" ]]; then
    step "WARNUNG: weitere Aenderungen im Repo (werden NICHT committet)"
    echo "$OTHER"
fi

step "Passwort-Check"
HITS=""
for p in "${PATHS[@]}"; do
    for d in scripts sw vivado py; do
        [[ -d "$REPO/$p/$d" ]] || continue
        HITS+=$(grep -rInEi --exclude=push_project.sh 'passw|sshpass|secret' "$REPO/$p/$d" || true)
        HITS+=$(grep -rInEi --exclude=push_project.sh "token[^=:]{0,3}[:=][[:space:]]*[\"'][^\"']{8,}" "$REPO/$p/$d" || true)
    done
done
if [[ -n "$HITS" ]]; then echo "$HITS"; echo "ABBRUCH: verdaechtige Treffer" >&2; exit 1; fi
echo "sauber"

if [[ $DRY -eq 1 ]]; then step "Vorschau beendet (-n), nichts committet"; exit 0; fi

step "Commit-Nachricht"
echo "$TITLE"; [[ -n "$BODY" ]] && printf '\n%s\n' "$BODY"
read -r -p $'\nCommit & Push ausfuehren? [j/N] ' ans
[[ "$ans" == [jJyY] ]] || { echo "Abgebrochen, nichts committet."; exit 0; }

g add --sparse -A -- "${PATHS[@]}"
BAD=$(g diff --cached --name-only | grep -vE "^($(IFS='|'; echo "${PATHS[*]}"))/" || true)
if [[ -n "$BAD" ]]; then
    echo "$BAD"; echo "ABBRUCH: fremde Dateien im Index (git restore --staged ...)" >&2; exit 1
fi
if [[ -n "$BODY" ]]; then g commit -m "$TITLE" -m "$BODY"; else g commit -m "$TITLE"; fi
g pull --rebase --autostash || { echo "ABBRUCH: pull --rebase fehlgeschlagen, Commit liegt lokal (git status pruefen)" >&2; exit 1; }
g push
step "Fertig"
g log --oneline -3
