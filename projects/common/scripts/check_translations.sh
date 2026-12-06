#!/usr/bin/env bash
# check_translations.sh - prueft englische Uebersetzungen gegen ihre deutsche Quelle
# Aufruf: common/scripts/check_translations.sh [PROJ ...]        (ohne PROJ: alle Projekte)
#         common/scripts/check_translations.sh --stamp DATEI ...  (Kopf auf aktuelle Quelle setzen)
# Kopf in Zeile 1 jeder Uebersetzung (README.en.md, docs/en/*.md):
#   <!-- source: <Pfad relativ zur Datei> sha256:<16 Hex-Zeichen> -->
# Ausgabe je Datei: OK | VERALTET | OHNE KOPF | QUELLE FEHLT, dazu deutsche Doku ohne Uebersetzung.
# Exit-Code immer 0 (nur Hinweis), ausser bei Aufruffehlern.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${BASE:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
RE='^<!-- source: ([^ ]+) sha256:([0-9a-f]{16}) -->$'

h16() { sha256sum < "$1" | cut -c1-16; }

if [[ "${1:-}" == "--stamp" ]]; then
    shift; [[ $# -gt 0 ]] || { echo "FEHLER: --stamp DATEI ..." >&2; exit 1; }
    for f in "$@"; do
        l1=$(head -n1 "$f")
        [[ "$l1" =~ $RE ]] || { echo "FEHLER: $f hat keinen source-Kopf" >&2; exit 1; }
        src="$(dirname "$f")/${BASH_REMATCH[1]}"
        [[ -f "$src" ]] || { echo "FEHLER: Quelle $src fehlt" >&2; exit 1; }
        hs=$(h16 "$src"); new="<!-- source: ${BASH_REMATCH[1]} sha256:$hs -->"
        sed -i "1s|.*|$new|" "$f" && echo "gestempelt: $f -> $hs"
    done
    exit 0
fi

PROJS=("$@")
if [[ ${#PROJS[@]} -eq 0 ]]; then
    for d in "$BASE"/[0-9][0-9]_*/; do PROJS+=("$(basename "$d")"); done
fi
n_ok=0; n_warn=0
for p in "${PROJS[@]}"; do
    dir="$BASE/$p"; [[ -d "$dir" ]] || continue
    files=(); [[ -f "$dir/README.en.md" ]] && files+=("$dir/README.en.md")
    for f in "$dir"/docs/en/*.md; do [[ -f "$f" ]] && files+=("$f"); done
    [[ ${#files[@]} -eq 0 ]] && continue
    used=()
    for f in "${files[@]}"; do
        rel="$p/${f#"$dir"/}"
        l1=$(head -n1 "$f")
        if [[ ! "$l1" =~ $RE ]]; then echo "OHNE KOPF    $rel"; n_warn=$((n_warn+1)); continue; fi
        src="$(cd "$(dirname "$f")" && realpath -m "${BASH_REMATCH[1]}")"; want="${BASH_REMATCH[2]}"
        used+=("$src")
        if [[ ! -f "$src" ]]; then echo "QUELLE FEHLT  $rel -> ${BASH_REMATCH[1]}"; n_warn=$((n_warn+1))
        elif [[ "$(h16 "$src")" == "$want" ]]; then echo "OK           $rel"; n_ok=$((n_ok+1))
        else echo "VERALTET     $rel  (Quelle ${src#"$dir"/} geaendert)"; n_warn=$((n_warn+1)); fi
    done
    for g in "$dir/README.md" "$dir"/docs/[0-9][0-9]_*.md; do
        [[ -f "$g" ]] || continue
        printf '%s\n' "${used[@]}" | grep -qxF "$(realpath -m "$g")" || echo "nicht uebersetzt  $p/${g#"$dir"/}"
    done
done
echo "Uebersetzungen: $n_ok OK, $n_warn Hinweise"
exit 0
