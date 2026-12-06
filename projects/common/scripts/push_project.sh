#!/usr/bin/env bash
# push_project.sh - Tests, Sync, Vorschau, Passwort-Check, Commit & Push
# Aufruf: common/scripts/push_project.sh [-n] [--no-test] [--force] -m "Titel" [-b "Text"] PROJ ...
#   PROJ = Ordnername in der WSL-Arbeitskopie (z. B. 18_d_flipflop, common)
#   -n         nur Vorschau, kein Commit
#   --no-test  sim.sh / test_sw.sh nicht ausfuehren
#   --force    Upstream-Check ignorieren (fremde Repo-Aenderungen werden ueberschrieben)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${BASE:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
REPO="${REPO:-$HOME/git/MYD-C7Z020}"
SYNC="$SCRIPT_DIR/sync_to_repo.sh"
[[ -x "$SYNC" ]] || { echo "FEHLER: $SYNC fehlt" >&2; exit 1; }
if [[ "$(realpath "$BASE")" == "$(realpath -m "$REPO/projects")" ]]; then
    echo "FEHLER: aus der Repo-Kopie gestartet - nur aus der WSL-Arbeitskopie verwenden" >&2; exit 1
fi
DRY=0; TEST=1; FORCE=0; TITLE=""; BODY=""; PROJS=()
STATE="$BASE/.push_state"   # je Projekt: Repo-Commit, mit dem die Arbeitskopie zuletzt abgeglichen war

usage() { sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-1}"; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--dry-run) DRY=1 ;;
        --no-test)    TEST=0 ;;
        --force)      FORCE=1 ;;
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

# Upstream-Check: Aenderungen im Repo seit dem letzten Abgleich (z. B. GitHub-Web-Editor),
# die in der Arbeitskopie fehlen, wuerden vom Sync ueberschrieben -> abbrechen.
save_state() { mkdir -p "$STATE"; local h; h=$(g rev-parse HEAD); for p in "${PROJS[@]}"; do echo "$h" > "$STATE/$p"; done; }
step "Upstream-Check"
g pull -q --ff-only || { echo "ABBRUCH: Repo nicht per fast-forward aktualisierbar ($REPO, git status pruefen)" >&2; exit 1; }
CONFLICT=""
for p in "${PROJS[@]}"; do
    last=$(cat "$STATE/$p" 2>/dev/null || true)
    if [[ -z "$last" ]] || ! g cat-file -e "$last^{commit}" 2>/dev/null; then
        echo "$p: noch kein gespeicherter Abgleich - wird nach diesem Lauf angelegt"; continue
    fi
    files=$(g diff --name-only "$last" HEAD -- "projects/$p")
    [[ -z "$files" ]] && { echo "$p: keine fremden Repo-Aenderungen seit ${last:0:7}"; continue; }
    while IFS= read -r f; do
        wc="$BASE/${f#projects/}"
        if g cat-file -e "HEAD:$f" 2>/dev/null; then
            if [[ ! -f "$wc" ]]; then echo "  fehlt lokal (bleibt im Repo): $f"; continue; fi
            cmp -s <(g show "HEAD:$f") "$wc" || CONFLICT+="  $f"$'\n'
        elif [[ -e "$wc" ]]; then
            CONFLICT+="  $f (im Repo geloescht)"$'\n'
        fi
    done <<< "$files"
    g log --format='  %h %ad %an: %s' --date=short "$last..HEAD" -- "projects/$p"
done
if [[ -n "$CONFLICT" ]]; then
    echo "Im Repo geaendert, in der Arbeitskopie anders - der Sync wuerde ueberschreiben:"; printf '%s' "$CONFLICT"
    echo "Uebernehmen: git -C $REPO show HEAD:<pfad> > $BASE/<pfad ohne projects/>"
    if [[ $FORCE -eq 0 ]]; then echo "ABBRUCH (mit --force trotzdem ueberschreiben)" >&2; exit 1; fi
    echo "--force: wird ueberschrieben"
fi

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
if [[ -z "$CHANGES" ]]; then echo "Keine Aenderungen - nichts zu tun."; save_state; exit 0; fi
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

step "Uebersetzungen"
BASE="$BASE" "$SCRIPT_DIR/check_translations.sh" "${PROJS[@]}" || true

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
save_state
step "Fertig"
g log --oneline -3
