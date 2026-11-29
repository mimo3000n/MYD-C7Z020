#!/usr/bin/env python3
"""AXI4-Lite Web Server for 16_jk_counter_sync_async on MYD-C7Z020-V2."""

import argparse
import json
import mmap
import os
import struct
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

AXI_BASE = 0x43C00000
AXI_SIZE = 0x1000

REG_CTRL         = 0x00
REG_LOAD         = 0x04
REG_STATUS       = 0x08
REG_JK_STATE     = 0x0C
REG_RIPPLE_TRACE = 0x10
REG_CLK_CNT      = 0x14
REG_GLITCH_CNT   = 0x18
REG_OVERRUN_CNT  = 0x1C
REG_DIV_INFO     = 0x20
REG_VERSION      = 0x24

SPEED_HZ   = {0: 0.5, 1: 1.0, 2: 2.0, 3: 5.0}
MODE_NAMES = {0: "SYNC", 1: "ASYNC", 2: "COMPARE"}
TPD_LABELS = {
    0: "10 ns (1 clk)",
    1: "100 ns (10 clk)",
    2: "10 ms",
    3: "50 ms",
    4: "150 ms",
    5: "300 ms",
    6: "500 ms",
    7: "Manual Sub-Step",
}

MIME_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".css":  "text/css; charset=utf-8",
    ".js":   "application/javascript; charset=utf-8",
    ".svg":  "image/svg+xml; charset=utf-8",
    ".json": "application/json; charset=utf-8",
}


class AxiJkCounter:
    def __init__(self, base_addr=AXI_BASE):
        self.lock = threading.Lock()
        self.fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
        self.mem = mmap.mmap(
            self.fd, AXI_SIZE, mmap.MAP_SHARED,
            mmap.PROT_READ | mmap.PROT_WRITE, offset=base_addr
        )

    def _rd(self, offset):
        return struct.unpack("<I", self.mem[offset:offset + 4])[0]

    def _wr(self, offset, value):
        self.mem[offset:offset + 4] = struct.pack("<I", value & 0xFFFFFFFF)

    def get_status(self):
        with self.lock:
            ctrl        = self._rd(REG_CTRL)
            load_reg    = self._rd(REG_LOAD)
            status      = self._rd(REG_STATUS)
            jk_state    = self._rd(REG_JK_STATE)
            trace       = self._rd(REG_RIPPLE_TRACE)
            clk_cnt     = self._rd(REG_CLK_CNT)
            glitch_cnt  = self._rd(REG_GLITCH_CNT)
            overrun_cnt = self._rd(REG_OVERRUN_CNT)
            div_info    = self._rd(REG_DIV_INFO)
            version     = self._rd(REG_VERSION)

        speed_sel = (ctrl >> 1) & 0x3
        mode_sel  = (ctrl >> 6) & 0x3
        dir_bit   = (ctrl >> 8) & 0x1
        tpd_sel   = (ctrl >> 9) & 0x7

        q_sync  = status & 0xF
        q_async = (status >> 4) & 0xF
        q_out   = (status >> 8) & 0xF

        hop_cnt = (trace >> 16) & 0x7
        hops = [(trace >> (4 * i)) & 0xF for i in range(min(hop_cnt, 4))]

        return {
            "version": f"0x{version:08X}",
            "ctrl": {
                "enable":     bool(ctrl & 0x1),
                "speed_sel":  speed_sel,
                "speed_hz":   SPEED_HZ.get(speed_sel, 1.0),
                "mode_sel":   mode_sel,
                "mode_name":  MODE_NAMES.get(mode_sel, "COMPARE"),
                "dir":        dir_bit,
                "dir_name":   "DOWN" if dir_bit else "UP",
                "tpd_sel":    tpd_sel,
                "tpd_label":  TPD_LABELS.get(tpd_sel, ""),
                "manual_clk": bool((ctrl >> 13) & 0x1),
                "load_val":   load_reg & 0xF,
            },
            "status": {
                "q_sync":       q_sync,
                "q_async":      q_async,
                "q_out":        q_out,
                "clk_vis":      bool((status >> 12) & 0x1),
                "ripple_busy":  bool((status >> 13) & 0x1),
                "mismatch":     bool((status >> 14) & 0x1),
                "overrun_flag": bool((status >> 15) & 0x1),
                "tpd_pending":  (status >> 16) & 0x7,
                "sync_rco":     bool((status >> 19) & 0x1),
                "event_seq":    (status >> 20) & 0xFFF,
            },
            "jk": {
                "sync_jk":    jk_state & 0xF,
                "sync_qn":    (jk_state >> 4) & 0xF,
                "async_qn":   (jk_state >> 8) & 0xF,
                "last_ff_ce": (jk_state >> 12) & 0xF,
                "sync_next":  (jk_state >> 16) & 0xF,
            },
            "trace": {
                "start":      (trace >> 19) & 0xF,
                "final":      (trace >> 23) & 0xF,
                "hop_count":  hop_cnt,
                "hops":       hops,
                "had_glitch": bool((trace >> 27) & 0x1),
            },
            "counters": {
                "clk_cnt":     clk_cnt,
                "glitch_cnt":  glitch_cnt,
                "overrun_cnt": overrun_cnt,
                "div_cnt":     div_info & 0x0FFFFFFF,
            },
        }

    def update_ctrl(self, data):
        with self.lock:
            cur = self._rd(REG_CTRL)
            enable     = int(bool(data["enable"]))     if "enable"     in data else (cur & 0x1)
            speed_sel  = (int(data["speed_sel"]) & 3)  if "speed_sel"  in data else ((cur >> 1) & 0x3)
            mode_sel   = (int(data["mode_sel"]) & 3)   if "mode_sel"   in data else ((cur >> 6) & 0x3)
            dir_bit    = int(bool(data["dir"]))        if "dir"        in data else ((cur >> 8) & 0x1)
            tpd_sel    = (int(data["tpd_sel"]) & 7)    if "tpd_sel"    in data else ((cur >> 9) & 0x7)
            manual_clk = int(bool(data["manual_clk"])) if "manual_clk" in data else ((cur >> 13) & 0x1)

            step       = 1 if data.get("step")       else 0
            soft_reset = 1 if data.get("soft_reset") else 0
            clear_cnt  = 1 if data.get("clear_cnt")  else 0
            sub_step   = 1 if data.get("sub_step")   else 0

            word = (
                (enable     << 0)  |
                (speed_sel  << 1)  |
                (step       << 3)  |
                (soft_reset << 4)  |
                (clear_cnt  << 5)  |
                (mode_sel   << 6)  |
                (dir_bit    << 8)  |
                (tpd_sel    << 9)  |
                (sub_step   << 12) |
                (manual_clk << 13)
            )
            self._wr(REG_CTRL, word)
        return self.get_status()

    def update_load(self, data):
        with self.lock:
            cur = self._rd(REG_LOAD)
            load_val   = (int(data["load_val"]) & 0xF) if "load_val" in data else (cur & 0xF)
            load_pulse = 1 if data.get("load_pulse") else 0
            preset_all = 1 if data.get("preset_all") else 0
            clear_all  = 1 if data.get("clear_all")  else 0
            word = load_val | (load_pulse << 4) | (preset_all << 5) | (clear_all << 6)
            self._wr(REG_LOAD, word)
        return self.get_status()


