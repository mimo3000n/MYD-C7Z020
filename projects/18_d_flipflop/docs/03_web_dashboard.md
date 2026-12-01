# 18_d_flipflop — Web-Dashboard & REST-API

## Architektur

- **Backend (`sw/d_flipflop_web.py`):** Nutzt `common/py/fpga_common.py` (`EventPoller` mit `reset_delta()`, `decode_usr_access_ts`) und `common/py/web_base.py` (`ReusableThreadingHTTPServer`, `make_handler`, `load_version_info`, `build_status_payload`). Zugriff auf `0x43C00000` über `/dev/mem` + `mmap` oder `--mock`.
- **Frontend (`sw/web_ui/index.html`):** Live-SVG-Visualisierung (Master/Slave, CDC, Violation), Modus- & Setup-/Hold-Steuerung, Prell-Burst, Freeze/Unfreeze und Hardware-Event-Log.

## REST-Endpunkte (`http://192.168.50.2:8080`)

- `GET /api/status` — Register, Zähler, `ticks_now`, `version` (`0x18000001`), `sw_version`, `build_ts_raw`, `build_ts`.
- `GET /api/events?since_id=N&limit=M` — Wrap-korrigierte Events (`t_us`, `dt_us`, `mode`, `master_q`, `slave_q`, `q`).
- `POST /api/ctrl` — `mode`, `viol_policy`, `async_rst_sel`, `ce_en`, `soft_reset`, `clear_cnt`, `step_clk`, `bounce_trig`, `clear_events`.
- `POST /api/inputs` — `d_in`, `en_in`, `rst_in`, `bounce_target`, `setup_win`, `hold_win`.

## Live-Screenshots

Siehe [docs/images/README.md](images/README.md) (`01_18_d_flipflop.png` bis `04_18_d_flipflop.png`).
