#!/usr/bin/env bash
set -euo pipefail

PROJ_DIR="${1:-$HOME/FPGA/myd_c7z020_v2/19_ttl_7474}"
PROJ_DIR="${PROJ_DIR%/}"
SRC_DIR="${2:-/mnt/c/Users/mimo3/Downloads}"

DOCS_DIR="${PROJ_DIR}/docs"
IMG_DIR="${DOCS_DIR}/images"
MD_FILE="${DOCS_DIR}/19_ttl_7474_doku.md"

mkdir -p "${IMG_DIR}" "${DOCS_DIR}"

if [[ ! -f "${MD_FILE}" ]]; then
    cat <<'MD' > "${MD_FILE}"
# Projekt 19_ttl_7474 – Dokumentation (MYD-C7Z020-V2 / Zynq-7020)

## 1. Übersicht (74xx74, 100-MHz-Kern, t_pd & AXI4-Lite)
![74xx74 Übersicht](images/01_7474_uebersicht.jpg)

## 2. 74x74 Pinout & Dual-Flipflop-Struktur
![74x74 Pinout](images/02_74x74_pinout.png)

## 3. CDC-Timing & 2-Stufen-Synchronisierer
![CDC Timing](images/03_cdc_timing.png)

## 4. CDC-Fehlermodi & FPGA-Platzierung mit ASYNC_REG
![CDC Fehlermodi und ASYNC_REG](images/04_cdc_fehler_async_reg.jpg)

## 5. Aufbau von cdc_sync_2ff & Instanziierung
![cdc_sync_2ff Anatomie](images/05_cdc_sync_2ff_anatomie.jpg)
MD
fi

sed -i 's/\r$//' "${MD_FILE}"

python3 - "${SRC_DIR}" "${IMG_DIR}" "${MD_FILE}" <<'PY'
import glob
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime

src_dir, img_dir, md_file = sys.argv[1:4]

# Ausschließlich Dateien mit Präfix Gemini_Generated_Imange_* suchen
seen = set()
candidates = []
for p in glob.glob(os.path.join(src_dir, "Gemini_Generated_Imange_*")):
    if os.path.isfile(p):
        rp = os.path.realpath(p)
        if rp not in seen:
            seen.add(rp)
            candidates.append(p)

candidates.sort(key=os.path.getmtime)

if not candidates:
    print(f"[INFO] Keine 'Gemini_Generated_Imange_*'-Dateien in {src_dir} gefunden.")
    sys.exit(0)

presets = [
    ("01_7474_uebersicht", "4-Quadranten-Übersicht (6-NAND, 100-MHz-Kern, t_pd, AXI4-Lite)"),
    ("02_74x74_pinout", "74x74-Pinout & Dual-Flipflop-Struktur"),
    ("03_cdc_timing", "2-Stufen-Synchronisierer & CDC-Timing"),
    ("04_cdc_fehler_async_reg", "CDC-Fehlermodi & FPGA-Platzierung mit ASYNC_REG"),
    ("05_cdc_sync_2ff_anatomie", "Aufbau von cdc_sync_2ff & Instanziierung"),
]

active_viewers = []

def open_in_feh(path: str) -> None:
    if shutil.which("feh"):
        proc = subprocess.Popen(
            ["feh", "--scale-down", "--title", os.path.basename(path), path],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        active_viewers.append(proc)
        print(f"[FEH] Fenster geöffnet: {os.path.basename(path)}")
    else:
        print("[WARNUNG] 'feh' nicht im PATH gefunden.")

def close_viewers() -> None:
    for proc in active_viewers:
        if proc.poll() is None:
            proc.terminate()

with open(md_file, "r", encoding="utf-8") as f:
    md_text = f.read()

tty_in = None
try:
    tty_in = open("/dev/tty", "r", encoding="utf-8")
except OSError:
    tty_in = sys.stdin

try:
    for src in candidates:
        if not os.path.isfile(src):
            continue

        base = os.path.basename(src)
        ext = os.path.splitext(base)[1].lower()
        if ext == ".jpeg":
            ext = ".jpg"
        if ext not in (".png", ".jpg"):
            ext = ".png"

        size_kb = os.path.getsize(src) / 1024.0
        mtime_str = datetime.fromtimestamp(os.path.getmtime(src)).strftime("%Y-%m-%d %H:%M:%S")

        print("\n" + "=" * 64)
        print(f"TREFFER GEFUNDEN: {base}")
        print(f"Pfad:             {src}")
        print(f"Typ / Größe:      {ext.upper().lstrip('.')}  |  {size_kb:.1f} KB  |  {mtime_str}")
        print("-" * 64)
        print("Namensauswahl:")
        for idx, (stem, desc) in enumerate(presets, start=1):
            print(f"  [{idx}] {stem}{ext}   -> {desc}")
        print("  [v] Bild im eigenen feh-Fenster anzeigen")
        print("  [s] Überspringen (Datei nicht verschieben)")
        print("  [q] Abbrechen")
        print("  Oder direkt einen eigenen Namen (ohne Endung) eingeben.")

        while True:
            sys.stdout.write("Auswahl / Name: ")
            sys.stdout.flush()
            line = tty_in.readline()
            if not line:
                choice = "q"
                break
            choice = line.strip()
            if choice.lower() == "v":
                open_in_feh(src)
                continue
            break

        if choice.lower() == "q":
            print("[ABBRUCH] Durch Nutzer beendet.")
            break
        if choice.lower() == "s":
            print(f"[ÜBERSPRUNGEN] {base}")
            continue
        if choice == "":
            chosen_stem = presets[0][0]
        elif choice.isdigit() and 1 <= int(choice) <= len(presets):
            chosen_stem = presets[int(choice) - 1][0]
        else:
            chosen_stem = re.sub(r"[^a-zA-Z0-9_-]+", "_", choice).strip("_")
            if not chosen_stem:
                print("[WARNUNG] Ungültiger Name – übersprungen.")
                continue

        target_name = f"{chosen_stem}{ext}"
        target_path = os.path.join(img_dir, target_name)

        shutil.move(src, target_path)
        print(f"[VERSCHOBEN] {base} -> {target_path}")

        md_text = re.sub(
            rf"(\])\((?:\.?/?(?:docs/)?(?:images/)?)?{re.escape(base)}(\))",
            rf"\1images/{target_name}\2",
            md_text,
        )
        slot_pattern = rf"(\](images/)){re.escape(chosen_stem)}\.(?:jpg|jpeg|png)(\))"
        if re.search(slot_pattern, md_text):
            md_text = re.sub(slot_pattern, rf"\g<1>{target_name}\2", md_text)
finally:
    close_viewers()
    if tty_in is not None and tty_in is not sys.stdin:
        tty_in.close()

with open(md_file, "w", encoding="utf-8") as f:
    f.write(md_text)

print("\n[FERTIG] Bearbeitung abgeschlossen.")
PY
