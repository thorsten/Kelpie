#!/usr/bin/env python3
"""Mac-Seite des USB-Decks:  python3 mac_bridge.py

Startet iproxy (USB-Tunnel zum iPad), holt Tastendruecke ab, fuehrt
`space toggle <Space>` aus und meldet `space status` zurueck.
Nur Spaces, die `space status` selbst kennt, werden geschaltet.
"""
import json, os, shutil, subprocess, sys, time, urllib.request

PORT = int(os.environ.get("USBDECK_PORT", "8080"))
SPACE = os.environ.get("USBDECK_SPACE", os.path.expanduser("~/bin/space"))
BASE = f"http://127.0.0.1:{PORT}"
INTERVAL = 1.0


def http(path, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data)
    with urllib.request.urlopen(req, timeout=3) as r:
        return json.loads(r.read())


def status():
    out = subprocess.run([SPACE, "status"], capture_output=True, text=True, timeout=20)
    if out.returncode != 0:
        raise RuntimeError(out.stderr.strip() or "space status fehlgeschlagen")
    return json.loads(out.stdout)


def main():
    if not os.path.exists(SPACE):
        sys.exit(f"Skript nicht gefunden: {SPACE} (USBDECK_SPACE setzen)")
    proxy = None
    if os.environ.get("USBDECK_NO_IPROXY") != "1":
        if not shutil.which("iproxy"):
            sys.exit("iproxy fehlt: brew install libusbmuxd")
        proxy = subprocess.Popen(["iproxy", f"{PORT}:{PORT}"],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    connected = None
    try:
        while True:
            try:
                spaces = status()
                known = {s["space"] for s in spaces}
                cmds = http("/poll")["commands"]
                for name in cmds:
                    if name not in known:
                        print(f"ignoriert (unbekannter Space): {name!r}")
                        continue
                    print(f"toggle {name}")
                    r = subprocess.run([SPACE, "toggle", name],
                                       capture_output=True, text=True, timeout=300)
                    print((r.stdout + r.stderr).strip())
                if cmds:
                    spaces = status()
                http("/status", {"spaces": spaces})
                if connected is not True:
                    print("iPad verbunden."); connected = True
            except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired) as e:
                if connected is not False:
                    print(f"warte auf iPad ... ({e})"); connected = False
                time.sleep(2)
            time.sleep(INTERVAL)
    except KeyboardInterrupt:
        pass
    finally:
        if proxy:
            proxy.terminate()


if __name__ == "__main__":
    main()
