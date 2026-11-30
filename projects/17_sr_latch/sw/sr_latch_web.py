#!/usr/bin/env python3
import argparse
import json
import mmap
import os
import struct
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

AXI_BASE = 0x43C00000
AXI_SIZE = 0x10000

REG_CTRL = 0x00
REG_INPUTS = 0x04
REG_STATUS = 0x08
REG_CHANGE_CNT = 0x0C
REG_INVALID_CNT = 0x10
REG_RACE_CNT = 0x14
REG_VERSION = 0x18
REG_BUILD_TS = 0x1C

MODE_NAMES = {0: "NOR", 1: "NAND", 2: "GATED"}
POLICY_NAMES = {0: "Q0", 1: "Q1", 2: "LFSR"}
OP_NAMES = {
    0: "INIT",
    1: "HOLD",
    2: "SET",
    3: "RESET",
    4: "INVALID",
    5: "RACE",
    6: "LOCKED",
}



def decode_usr_access_ts(raw: int) -> str:
    if raw in (0, 0xFFFFFFFF):
        return "unbekannt"
    day = (raw >> 27) & 0x1F
    mon = (raw >> 23) & 0x0F
    year = 2000 + ((raw >> 17) & 0x3F)
    hour = (raw >> 12) & 0x1F
    minute = (raw >> 6) & 0x3F
    sec = raw & 0x3F
    if not (1 <= day <= 31 and 1 <= mon <= 12 and hour <= 23 and minute <= 59 and sec <= 59):
        return f"raw:0x{raw:08X}"
    return f"{year:04d}-{mon:02d}-{day:02d} {hour:02d}:{minute:02d}:{sec:02d}"


def load_version_info(base_dir: Path) -> dict:
    info = {}
    for cand in (base_dir / "VERSION", base_dir.parent / "VERSION"):
        if cand.is_file():
            for line in cand.read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    k, v = line.split("=", 1)
                    if k.strip().lower() in ("hw_proj","hw_major","hw_patch","sw_major","sw_minor","sw_patch"):
                        info[k.strip().lower()] = int(v.strip())
            break
    if len(info) < 6:
        return {"sw_version": None, "hw_version_expected": None}
    return {
        "sw_version": f"{info['sw_major']}.{info['sw_minor']}.{info['sw_patch']}",
        "hw_version_expected": f"0x{info['hw_proj']:02d}{info['hw_major']:02d}{info['hw_patch']:04d}",
    }

