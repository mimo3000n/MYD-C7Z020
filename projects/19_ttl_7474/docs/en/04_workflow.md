<!-- source: ../04_workflow.md sha256:0cbae359b4b95f59 -->
# 19_ttl_7474 — Build, deploy & test workflow

*Deutsche Fassung: [../04_workflow.md](../04_workflow.md)*

Editing happens only in the WSL working copy `~/FPGA/myd_c7z020_v2/19_ttl_7474`. The repo under `~/git/MYD-C7Z020` is just a transit station. The project was generated from 18 with `common/scripts/new_project.sh 19 ttl_7474`.

## 1. Tests

~~~bash
cd ~/FPGA/myd_c7z020_v2/19_ttl_7474
./scripts/sim.sh        # tb_ttl7474_nand 81/81, tb_ttl_7474 49/49, tb_axi_ttl_7474 38/38
./scripts/test_sw.sh    # SW_TEST_OK (59 checks), HW_SMOKE_MOCK_OK
~~~

`test_sw.sh` starts the backend with the cycle-accurate mock, checks the REST API and the page, and then runs `sw/hw_smoke.py` against the mock.

## 2. Bump the version

~~~bash
./scripts/bump_version.sh hw patch   # after an RTL change, then build
./scripts/bump_version.sh sw patch   # after an SW/UI change
./scripts/bump_version.sh show
~~~

## 3. Vivado 2026.2 + Bootgen

~~~bash
./scripts/build.sh 2>&1 | grep -E 'CHECK:|ERROR:|Build script completed'
~~~

`vivado/build.tcl` aborts on negative slack, a latch or **a single FDCE/FDPE**: the design needs no asynchronous flip-flops, PRE_n and CLR_n are synchronous logic in the 100 MHz clock. Log under `/mnt/d/vivado_builds/19_ttl_7474/vivado.log`.

## 4. Quick board test without the dashboard

~~~bash
./scripts/hw_smoke.sh                          # loads the bitstream, checks 1–8
./scripts/hw_smoke.sh --runs 3000 --jit-p 3    # metastability with weak noise
~~~

Prints version, basic function, the race via AXI, the setup/hold table of the gate model and the metastability statistics (histogram, τ, expected and measured unresolved cases). From `0x1902` on, step 6 checks the race window at delay 4: transport `N×13 X×7 A×9`, inertial `N×16 X A×12`. From `0x1903` on, step 7 checks GDLY (read-back) and four sweeps −8 … +8 with per-gate delay: all 1/1 and G5 ↑4 ↓1 `N×8 X A×8`, G4 ↑1 ↓4 `N×5 X A×11`, G3 ↑1 ↓4 `N×12 A×5`. From `0x1904` on, step 8 checks the unrest profile: a clean D → 1 must give `TG 0x02108021 T 0x000C000A LO 2`, and in 300 races with p = 1/4 G3/G4 must change more often than G5/G6. The output also goes to `build/hw_smoke_<time>.txt`. The script stops a running web backend; afterwards run `deploy.sh --no-fpga`.

## 5. Deploy

~~~bash
./scripts/deploy.sh                      # sim.sh, test_sw.sh, bitstream + software
./scripts/deploy.sh --no-fpga            # test_sw.sh, software and VERSION only
./scripts/deploy.sh --no-fpga --no-test  # copy and start only
~~~

Copied are `sw/ttl_7474_web.py`, `sw/web_ui/index.html`, `VERSION` and `common/py`. The board does not need the mock model `ttl7474_sim.py`. The script lists every file with size and SHA-256 (16 characters), compares the checksums on the board afterwards and waits up to 20 s for the web backend; if it does not answer, it shows the end of `/var/log/ttl_7474_web.log`. It used to wait only 1.2 s and abort with `TimeoutError` when the backend took a little longer.

## 6. Screenshots

~~~bash
./scripts/make_screenshots.sh --live   # from the board, for docs/images
./scripts/make_screenshots.sh --mock   # without the board
~~~

The hook `scripts/screenshot_hook.py` checks every image: gate values in the schematic against the API and against the NAND equations, sweep pattern `NNNNXAAA`, τ between 1.5 and 4, chain Q1 = Q2 = 1, for image 08 (delay 4, inertial) the pattern `N×16 X A×12` and 0 unresolved cases, for image 09 (G4 1/4) `N×5 X A×11` and the measurement at offset −3, for image 10 (G5 3/3) the profile line with more changes in G3/G4 than in G5/G6 and an output more than 3 clocks after the input. Before each image the hook resets delay, inertial mode and per-gate delay (off, all gates 1/1). Image 01 checks that the selects then show 1/1 and are dimmed, image 09 that they show the board's values. Mock and board pass the same checks.

## 7. Illustration plates (optional)

`scripts/import_images.sh` takes generated illustrations from the Windows download folder into `docs/images/` and adds them to `docs/19_ttl_7474_doku.md` (selection by number, preview with `feh`).

## 8. Commit & push

~~~bash
cd ~/FPGA/myd_c7z020_v2
common/scripts/push_project.sh -n common 19_ttl_7474            # preview
common/scripts/push_project.sh -m "Title" -b "Text" common 19_ttl_7474
~~~

`common` is included because `fpga_common.py` was changed (32-bit access, `EventPoller.reset_time()`). Remove `*.bak_*` from `common/py` beforehand. The push preview also lists the state of the English translations (`common/scripts/check_translations.sh`).
