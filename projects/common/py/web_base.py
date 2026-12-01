#!/usr/bin/env python3
from __future__ import annotations

import json
import re
import sys
import mimetypes
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs
from typing import Any, Callable, Optional

from fpga_common import decode_usr_access_ts


def _parse_dec_field(raw: str) -> int:
    s = raw.strip()
    if not re.fullmatch(r"[0-9]+", s):
        raise ValueError(f"'{raw}' ist keine gültige Dezimalzahl")
    return int(s, 10)


def _parse_single_int(name: str, raw: str, lo: int, hi: int) -> int:
    s = raw.strip()
    if not re.fullmatch(r"[0-9]+", s):
        raise ValueError(f"{name}: '{raw}' ist keine Dezimalzahl")
    val = int(s, 10)
    if not (lo <= val <= hi):
        raise ValueError(f"{name}={val} außerhalb des gültigen Bereichs [{lo}..{hi}]")
    return val


def _query_int(params: dict[str, list[str]], names: tuple[str, ...], default: int, lo: int, hi: int) -> int:
    parsed: list[tuple[str, int]] = []
    for n in names:
        if n in params and params[n]:
            parsed.append((n, _parse_single_int(n, params[n][0], lo, hi)))
    if not parsed:
        return default
    vals = {v for _, v in parsed}
    if len(vals) > 1:
        raise ValueError(f"Widersprüchliche Parameter für {'/'.join(names)}: {parsed}")
    return parsed[0][1]



def load_version_info(version_path: Path) -> dict[str, Any]:
    """Liest VERSION ein und liefert erwartete HW-Hex-ID (Dezimal-Hex) sowie SW-Version."""
    kv: dict[str, int] = {}
    for line in version_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = [part.strip() for part in line.split("=", 1)]
        kv[k] = _parse_dec_field(v)

    required = ("HW_PROJ", "HW_MAJOR", "HW_PATCH", "SW_MAJOR", "SW_MINOR", "SW_PATCH")
    missing = [k for k in required if k not in kv]
    if missing:
        raise ValueError(f"Fehlende Schlüssel in {version_path}: {missing}")

    hw_proj = kv["HW_PROJ"]
    hw_major = kv["HW_MAJOR"]
    hw_patch = kv["HW_PATCH"]
    sw_major = kv["SW_MAJOR"]
    sw_minor = kv["SW_MINOR"]
    sw_patch = kv["SW_PATCH"]

    for name, val, lo, hi in (
        ("HW_PROJ", hw_proj, 0, 99),
        ("HW_MAJOR", hw_major, 0, 99),
        ("HW_PATCH", hw_patch, 0, 9999),
    ):
        if not (lo <= val <= hi):
            raise ValueError(f"{name}={val} out of range [{lo}..{hi}] in {version_path}")

    hw_hex_str = f"{hw_proj:02d}{hw_major:02d}{hw_patch:04d}"
    hw_expected_int = int(hw_hex_str, 16)
    return {
        "hw_version_expected": f"0x{hw_expected_int:08X}",
        "hw_version_expected_int": hw_expected_int,
        "sw_version": f"{sw_major}.{sw_minor}.{sw_patch}",
    }


def render_index_html(index_path: Path, asset_dirs: list[Path], sw_version: str) -> bytes:
    """Ersetzt __ASSET_VER__ durch <sw_version>-<max_mtime>."""
    max_mtime = 0
    for d in asset_dirs:
        if d.is_dir():
            for f in d.rglob("*"):
                if f.is_file():
                    max_mtime = max(max_mtime, int(f.stat().st_mtime))
    token = f"{sw_version}-{max_mtime}"
    html = index_path.read_text(encoding="utf-8").replace("__ASSET_VER__", token)
    return html.encode("utf-8")


def build_status_payload(
    ver_info: dict[str, Any],
    hw_ver_raw: int,
    build_ts_raw: int,
    extra: Optional[dict[str, Any]] = None,
) -> dict[str, Any]:
    """Baut den gemeinsamen /api/status-Block mit HW/SW-Version und Build-Zeitstempel."""
    payload: dict[str, Any] = {
        "version": f"0x{int(hw_ver_raw) & 0xFFFFFFFF:08X}",
        "hw_version_expected": ver_info["hw_version_expected"],
        "sw_version": ver_info["sw_version"],
        "build_ts_raw": f"0x{int(build_ts_raw) & 0xFFFFFFFF:08X}",
        "build_ts": decode_usr_access_ts(build_ts_raw),
    }
    if extra:
        payload.update(extra)
    return payload