class SrLatchHw:
    def __init__(self, base_addr: int = AXI_BASE, mock: bool = False, ver_info: dict = None):
        self.base_addr = base_addr
        self.mock = mock
        self.ver_info = ver_info or {"sw_version": None, "hw_version_expected": None}
        self._lock = threading.Lock()
        self._mem = None
        self._fd = None

        self._m_ctrl = 0
        self._m_inputs = 0x4  # EN=1, S=0, R=0
        self._m_q = 0
        self._m_qn = 1
        self._m_q_prev = 0
        self._m_invalid = 0
        self._m_race = 0
        self._m_changed = 0
        self._m_op = 0
        self._m_seq = 0
        self._m_chg_cnt = 0
        self._m_inv_cnt = 0
        self._m_race_cnt = 0
        self._m_bounce_rem = 0

        if not mock:
            self._fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
            self._mem = mmap.mmap(
                self._fd,
                AXI_SIZE,
                mmap.MAP_SHARED,
                mmap.PROT_READ | mmap.PROT_WRITE,
                offset=base_addr,
            )

    def _rd32(self, offset: int) -> int:
        if self.mock:
            return 0
        raw = self._mem[offset : offset + 4]
        return struct.unpack("<I", raw)[0]

    def _wr32(self, offset: int, val: int) -> None:
        if self.mock:
            return
        self._mem[offset : offset + 4] = struct.pack("<I", val & 0xFFFFFFFF)

    def _mock_step(self) -> None:
        mode = self._m_ctrl & 0x3
        policy = (self._m_ctrl >> 2) & 0x3
        s_in = self._m_inputs & 0x1
        r_in = (self._m_inputs >> 1) & 0x1
        en_in = (self._m_inputs >> 2) & 0x1
        b_tgt = (self._m_inputs >> 3) & 0x1

        s_eff = s_in
        r_eff = r_in
        if self._m_bounce_rem > 0:
            self._m_bounce_rem -= 1
            pat = [1, 0, 1, 0, 1, 1, 1, 0][7 - self._m_bounce_rem]
            if b_tgt == 0:
                s_eff = (1 - pat) if mode == 1 else pat
            else:
                r_eff = (1 - pat) if mode == 1 else pat

        gate_en = en_in if mode == 2 else 1
        set_req = (1 - s_eff) if mode == 1 else (gate_en & s_eff)
        rst_req = (1 - r_eff) if mode == 1 else (gate_en & r_eff)
        prev_q = self._m_q

        if not gate_en:
            if self._m_invalid:
                self._m_invalid = 0
                self._m_race = 1
                self._m_race_cnt += 1
                nq = 1 if policy == 1 else ((self._m_seq + prev_q) & 1 if policy == 2 else 0)
                self._m_q_prev = prev_q
                self._m_q = nq
                self._m_qn = 1 - nq
                self._m_changed = 1 if nq != prev_q else 0
                self._m_op = 5
                self._m_seq = (self._m_seq + 1) & 0xFFFF
            elif not self._m_race:
                self._m_op = 6
        elif set_req and rst_req:
            inv_lvl = 1 if mode in (1, 2) else 0
            if not self._m_invalid:
                self._m_inv_cnt += 1
                self._m_q_prev = prev_q
                self._m_changed = 1 if inv_lvl != prev_q else 0
                self._m_seq = (self._m_seq + 1) & 0xFFFF
            self._m_invalid = 1
            self._m_race = 0
            self._m_q = inv_lvl
            self._m_qn = inv_lvl
            self._m_op = 4
        elif set_req:
            self._m_invalid = 0
            self._m_race = 0
            self._m_q = 1
            self._m_qn = 0
            self._m_op = 2
            if prev_q != 1:
                self._m_q_prev = prev_q
                self._m_changed = 1
                self._m_chg_cnt += 1
                self._m_seq = (self._m_seq + 1) & 0xFFFF
        elif rst_req:
            self._m_invalid = 0
            self._m_race = 0
            self._m_q = 0
            self._m_qn = 1
            self._m_op = 3
            if prev_q != 0:
                self._m_q_prev = prev_q
                self._m_changed = 1
                self._m_chg_cnt += 1
                self._m_seq = (self._m_seq + 1) & 0xFFFF
        else:
            if self._m_invalid:
                self._m_invalid = 0
                self._m_race = 1
                self._m_race_cnt += 1
                nq = 1 if policy == 1 else ((self._m_seq + prev_q) & 1 if policy == 2 else 0)
                self._m_q_prev = prev_q
                self._m_q = nq
                self._m_qn = 1 - nq
                self._m_changed = 1 if nq != prev_q else 0
                self._m_op = 5
                self._m_seq = (self._m_seq + 1) & 0xFFFF
            else:
                self._m_qn = 1 - self._m_q
                if not self._m_race and self._m_op != 0:
                    self._m_op = 1

    def write_ctrl(self, payload: dict) -> None:
        with self._lock:
            soft_reset = 1 if payload.get("soft_reset") else 0
            clear_cnt = 1 if payload.get("clear_cnt") else 0
            sim_release = 1 if payload.get("sim_release") else 0
            bounce_trig = 1 if payload.get("bounce_trig") else 0

            if not self.mock:
                cur = self._rd32(REG_CTRL)
                mode = int(payload.get("mode", cur & 0x3)) & 0x3
                policy = int(payload.get("race_policy", (cur >> 2) & 0x3)) & 0x3
                word = (
                    mode
                    | (policy << 2)
                    | (soft_reset << 4)
                    | (clear_cnt << 5)
                    | (sim_release << 6)
                    | (bounce_trig << 7)
                )
                self._wr32(REG_CTRL, word)
                return

            old_mode = self._m_ctrl & 0x3
            mode = int(payload.get("mode", old_mode)) & 0x3
            policy = int(payload.get("race_policy", (self._m_ctrl >> 2) & 0x3)) & 0x3
            mode_changed = mode != old_mode
            self._m_ctrl = mode | (policy << 2)

            if soft_reset or mode_changed:
                hold_lvl = 0x3 if mode == 1 else 0x0
                self._m_inputs = (self._m_inputs & ~0x3) | hold_lvl | 0x4
                self._m_q = 0
                self._m_qn = 1
                self._m_invalid = 0
                self._m_race = 0
                self._m_changed = 0
                self._m_op = 0
                self._m_bounce_rem = 0
                self._m_seq = (self._m_seq + 1) & 0xFFFF
            elif sim_release:
                hold_lvl = 0x3 if mode == 1 else 0x0
                self._m_inputs = (self._m_inputs & ~0x3) | hold_lvl

            if clear_cnt:
                self._m_chg_cnt = 0
                self._m_inv_cnt = 0
                self._m_race_cnt = 0

            if bounce_trig and not (soft_reset or mode_changed):
                self._m_bounce_rem = 8

            self._mock_step()

    def write_inputs(self, payload: dict) -> None:
        with self._lock:
            cur = self._m_inputs if self.mock else self._rd32(REG_INPUTS)
            s_in = int(payload.get("s", cur & 0x1)) & 0x1
            r_in = int(payload.get("r", (cur >> 1) & 0x1)) & 0x1
            en_in = int(payload.get("en", (cur >> 2) & 0x1)) & 0x1
            b_tgt = int(payload.get("bounce_target", (cur >> 3) & 0x1)) & 0x1

            word = s_in | (r_in << 1) | (en_in << 2) | (b_tgt << 3)
            if not self.mock:
                self._wr32(REG_INPUTS, word)
            else:
                self._m_inputs = word
                self._mock_step()

    def read_state(self) -> dict:
        with self._lock:
            if self.mock:
                if self._m_bounce_rem > 0:
                    self._mock_step()
                mode = self._m_ctrl & 0x3
                policy = (self._m_ctrl >> 2) & 0x3
                s_in = self._m_inputs & 0x1
                r_in = (self._m_inputs >> 1) & 0x1
                en_in = (self._m_inputs >> 2) & 0x1
                b_tgt = (self._m_inputs >> 3) & 0x1
                return {
                    "version": self.ver_info["hw_version_expected"] or "0x00000000",
                    "hw_version_expected": self.ver_info["hw_version_expected"],
                    "sw_version": self.ver_info["sw_version"],
                    "build_ts_raw": "0xF5B4C8B8",
                    "build_ts": decode_usr_access_ts(0xF5B4C8B8),
                    "mode": mode,
                    "mode_name": MODE_NAMES.get(mode, "NOR"),
                    "race_policy": policy,
                    "race_policy_name": POLICY_NAMES.get(policy, "Q0"),
                    "s": s_in,
                    "r": r_in,
                    "en": en_in,
                    "bounce_target": b_tgt,
                    "bounce_active": 1 if self._m_bounce_rem > 0 else 0,
                    "s_eff": s_in,
                    "r_eff": r_in,
                    "en_eff": en_in if mode == 2 else 1,
                    "q": self._m_q,
                    "q_n": self._m_qn,
                    "q_prev": self._m_q_prev,
                    "invalid": self._m_invalid,
                    "race_flag": self._m_race,
                    "changed": self._m_changed,
                    "last_op": self._m_op,
                    "last_op_name": OP_NAMES.get(self._m_op, "HOLD"),
                    "event_seq": self._m_seq,
                    "change_cnt": self._m_chg_cnt,
                    "invalid_cnt": self._m_inv_cnt,
                    "race_cnt": self._m_race_cnt,
                }

            ctrl = self._rd32(REG_CTRL)
            inputs = self._rd32(REG_INPUTS)
            status = self._rd32(REG_STATUS)
            chg_cnt = self._rd32(REG_CHANGE_CNT)
            inv_cnt = self._rd32(REG_INVALID_CNT)
            race_cnt = self._rd32(REG_RACE_CNT)
            ver = self._rd32(REG_VERSION)
            ts_raw = self._rd32(REG_BUILD_TS)

            mode = ctrl & 0x3
            policy = (ctrl >> 2) & 0x3
            op_code = (status >> 6) & 0x7

            return {
                "version": f"0x{ver:08X}",
                "hw_version_expected": self.ver_info["hw_version_expected"],
                "sw_version": self.ver_info["sw_version"],
                "build_ts_raw": f"0x{ts_raw:08X}",
                "build_ts": decode_usr_access_ts(ts_raw),
                "mode": mode,
                "mode_name": MODE_NAMES.get(mode, "NOR"),
                "race_policy": policy,
                "race_policy_name": POLICY_NAMES.get(policy, "Q0"),
                "s": inputs & 0x1,
                "r": (inputs >> 1) & 0x1,
                "en": (inputs >> 2) & 0x1,
                "bounce_target": (inputs >> 3) & 0x1,
                "bounce_active": (status >> 11) & 0x1,
                "s_eff": (status >> 12) & 0x1,
                "r_eff": (status >> 13) & 0x1,
                "en_eff": (status >> 14) & 0x1,
                "q": status & 0x1,
                "q_n": (status >> 1) & 0x1,
                "q_prev": (status >> 2) & 0x1,
                "invalid": (status >> 3) & 0x1,
                "race_flag": (status >> 4) & 0x1,
                "changed": (status >> 5) & 0x1,
                "last_op": op_code,
                "last_op_name": OP_NAMES.get(op_code, "HOLD"),
                "event_seq": (status >> 16) & 0xFFFF,
                "change_cnt": chg_cnt,
                "invalid_cnt": inv_cnt,
                "race_cnt": race_cnt,
            }


