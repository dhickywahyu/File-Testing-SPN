#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SPN Test Launcher - menu pemilihan service pengujian di Raspberry Pi.

Alur:
  1. Operator membuka shortcut "SPN Test Launcher" di desktop.
  2. Program ini menyalakan web server kecil (127.0.0.1:8099) + Chromium layar penuh berisi daftar service
     (dibaca dari folder services/*.json -> mudah ditambah, 10-20+ service).
  3. Operator memilih service -> service lain yang aktif dihentikan, service terpilih dijalankan
     (systemctl start, diizinkan tanpa password oleh aturan polkit), lalu layar pindah ke UI service.
  4. Di dalam service operator menekan "Keluar Service" -> service berhenti -> launcher menutup layar
     dan ikut keluar -> kembali ke desktop tanpa service berjalan.
     Menutup layar dengan Alt+F4 juga menghentikan service.

Tidak ada yang berjalan saat boot: launcher hanya hidup selama dibuka.
"""
import fcntl
import json
import os
import re
import signal
import subprocess
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

BASE = Path(__file__).resolve().parent
SERVICES_DIR = BASE / "services"
WEB_DIR = BASE / "web"
COMMON_DIR = BASE / "common"
HOST, PORT = "127.0.0.1", int(os.environ.get("SPN_LAUNCHER_PORT", "8099"))
PROFILE = Path.home() / ".config" / "spn-launcher-chromium"
START_TIMEOUT_S = 45
VERSION = "1.0"

TYPES = {".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8",
         ".js": "application/javascript; charset=utf-8", ".svg": "image/svg+xml", ".png": "image/png",
         ".json": "application/json; charset=utf-8"}
UNIT_RE = re.compile(r"^[A-Za-z0-9@_.:-]+\.service$")


def log(msg):
    print(time.strftime("%H:%M:%S"), msg, flush=True)


# --------------------------------------------------------------------------- registry
def load_services():
    """Baca semua services/*.json. File yang rusak dilewati (dan dilaporkan)."""
    items, errors = [], []
    for p in sorted(SERVICES_DIR.glob("*.json")):
        try:
            d = json.loads(p.read_text(encoding="utf-8"))
            if not d.get("enabled", True):
                continue
            sid = str(d.get("id") or p.stem)
            unit = str(d["unit"])
            if not unit.endswith(".service"):
                unit += ".service"
            if not UNIT_RE.match(unit):
                raise ValueError("nama unit tidak valid: %s" % unit)
            items.append({
                "id": sid, "unit": unit,
                "name": str(d.get("name", sid)),
                "description": str(d.get("description", "")),
                "url": str(d.get("url", "http://127.0.0.1:8080")),
                "health": str(d.get("health", "/")),
                "icon": str(d.get("icon", "generic")),
                "color": str(d.get("color", "#3b82f6")),
                "category": str(d.get("category", "Lainnya")),
                "version": str(d.get("version", "")),
                "order": int(d.get("order", 100)),
            })
        except Exception as e:  # noqa: BLE001
            errors.append("%s: %s" % (p.name, e))
    items.sort(key=lambda s: (s["order"], s["name"].lower()))
    return items, errors


def unit_states(units):
    """ActiveState tiap unit dalam satu panggilan systemctl."""
    if not units:
        return {}
    try:
        out = subprocess.run(["systemctl", "show", "-p", "Id", "-p", "ActiveState", "-p", "LoadState", "--"] + units,
                             capture_output=True, text=True, timeout=8).stdout
    except Exception:  # noqa: BLE001
        return {u: "unknown" for u in units}
    res, cur = {}, {}
    for block in out.strip().split("\n\n"):
        cur = dict(line.split("=", 1) for line in block.splitlines() if "=" in line)
        uid = cur.get("Id")
        if uid:
            state = cur.get("ActiveState", "unknown")
            if cur.get("LoadState") == "not-found":
                state = "not-found"
            res[uid] = state
    for i, u in enumerate(units):  # unit yang belum ter-load kadang dilaporkan dengan Id berbeda
        res.setdefault(u, "unknown")
    return res


def systemctl(verb, unit, timeout=40):
    r = subprocess.run(["systemctl", "--no-ask-password", verb, unit], capture_output=True, text=True, timeout=timeout)
    return r.returncode == 0, (r.stderr or r.stdout).strip()


def journal_tail(unit, n=15):
    try:
        r = subprocess.run(["journalctl", "-u", unit, "-n", str(n), "--no-pager", "-o", "cat"],
                           capture_output=True, text=True, timeout=6)
        return r.stdout.strip()[-2500:]
    except Exception:  # noqa: BLE001
        return ""


def url_ok(url, timeout=1.0):
    try:
        with urllib.request.urlopen(url, timeout=timeout) as r:
            return 200 <= r.status < 500
    except Exception:  # noqa: BLE001
        return False


# --------------------------------------------------------------------------- launcher
class Launcher:
    def __init__(self):
        self.lock = threading.Lock()
        self.current = None        # service yang sedang dibuka lewat launcher
        self.seen_active = False
        self.browser = None
        self.quitting = threading.Event()
        self.busy = None           # id service yang sedang dinyalakan

    def find(self, sid):
        for s in load_services()[0]:
            if s["id"] == sid:
                return s
        return None

    def listing(self):
        items, errors = load_services()
        states = unit_states([s["unit"] for s in items])
        for s in items:
            s["state"] = states.get(s["unit"], "unknown")
        return {"services": items, "errors": errors, "current": self.current["id"] if self.current else None,
                "busy": self.busy, "host": os.uname().nodename, "version": VERSION}

    def start(self, sid):
        svc = self.find(sid)
        if not svc:
            return False, {"message": "Service tidak ditemukan: %s" % sid}
        with self.lock:
            if self.busy:
                return False, {"message": "Sedang menyalakan service lain, tunggu sebentar"}
            self.busy = sid
        try:
            items, _ = load_services()
            states = unit_states([s["unit"] for s in items])
            # hanya satu service boleh aktif (umumnya berbagi port 8080 / serial / GPIO)
            for other in items:
                if other["unit"] != svc["unit"] and states.get(other["unit"]) in ("active", "activating", "reloading"):
                    log("hentikan %s" % other["unit"])
                    ok, err = systemctl("stop", other["unit"])
                    if not ok:
                        return False, {"message": "Gagal menghentikan %s" % other["name"], "detail": err}
            if states.get(svc["unit"]) == "not-found":
                return False, {"message": "Unit %s belum terpasang di systemd" % svc["unit"],
                               "detail": "Jalankan installer service tersebut / install-launcher.sh"}
            log("start %s" % svc["unit"])
            ok, err = systemctl("start", svc["unit"])
            if not ok:
                return False, {"message": "Gagal menjalankan %s" % svc["name"],
                               "detail": (err + "\n\n" + journal_tail(svc["unit"])).strip()}
            health = svc["url"].rstrip("/") + "/" + svc["health"].lstrip("/")
            t0 = time.monotonic()
            while time.monotonic() - t0 < START_TIMEOUT_S:
                if url_ok(health):
                    with self.lock:
                        self.current, self.seen_active = svc, True
                    log("%s siap (%.1f s)" % (svc["name"], time.monotonic() - t0))
                    return True, {"url": svc["url"], "name": svc["name"]}
                st = unit_states([svc["unit"]]).get(svc["unit"])
                if st in ("failed", "inactive"):
                    break
                time.sleep(0.4)
            detail = journal_tail(svc["unit"])
            systemctl("stop", svc["unit"])
            return False, {"message": "%s tidak merespon di %s" % (svc["name"], svc["url"]), "detail": detail}
        finally:
            with self.lock:
                self.busy = None

    def open_running(self, sid):
        """Service sudah aktif (mis. dijalankan manual) -> buka UI-nya dan awasi."""
        svc = self.find(sid)
        if not svc:
            return False, {"message": "Service tidak ditemukan"}
        with self.lock:
            self.current, self.seen_active = svc, True
        return True, {"url": svc["url"], "name": svc["name"]}

    def stop(self, sid):
        svc = self.find(sid)
        if not svc:
            return False, {"message": "Service tidak ditemukan"}
        ok, err = systemctl("stop", svc["unit"])
        return ok, {"message": "%s dihentikan" % svc["name"] if ok else "Gagal: %s" % err}

    # -- browser ---------------------------------------------------------------
    def open_browser(self):
        exe = None
        for c in ("chromium", "chromium-browser"):
            for d in os.environ.get("PATH", "/usr/bin:/bin").split(":"):
                if os.access(os.path.join(d, c), os.X_OK):
                    exe = os.path.join(d, c)
                    break
            if exe:
                break
        if not exe:
            log("Chromium tidak ditemukan")
            return False
        subprocess.run(["pkill", "-f", "user-data-dir=%s" % PROFILE], capture_output=True)
        args = [exe, "--user-data-dir=%s" % PROFILE, "--kiosk", "--noerrdialogs", "--disable-infobars",
                "--no-first-run", "--disable-session-crashed-bubble", "--disable-features=Translate",
                "--password-store=basic", "--check-for-update-interval=31536000", "--incognito",
                "http://%s:%d/" % (HOST, PORT)]
        if os.environ.get("WAYLAND_DISPLAY"):          # desktop labwc (Bookworm/Trixie)
            args.insert(1, "--ozone-platform=wayland")
        self.browser = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                        start_new_session=True)
        return True

    def close_browser(self):
        if self.browser and self.browser.poll() is None:
            try:
                os.killpg(self.browser.pid, signal.SIGTERM)
            except Exception:  # noqa: BLE001
                pass
            try:
                self.browser.wait(4)
            except Exception:  # noqa: BLE001
                pass
        subprocess.run(["pkill", "-f", "user-data-dir=%s" % PROFILE], capture_output=True)

    def quit(self, stop_current):
        if self.quitting.is_set():
            return
        self.quitting.set()
        if stop_current and self.current:
            log("hentikan %s (layar ditutup)" % self.current["unit"])
            systemctl("stop", self.current["unit"])
        self.close_browser()

    def monitor(self):
        """Service berhenti (Keluar Service) -> tutup layar. Layar ditutup (Alt+F4) -> hentikan service."""
        while not self.quitting.is_set():
            time.sleep(0.6)
            if self.browser is not None and self.browser.poll() is not None:
                log("layar kiosk ditutup")
                self.quit(stop_current=True)
                break
            cur = self.current
            if cur:
                st = unit_states([cur["unit"]]).get(cur["unit"])
                if st in ("inactive", "failed", "deactivating"):
                    if st == "deactivating":
                        continue
                    log("%s berhenti -> kembali ke desktop" % cur["name"])
                    self.current = None
                    self.quit(stop_current=False)
                    break


LAUNCHER = Launcher()


class Handler(BaseHTTPRequestHandler):
    server_version = "SPNLauncher/" + VERSION

    def log_message(self, *a):
        pass

    def _send(self, code, body, ctype):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _json(self, code, obj):
        self._send(code, json.dumps(obj).encode("utf-8"), "application/json; charset=utf-8")

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/api/services":
            return self._json(200, LAUNCHER.listing())
        if path == "/":
            path = "/index.html"
        root = COMMON_DIR if path.startswith("/common/") else WEB_DIR
        rel = path[len("/common/"):] if root is COMMON_DIR else path.lstrip("/")
        target = (root / rel).resolve()
        if root not in target.parents or not target.is_file():
            return self._send(404, b"Not found", "text/plain")
        self._send(200, target.read_bytes(), TYPES.get(target.suffix, "application/octet-stream"))

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        try:
            n = int(self.headers.get("Content-Length") or 0)
            body = json.loads(self.rfile.read(min(n, 4096)) or b"{}") if n else {}
        except ValueError:
            return self._json(400, {"ok": False, "message": "Request tidak valid"})
        sid = str(body.get("id", ""))
        if path == "/api/start":
            ok, res = LAUNCHER.start(sid)
        elif path == "/api/open":
            ok, res = LAUNCHER.open_running(sid)
        elif path == "/api/stop":
            ok, res = LAUNCHER.stop(sid)
        elif path == "/api/quit":
            self._json(200, {"ok": True})
            threading.Timer(0.3, LAUNCHER.quit, kwargs={"stop_current": False}).start()
            return
        else:
            return self._json(404, {"ok": False, "message": "Endpoint tidak ada"})
        res["ok"] = ok
        self._json(200 if ok else 409, res)


def main():
    no_browser = "--no-browser" in sys.argv
    lock_f = open("/tmp/spn-launcher-%d.lock" % os.getuid(), "w")
    try:
        fcntl.flock(lock_f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        log("Launcher sudah terbuka")
        return 0
    try:
        srv = ThreadingHTTPServer((HOST, PORT), Handler)
    except OSError as e:
        log("Port %d terpakai: %s" % (PORT, e))
        return 1
    srv.daemon_threads = True
    signal.signal(signal.SIGTERM, lambda *_: LAUNCHER.quit(stop_current=False))
    threading.Thread(target=srv.serve_forever, kwargs={"poll_interval": 0.3}, daemon=True).start()
    log("SPN Test Launcher di http://%s:%d" % (HOST, PORT))
    if not no_browser and not LAUNCHER.open_browser():
        return 1
    mon = threading.Thread(target=LAUNCHER.monitor, daemon=True)
    mon.start()
    try:
        LAUNCHER.quitting.wait()
    except KeyboardInterrupt:
        LAUNCHER.quit(stop_current=False)
    time.sleep(0.3)
    srv.shutdown()
    log("Launcher ditutup")
    return 0


if __name__ == "__main__":
    sys.exit(main())
