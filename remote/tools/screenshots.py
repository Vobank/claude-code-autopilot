"""Make the phone app screenshots for the README (remote/docs/screenshots) from the real server and web app.

Runs a copy of autopilot_remote.py and the web app against a throwaway config folder and a demo project (nothing
of yours is read or changed), pairs a headless Chrome or Edge through the normal `#pair=` link and saves two
phone-sized pictures: English in the dark theme and Russian in the light one. The copy's stylesheet gets two lines a
phone would not need: the page is 390 px wide (headless Chrome will not make a window that narrow) and the body text
uses Roboto, else Arial, as on Android (a PC's own system font is not what a phone shows).

    python -I remote/tools/screenshots.py [--browser PATH] [--out DIR]

Needs Chrome, Chromium or Edge. The demo state is fixed, so the pictures only change when the app does.
"""
import argparse
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REMOTE = HERE.parent
PHONE_CSS = """
html { width: 390px; overflow-x: hidden; }
body { font-family: Roboto, Arial, sans-serif; }
"""
WIDTH, HEIGHT, SCALE = 390, 1180, 2

LOGS = {
    "en": """# Goal
Ship the invoice service: PDF export, email delivery and a clean public API.

# Bar
- [x] B1 PDF export matches the template — check: pytest tests/test_pdf.py
- [ ] B2 emails retry with backoff — check: pytest tests/test_mail.py

# Plan
- [ ] Email delivery: retry with backoff and a dead-letter folder (medium)
- [ ] Public API docs with runnable examples (small)

# Done
- [x] PDF export: 14 tests, matches the template pixel for pixel

Readiness: 72% (13 of 18 criteria verified)

# Waiting for you
- Choose the email provider for production
""",
    "ru": """# Цель
Сервис счетов: экспорт в PDF, отправка по почте и аккуратный публичный API.

# Планка
- [x] B1 экспорт PDF совпадает с шаблоном — check: pytest tests/test_pdf.py
- [ ] B2 письма с повтором и паузой — check: pytest tests/test_mail.py

# План
- [ ] Отправка писем: повторы с паузой и папка недоставленных (medium)
- [ ] Документация API с рабочими примерами (small)

# Сделано
- [x] Экспорт в PDF: 14 тестов, точно по шаблону

Готовность: 72% (13 из 18 критериев проверены)

# Ждёт тебя
- Выбрать почтовый сервис для продакшна
""",
}


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def find_browser(given: str) -> str:
    cands = [given] if given else [
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        shutil.which("google-chrome") or "", shutil.which("chromium") or "", shutil.which("chromium-browser") or "",
    ]
    for c in cands:
        if c and Path(c).exists():
            return c
    sys.exit("No Chrome, Chromium or Edge found: pass --browser PATH")


def wait_port(port: int, secs: float = 30) -> None:
    end = time.time() + secs
    while time.time() < end:
        with socket.socket() as s:
            if s.connect_ex(("127.0.0.1", port)) == 0:
                return
        time.sleep(0.2)
    sys.exit(f"the server did not open port {port}")


def shoot(lang: str, scheme: str, browser: str, out: Path, tmp: Path) -> None:
    conf = tmp / f"conf-{lang}"
    proj = tmp / lang / "invoice-service"
    (proj / ".claude" / "autopilot").mkdir(parents=True)
    (proj / ".claude" / "autopilot" / "on").write_text("session=demo\n", encoding="utf-8")
    (proj / ".claude" / "autopilot" / "log.md").write_text(LOGS[lang], encoding="utf-8")
    conf.mkdir()
    now = int(time.time())
    (conf / "autopilot-usage").write_text(
        f"five_pct=38\nfive_reset={now + 2 * 3600 + 900}\nweek_pct=41\nweek_reset={now + 3 * 86400}\nupdated={now}\n",
        encoding="utf-8")
    app = tmp / f"app-{lang}"
    shutil.copytree(REMOTE / "server", app / "server", ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copytree(REMOTE / "web", app / "web")
    with open(app / "web" / "style.css", "a", encoding="utf-8") as f:
        f.write(PHONE_CSS)
    port = free_port()
    env = dict(os.environ, CLAUDE_CONFIG_DIR=str(conf))
    srv = subprocess.Popen([sys.executable, "-I", str(app / "server" / "autopilot_remote.py"), "--project", str(proj), "--port", str(port),
                            "--local", "--no-browser"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        wait_port(port)
        # A just-started server refuses signed requests for FUTURE_SKEW (10 s) against replays; let it pass.
        time.sleep(12)
        token = json.loads((conf / "autopilot-remote.json").read_text(encoding="utf-8"))["token"]
        name = f"phone-{lang}-{scheme}.png"
        profile = tmp / f"profile-{lang}"
        args = [browser, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
                f"--user-data-dir={profile}", f"--lang={lang}", f"--accept-lang={lang}",
                f"--window-size=520,{HEIGHT}", f"--force-device-scale-factor={SCALE}", "--virtual-time-budget=8000",
                f"--blink-settings=preferredColorScheme={0 if scheme == 'dark' else 1}",
                f"--screenshot={out / name}", f"http://127.0.0.1:{port}/#pair={token}"]
        if scheme == "dark":
            args.insert(1, "--force-dark-mode")
        subprocess.run(args, check=True, timeout=120, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        crop(out / name)
        print("saved", out / name)
    finally:
        srv.terminate()
        try:
            srv.wait(10)
        except subprocess.TimeoutExpired:
            srv.kill()


def crop(png: Path) -> None:
    """Cut the picture to the phone's width (the window is wider than the 390 px page)."""
    try:
        from PIL import Image
    except ImportError:
        print("Pillow not installed: the picture keeps the window's width", file=sys.stderr)
        return
    with Image.open(png) as im:
        im.crop((0, 0, WIDTH * SCALE, im.height)).save(png, optimize=True)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--browser", default="", help="path to Chrome, Chromium or Edge")
    ap.add_argument("--out", default=str(REMOTE / "docs" / "screenshots"), help="folder for the PNG files")
    a = ap.parse_args()
    browser = find_browser(a.browser)
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    tmp = Path(tempfile.mkdtemp(prefix="ar-shots-"))
    try:
        shoot("en", "dark", browser, out, tmp)
        shoot("ru", "light", browser, out, tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