class ReusableThreadingHTTPServer(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


def make_handler(
    web_dir: Path,
    version_path: Path,
    status_fn: Callable[[], dict[str, Any]],
    events_fn: Optional[Callable[[int, int], dict[str, Any]]] = None,
    post_handlers: Optional[dict[str, Callable[[dict[str, Any]], dict[str, Any]]]] = None,
) -> type[BaseHTTPRequestHandler]:
    """Erzeugt einen HTTP-Handler mit no-store, Cache-Buster und JSON-Endpunkten."""
    post_map = post_handlers or {}

    class DashboardHandler(BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args: Any) -> None:
            return

        def _send_json(self, code: int, obj: dict[str, Any]) -> None:
            raw = json.dumps(obj).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(raw)

        def _send_bytes(self, code: int, ctype: str, raw: bytes) -> None:
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(raw)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(raw)

        def do_GET(self) -> None:
            path = self.path.split("?", 1)[0]
            ver_info = load_version_info(version_path)
            if path == "/api/status":
                try:
                    payload = status_fn()
                except Exception as exc:
                    print(f"[web_base] /api/status error: {exc}", file=sys.stderr)
                    self._send_json(500, {"ok": False, "error": str(exc)})
                    return
                self._send_json(200, payload)
                return
            if path == "/api/events" and events_fn is not None:
                qs = self.path.split("?", 1)[1] if "?" in self.path else ""
                params = parse_qs(qs, keep_blank_values=True)
                try:
                    since_id = _query_int(params, ("since", "since_id"), default=0, lo=0, hi=(1 << 63) - 1)
                    limit_raw = _query_int(params, ("limit",), default=500, lo=1, hi=(1 << 63) - 1)
                    limit = min(limit_raw, 2000)
                except ValueError as exc:
                    self._send_json(400, {"ok": False, "error": str(exc)})
                    return
                try:
                    payload = events_fn(since_id, limit)
                except Exception as exc:
                    print(f"[web_base] /api/events error: {exc}", file=sys.stderr)
                    self._send_json(500, {"ok": False, "error": str(exc)})
                    return
                self._send_json(200, payload)
                return
                try:
                    payload = events_fn(since_id, limit)
                except Exception as exc:
                    print(f"[web_base] /api/events error: {exc}", file=sys.stderr)
                    self._send_json(500, {"ok": False, "error": str(exc)})
                    return
                self._send_json(200, payload)
                return
                self._send_json(200, payload)
                return
                try:
                    payload = events_fn(since_id, limit)
                except Exception as exc:
                    print(f"[web_base] /api/events error: {exc}", file=sys.stderr)
                    self._send_json(500, {"ok": False, "error": str(exc)})
                    return
                self._send_json(200, payload)
                return
            if path in ("/", "/index.html"):
                idx = web_dir / "index.html"
                if not idx.is_file():
                    self._send_bytes(404, "text/plain; charset=utf-8", b"index.html not found")
                    return
                body = render_index_html(idx, [web_dir], ver_info["sw_version"])
                self._send_bytes(200, "text/html; charset=utf-8", body)
                return

            rel = path.lstrip("/")
            target = (web_dir / rel).resolve()
            try:
                target.relative_to(web_dir.resolve())
            except ValueError:
                self._send_bytes(403, "text/plain; charset=utf-8", b"Forbidden")
                return
            if not target.is_file():
                self._send_bytes(404, "text/plain; charset=utf-8", b"Not found")
                return
            ctype, _ = mimetypes.guess_type(str(target))
            if target.suffix == ".js":
                ctype = "application/javascript; charset=utf-8"
            elif target.suffix == ".css":
                ctype = "text/css; charset=utf-8"
            self._send_bytes(200, ctype or "application/octet-stream", target.read_bytes())

        def do_POST(self) -> None:
            path = self.path.split("?", 1)[0]
            fn = post_map.get(path)
            if fn is None:
                self._send_bytes(404, "text/plain; charset=utf-8", b"Not found")
                return
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length > 0 else b"{}"
            try:
                payload = json.loads(raw.decode("utf-8") or "{}")
                if not isinstance(payload, dict):
                    raise ValueError("JSON body must be an object")
                res = fn(payload)
                self._send_json(200, res)
            except Exception as exc:
                self._send_json(400, {"ok": False, "error": str(exc)})

    return DashboardHandler
