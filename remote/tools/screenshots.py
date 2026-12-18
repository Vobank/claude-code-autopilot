"""Make the phone app screenshots for the README (remote/docs/screenshots) from the real server and web app.

Runs a copy of autopilot_remote.py and the web app against a throwaway config folder and a demo project (nothing
of yours is read or changed), pairs a headless Chrome or Edge through the normal `#pair=` link and saves two
phone-sized pictures: English in the dark theme and Russian in the light one. With --gif it also makes
phone-demo.gif: four staged steps of a demo run (readiness 30% to 100%), English, dark. The copy's stylesheet gets two lines a
phone would not need: the page is 390 px wide (headless Chrome will not make a window that narrow) and the body text
uses Roboto, else Arial, as on Android (a PC's own system font is not what a phone shows).

    python -I remote/tools/screenshots.py [--browser PATH] [--out DIR] [--gif]

Needs Chrome, Chromium or Edge, and Pillow (to cut the picture to the phone's width). The demo project is fixed,
but the page shows the clock (resets, "updated"), so every run makes slightly different pictures: commit them
only when the app's look changed.
"""
import argparse
import json
import os
import re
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
SERVER_SRC = REMOTE / "server" / "autopilot_remote.py"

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


def future_skew() -> int:
    m = re.search(r"^FUTURE_SKEW = (\d+)", SERVER_SRC.read_text(encoding="utf-8"), re.M)
    if not m:
        sys.exit("FUTURE_SKEW not found in autopilot_remote.py")
    return int(m.group(1))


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


def shoot(lang: str, scheme: str, browser: str, out: Path, tmp: Path, steps=None) -> None:
    """One picture per (log text, file name) in steps (default: the README picture), from one running server."""
    steps = steps or [(LOGS[lang], f"phone-{lang}-{scheme}.png")]
    conf = tmp / f"conf-{lang}"
    proj = tmp / lang / "invoice-service"
    (proj / ".claude" / "autopilot").mkdir(parents=True)
    (proj / ".autopilot").mkdir()   # the run's log lives here (#93); the flag stays in .claude/autopilot
    (proj / ".claude" / "autopilot" / "on").write_text("session=demo\n", encoding="utf-8")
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
        # A just-started server refuses signed requests for FUTURE_SKEW seconds (against replays): let it pass.
        time.sleep(future_skew() + 2)
        token = json.loads((conf / "autopilot-remote.json").read_text(encoding="utf-8"))["token"]
        for i, (log, name) in enumerate(steps):
            (proj / ".autopilot" / "log.md").write_text(log, encoding="utf-8")
            snap(browser, lang, scheme, port, token, tmp / f"profile-{lang}-{i}", out / name)
    finally:
        srv.terminate()
        try:
            srv.wait(10)
        except subprocess.TimeoutExpired:
            srv.kill()


def snap(browser: str, lang: str, scheme: str, port: int, token: str, profile: Path, png: Path) -> None:
    """Pair a fresh headless browser through the #pair= link and save the page as png (phone width)."""
    args = [browser, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
            f"--user-data-dir={profile}", f"--lang={lang}", f"--accept-lang={lang}",
            f"--window-size=520,{HEIGHT}", f"--force-device-scale-factor={SCALE}", "--virtual-time-budget=8000",
            f"--blink-settings=preferredColorScheme={0 if scheme == 'dark' else 1}",
            f"--screenshot={png}", f"http://127.0.0.1:{port}/#pair={token}"]
    if scheme == "dark":
        args.insert(1, "--force-dark-mode")
    subprocess.run(args, check=True, timeout=120, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    crop(png)
    print("saved", png)


# The demo GIF: the same run seen four times as it goes, from a plan item to a finished project.
GIF_STEPS = [
    (30, "API docs skeleton and the PDF template", "Project scaffold: tests, CI and one-command install"),
    (55, "PDF export matching the template", "API docs skeleton and the PDF template"),
    (72, "Email delivery: retry with backoff and a dead-letter folder (medium)", "PDF export: 14 tests, matches the template pixel for pixel"),
    (100, "Release notes and the last strict review", "Email delivery: retries, dead letters, 9 tests"),
]


def gif(browser: str, out: Path, tmp: Path) -> Path:
    """remote/docs/screenshots/phone-demo.gif: four stages of a demo run, English, dark theme."""
    from PIL import Image
    steps = []
    for pct, nxt, done in GIF_STEPS:
        log = LOGS["en"]
        for old, new in (("- [ ] Email delivery: retry with backoff and a dead-letter folder (medium)", "- [ ] " + nxt),
                         ("- [x] PDF export: 14 tests, matches the template pixel for pixel", "- [x] " + done),
                         ("Readiness: 72% (13 of 18 criteria verified)",
                          f"Readiness: {pct}% ({round(18 * pct / 100)} of 18 criteria verified)")):
            if old not in log:
                sys.exit(f"the demo log changed: {old!r} is not in LOGS['en'] any more; update GIF_STEPS")
            log = log.replace(old, new)
        steps.append((log, f"gif-{pct}.png"))
    work = tmp / "gif"   # its own folder: the README pictures used tmp/en already
    work.mkdir()
    shoot("en", "dark", browser, work, work, steps)
    frames = []
    for _, name in steps:
        with Image.open(work / name) as im:
            top = 700 * SCALE   # the upper 700 px of the page: limits, readiness, current step, last done
            small = im.crop((0, 0, im.width, top)).resize((WIDTH, 700), Image.LANCZOS)
            frames.append(small.convert("P", palette=Image.ADAPTIVE, colors=128))
    path = out / "phone-demo.gif"
    frames[0].save(path, save_all=True, append_images=frames[1:], duration=[1600, 1600, 1600, 3000], loop=0, optimize=True)
    print("saved", path)
    return path


def crop(png: Path) -> None:
    """Cut the picture to the phone's width (the window is wider than the 390 px page)."""
    from PIL import Image   # checked in main()
    with Image.open(png) as im:
        if im.width < WIDTH * SCALE:
            sys.exit(f"{png.name}: the browser made a {im.width} px picture, narrower than the phone's {WIDTH * SCALE}")
        im.crop((0, 0, WIDTH * SCALE, im.height)).save(png, optimize=True)
    with Image.open(png) as im:
        if im.size != (WIDTH * SCALE, HEIGHT * SCALE):
            sys.exit(f"{png.name}: {im.size}, expected {(WIDTH * SCALE, HEIGHT * SCALE)}")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--browser", default="", help="path to Chrome, Chromium or Edge")
    ap.add_argument("--out", default=str(REMOTE / "docs" / "screenshots"), help="folder for the PNG files")
    ap.add_argument("--gif", action="store_true", help="also make phone-demo.gif (four stages of a demo run)")
    a = ap.parse_args()
    try:
        import PIL  # noqa: F401
    except ImportError:
        sys.exit("Pillow is needed to cut the pictures to the phone's width: pip install pillow")
    browser = find_browser(a.browser)
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    tmp = Path(tempfile.mkdtemp(prefix="ar-shots-"))
    try:
        shoot("en", "dark", browser, out, tmp)
        shoot("ru", "light", browser, out, tmp)
        if a.gif:
            gif(browser, out, tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
