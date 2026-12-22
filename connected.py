"""Run the local chess service and its private ChatGPT tunnel."""

import os
from pathlib import Path
import subprocess
import sys
import time
import urllib.error
import urllib.request
import webbrowser


ROOT = Path(__file__).parent
TOOLS = ROOT / ".tools"
KEY_FILE = TOOLS / "runtime-key.dpapi"
TUNNEL = TOOLS / "tunnel-client" / "tunnel-client.exe"


def reachable(url: str) -> bool:
    try:
        with urllib.request.urlopen(url, timeout=1) as response:
            return response.status == 200
    except (OSError, urllib.error.URLError):
        return False


def main() -> int:
    if not KEY_FILE.is_file():
        print("Tunnel key missing. Save the restricted runtime key with save_runtime_key.ps1.")
        return 1
    if not TUNNEL.is_file():
        print("tunnel-client is missing from .tools/tunnel-client.")
        return 1
    try:
        import win32crypt
        key = win32crypt.CryptUnprotectData(KEY_FILE.read_bytes(), None, None, None, 0)[1].decode()
    except Exception as exc:
        print(f"Cannot decrypt the tunnel key for this Windows user: {type(exc).__name__}")
        return 1

    env = os.environ.copy()
    env["CONTROL_PLANE_API_KEY"] = key
    key = None
    log_dir = TOOLS / "logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    owned = []
    flags = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0
    try:
        if not reachable("http://127.0.0.1:8787/api/game"):
            with (log_dir / "chess-app.log").open("a", encoding="utf-8") as log:
                owned.append(subprocess.Popen(
                    [sys.executable, str(ROOT / "app.py")], cwd=ROOT,
                    stdout=log, stderr=subprocess.STDOUT, creationflags=flags,
                ))
            for _ in range(30):
                if reachable("http://127.0.0.1:8787/api/game"):
                    break
                if owned[-1].poll() is not None:
                    raise RuntimeError("Chess app exited. Check .tools/logs/chess-app.log")
                time.sleep(0.3)
            else:
                raise RuntimeError("Chess app did not start. Check .tools/logs/chess-app.log")

        with (log_dir / "tunnel.log").open("a", encoding="utf-8") as log:
            tunnel = subprocess.Popen(
                [str(TUNNEL), "run", "--profile", "local-chess", "--profile-dir", str(TOOLS / "profiles")],
                cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, creationflags=flags,
            )
            owned.append(tunnel)
        env["CONTROL_PLANE_API_KEY"] = ""
        for _ in range(60):
            if reachable("http://127.0.0.1:8788/readyz"):
                break
            if tunnel.poll() is not None:
                raise RuntimeError("Tunnel exited. Check .tools/logs/tunnel.log")
            time.sleep(0.5)
        else:
            raise RuntimeError("Tunnel did not become ready. Check .tools/logs/tunnel.log")

        webbrowser.open("http://127.0.0.1:8787/board")
        print("Chess board and private ChatGPT tunnel are running. Press Ctrl+C to stop both.")
        while True:
            if tunnel.poll() is not None:
                raise RuntimeError("Tunnel stopped. Check .tools/logs/tunnel.log")
            time.sleep(1)
    except KeyboardInterrupt:
        print("Stopping chess connection.")
        return 0
    except RuntimeError as exc:
        print(exc)
        return 1
    finally:
        for process in reversed(owned):
            if process.poll() is None:
                process.terminate()
        for process in owned:
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()


if __name__ == "__main__":
    raise SystemExit(main())