def make_handler(hw, ui_dir, schem_dir):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass

        def _send_bytes(self, code, content_type, body):
            self.send_response(code)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def _send_json(self, code, obj):
            self._send_bytes(code, "application/json; charset=utf-8",
                             json.dumps(obj).encode("utf-8"))

        def _serve_file(self, directory, filename):
            safe_name = os.path.basename(filename)
            path = os.path.join(directory, safe_name)
            if not os.path.isfile(path):
                self._send_json(404, {"error": f"Not found: {safe_name}"})
                return
            ext = os.path.splitext(safe_name)[1].lower()
            ctype = MIME_TYPES.get(ext, "application/octet-stream")
            with open(path, "rb") as f:
                self._send_bytes(200, ctype, f.read())

        def do_GET(self):
            path = urlparse(self.path).path
            if path == "/api/status":
                self._send_json(200, hw.get_status())
            elif path == "/api/schematics":
                files = sorted(f for f in os.listdir(schem_dir) if f.endswith(".svg")) if os.path.isdir(schem_dir) else []
                self._send_json(200, {"files": files})
            elif path.startswith("/schematics/"):
                self._serve_file(schem_dir, path[len("/schematics/"):])
            elif path in ("/", "/index.html"):
                self._serve_file(ui_dir, "index.html")
            else:
                self._serve_file(ui_dir, path.lstrip("/"))

        def do_POST(self):
            path = urlparse(self.path).path
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length > 0 else b"{}"
            try:
                data = json.loads(raw.decode("utf-8")) if raw else {}
            except ValueError:
                self._send_json(400, {"error": "Invalid JSON"})
                return

            if path == "/api/ctrl":
                self._send_json(200, hw.update_ctrl(data))
            elif path == "/api/load":
                self._send_json(200, hw.update_load(data))
            else:
                self._send_json(404, {"error": "Unknown endpoint"})

    return Handler


def main():
    parser = argparse.ArgumentParser(description="16_jk_counter_sync_async Web Server")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--ui-dir", default="web_ui")
    parser.add_argument("--schem-dir", default="schematics")
    args = parser.parse_args()

    hw = AxiJkCounter(AXI_BASE)
    ThreadingHTTPServer.allow_reuse_address = True
    server = ThreadingHTTPServer(("0.0.0.0", args.port), make_handler(hw, args.ui_dir, args.schem_dir))
    print(f"[WEB] 16_jk_counter_sync_async listening on :{args.port} (AXI 0x{AXI_BASE:08X})", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
