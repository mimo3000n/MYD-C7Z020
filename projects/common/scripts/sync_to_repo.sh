#!/usr/bin/env bash
# sync_to_repo.sh - kopiert EINZELNE Projekte aus der WSL-Arbeitskopie in den Repo-Clone,
# ohne Build-Artefakte (Filter = .gitignore des Repos und der Projekte).
#
#   common/scripts/sync_to_repo.sh                    # listet verfuegbare Projekte
#   common/scripts/sync_to_repo.sh -n 18_d_flipflop   # Trockenlauf
#   common/scripts/sync_to_repo.sh common 18_d_flipflop
#
# common -> projects/common/, NN_* -> projects/NN_*/, release_* -> releases/release_*/
# Loescht nichts im Repo, meldet aber Dateien, die nur noch im Repo stehen.
# Commit/Push macht das Skript bewusst NICHT (dafuer: push_project.sh).
set -euo pipefail

SRC="${SRC:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
REPO="${REPO:-$HOME/git/MYD-C7Z020}"
if [[ "$(realpath "$SRC")" == "$(realpath -m "$REPO/projects")" ]]; then
    echo "FEHLER: aus der Repo-Kopie gestartet - nur aus der WSL-Arbeitskopie verwenden" >&2; exit 1
fi

DRY=()
if [[ "${1:-}" == "-n" ]]; then DRY=(--dry-run --itemize-changes); shift; fi

if (( $# == 0 )); then
    echo "Aufruf: $0 [-n] <projekt> [<projekt> ...]"
    echo; echo "Verfuegbare Projekte in $SRC:"
    for d in "$SRC"/common/ "$SRC"/[0-9][0-9]_*/ "$SRC"/release_*/; do
        [[ -d "$d" ]] && echo "  $(basename "$d")"
    done
    exit 1
fi

command -v rsync >/dev/null || { echo "FEHLER: rsync fehlt -> sudo apt install rsync"; exit 1; }
[[ -d "$REPO/.git" ]]       || { echo "FEHLER: kein Git-Repo unter $REPO"; exit 1; }
[[ -f "$REPO/.gitignore" ]] || { echo "FEHLER: $REPO/.gitignore fehlt"; exit 1; }

FILTER=(--exclude-from="$REPO/.gitignore" --filter=':- .gitignore')
RSYNC=(rsync -a "${DRY[@]}" "${FILTER[@]}")

for arg in "$@"; do
    name=$(basename "${arg%/}")
    src_dir="$SRC/$name"
    [[ -d "$src_dir" ]] || { echo "FEHLER: $src_dir existiert nicht"; exit 1; }
    case "$name" in
        common)       dest="$REPO/projects/common" ;;
        release_*)    dest="$REPO/releases/$name" ;;
        [0-9][0-9]_*) dest="$REPO/projects/$name" ;;
        *) echo "FEHLER: '$name' ist weder common, NN_* noch release_*"; exit 1 ;;
    esac

    echo ">> $name  ->  ${dest#$REPO/}"
    if (( ${#DRY[@]} == 0 )) && [[ "$(git -C "$REPO" config --bool core.sparseCheckout || true)" == "true" ]]; then
        git -C "$REPO" sparse-checkout add "/${dest#$REPO/}/"
    fi
    mkdir -p "$dest"
    "${RSYNC[@]}" "$src_dir/" "$dest/"

    ORPH=$(rsync -a --dry-run --delete --itemize-changes "${FILTER[@]}" "$src_dir/" "$dest/" \
           | sed -n 's/^\*deleting  *//p' | grep -v '/$' || true)
    if [[ -n "$ORPH" ]]; then
        echo "   WARNUNG: nur im Repo vorhanden (nicht geloescht):"
        echo "$ORPH" | sed "s|^|     ${dest#$REPO/}/|"
        echo "   entfernen mit: git -C $REPO rm <pfad>"
    fi
done

echo; echo "Fertig. Jetzt pruefen:  cd $REPO && git status"