def make_handler(hw: SrLatchHw, ui_dir: Path):
    content_types = {
        ".html": "text/html; charset=utf-8",
        ".css": "text/css; charset=utf-8",
        ".js": "application/javascript; charset=utf-8",
        ".svg": "image/svg+xml; charset=utf-8",
        ".json": "application/json; charset=utf-8",
    }

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass

        def _send_json(self, code: int, obj: dict) -> None:
            body = json.dumps(obj).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            clean_path = self.path.split("?", 1)[0]
            if clean_path == "/api/status":
                self._send_json(200, hw.read_state())
                return

            rel = "index.html" if clean_path == "/" else clean_path.lstrip("/")
            target = (ui_dir / rel).resolve()
            if not str(target).startswith(str(ui_dir.resolve())) or not target.is_file():
                self.send_error(404, "Not found")
                return

            ctype = content_types.get(target.suffix.lower(), "application/octet-stream")
            if target.name == "index.html":
                mtimes = [int(f.stat().st_mtime) for f in ui_dir.glob("*") if f.is_file()]
                asset_ver = f"{hw.ver_info['sw_version']}-{max(mtimes) if mtimes else 0}"
                data = target.read_text(encoding="utf-8").replace("__ASSET_VER__", asset_ver).encode("utf-8")
            else:
                data = target.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_POST(self):
            clean_path = self.path.split("?", 1)[0]
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length > 0 else b"{}"
            try:
                payload = json.loads(raw.decode("utf-8")) if raw else {}
            except json.JSONDecodeError:
                self._send_json(400, {"error": "Invalid JSON"})
                return

            if clean_path == "/api/ctrl":
                hw.write_ctrl(payload)
                self._send_json(200, hw.read_state())
            elif clean_path == "/api/inputs":
                hw.write_inputs(payload)
                self._send_json(200, hw.read_state())
            else:
                self._send_json(404, {"error": "Unknown endpoint"})

    return Handler


def main():
    parser = argparse.ArgumentParser(description="17_sr_latch AXI4-Lite Web Server")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--base", type=lambda x: int(x, 0), default=AXI_BASE)
    parser.add_argument("--ui-dir", default=str(Path(__file__).resolve().parent / "web_ui"))
    parser.add_argument("--mock", action="store_true")
    args = parser.parse_args()

    ver_info = load_version_info(Path(__file__).resolve().parent)
    hw = SrLatchHw(base_addr=args.base, mock=args.mock, ver_info=ver_info)
    server = ThreadingHTTPServer((args.host, args.port), make_handler(hw, Path(args.ui_dir)))
    print(f"17_sr_latch web listening on http://{args.host}:{args.port} (base=0x{args.base:08X}, mock={args.mock})", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
