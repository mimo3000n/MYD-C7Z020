#!/usr/bin/env python3
import json
import mmap
import os
import signal
import struct
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

AXI_BASE = 0x43C00000
AXI_SIZE = 4096
HTTP_PORT = 8080

REG_CTRL       = 0x00
REG_INPUTS     = 0x04
REG_STATUS     = 0x08
REG_CLK_CNT    = 0x0C
REG_TOGGLE_CNT = 0x10
REG_DIV_INFO   = 0x14
REG_VERSION    = 0x18

ASSETS_DIR = Path(__file__).resolve().parent / "ui_assets"
MIME_TYPES = {
    "/":             ("index.html",   "text/html; charset=utf-8"),
    "/index.html":   ("index.html",   "text/html; charset=utf-8"),
    "/style.css":    ("style.css",    "text/css; charset=utf-8"),
    "/dashboard.js": ("dashboard.js", "application/javascript; charset=utf-8"),
}

reg_lock = threading.Lock()
mem_fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
mm = mmap.mmap(mem_fd, AXI_SIZE, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE, offset=AXI_BASE)


def rd32(off: int) -> int:
    return struct.unpack_from("<I", mm, off)[0]


def wr32(off: int, val: int) -> None:
    struct.pack_into("<I", mm, off, val & 0xFFFFFFFF)


def read_status(include_ok: bool = False) -> dict:
    ctrl  = rd32(REG_CTRL)
    inp   = rd32(REG_INPUTS)
    stat  = rd32(REG_STATUS)
    ccnt  = rd32(REG_CLK_CNT)
    tcnt  = rd32(REG_TOGGLE_CNT)
    dinfo = rd32(REG_DIV_INFO)
    ver   = rd32(REG_VERSION)

    data = {
        "enable":         ctrl & 1,
        "speed_sel":      (ctrl >> 1) & 3,
        "j":              inp & 1,
        "k":              (inp >> 1) & 1,
        "preset":         (inp >> 2) & 1,
        "clear":          (inp >> 3) & 1,
        "manual_clk":     (inp >> 4) & 1,
        "q":              stat & 1,
        "q_n":            (stat >> 1) & 1,
        "q_prev":         (stat >> 2) & 1,
        "clk_vis":        (stat >> 3) & 1,
        "invalid":        (stat >> 4) & 1,
        "toggled":        (stat >> 5) & 1,
        "last_op":        (stat >> 6) & 7,
        "next_op":        (stat >> 9) & 7,
        "q_next_preview": (stat >> 12) & 1,
        "event_seq":      (stat >> 16) & 0xFFFF,
        "clk_cnt":        ccnt,
        "toggle_cnt":     tcnt,
        "div_cnt":        dinfo & 0x0FFFFFFF,
        "version":        f"0x{ver:08X}",
    }
    if include_ok:
        return {"ok": True, **data}
    return data


class ReusableHTTPServer(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


class JkHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send(self, code: int, ctype: str, body: bytes) -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def _send_json(self, code: int, obj: dict) -> None:
        self._send(code, "application/json", json.dumps(obj).encode("utf-8"))

    def do_GET(self):
        path = urlsplit(self.path).path
        if path == "/api/status":
            with reg_lock:
                data = read_status(False)
            self._send_json(200, data)
            return

        if path in MIME_TYPES:
            fname, ctype = MIME_TYPES[path]
            fpath = ASSETS_DIR / fname
            if fpath.is_file():
                self._send(200, ctype, fpath.read_bytes())
                return

        self._send_json(404, {"error": "not_found"})

    def do_POST(self):
        path = urlsplit(self.path).path
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            payload = json.loads(raw.decode("utf-8"))
        except Exception:
            self._send_json(400, {"error": "invalid_json"})
            return

        if path == "/api/ctrl":
            with reg_lock:
                cur = rd32(REG_CTRL)
                enable   = (1 if payload["enable"] else 0)     if "enable" in payload     else (cur & 1)
                speed    = (int(payload["speed_sel"]) & 3)     if "speed_sel" in payload  else ((cur >> 1) & 3)
                step     = (1 if payload.get("step") else 0)
                soft_rst = (1 if payload.get("soft_reset") else 0)
                clr_cnt  = (1 if payload.get("clear_cnt") else 0)
                val = enable | (speed << 1) | (step << 3) | (soft_rst << 4) | (clr_cnt << 5)
                wr32(REG_CTRL, val)
                data = read_status(True)
            self._send_json(200, data)
            return

        if path == "/api/inputs":
            with reg_lock:
                cur = rd32(REG_INPUTS)
                j    = (1 if payload["j"] else 0)          if "j" in payload          else (cur & 1)
                k    = (1 if payload["k"] else 0)          if "k" in payload          else ((cur >> 1) & 1)
                pre  = (1 if payload["preset"] else 0)     if "preset" in payload     else ((cur >> 2) & 1)
                clr  = (1 if payload["clear"] else 0)      if "clear" in payload      else ((cur >> 3) & 1)
                mclk = (1 if payload["manual_clk"] else 0) if "manual_clk" in payload else ((cur >> 4) & 1)
                val = j | (k << 1) | (pre << 2) | (clr << 3) | (mclk << 4)
                wr32(REG_INPUTS, val)
                data = read_status(True)
            self._send_json(200, data)
            return

        self._send_json(404, {"error": "not_found"})


def main():
    srv = ReusableHTTPServer(("0.0.0.0", HTTP_PORT), JkHandler)

    def shutdown_handler(signum, frame):
        threading.Thread(target=srv.shutdown, daemon=True).start()

    signal.signal(signal.SIGINT, shutdown_handler)
    signal.signal(signal.SIGTERM, shutdown_handler)

    ver = rd32(REG_VERSION)
    print(f"jk_ff_web.py listening on :{HTTP_PORT} (HW_VERSION=0x{ver:08X})", flush=True)
    try:
        srv.serve_forever()
    finally:
        srv.server_close()
        mm.close()
        os.close(mem_fd)


if __name__ == "__main__":
    main()
