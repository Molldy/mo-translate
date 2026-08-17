"""Desktop launcher for MoTranslate Next (Windows only).

Hosts the existing Gradio web UI inside a native PyWebView window
(Edge WebView2 / EdgeChromium backend) instead of opening the system
browser, so the app feels like a standalone desktop application.

This module is deliberately independent from ``main.py`` / ``setup_gui``:
it is used by the PyStand bootstrap script (``script/_pystand_static.int``)
in desktop mode, and can also be launched directly for development with:

    python -m pdf2zh_next.desktop

Lifecycle:
    main thread:
        1. warmup babeldoc assets (doclayout models, cached in ~/.cache/babeldoc)
        2. chdir to a stable per-user working directory (pdf2zh_files output)
        3. start the Gradio server in a daemon thread (127.0.0.1:<free port>)
        4. open the native PyWebView window pointed at the local URL
        5. on window close: shut the Gradio server down and exit
"""

from __future__ import annotations

import logging
import os
import socket
import sys
import threading
from pathlib import Path

log = logging.getLogger("pdf2zh_next.desktop")

APP_NAME = "MoTranslate"
DEFAULT_WIDTH = 1360
DEFAULT_HEIGHT = 860
DEFAULT_MIN_WIDTH = 1000
DEFAULT_MIN_HEIGHT = 700
GRADIO_START_TIMEOUT_S = 180

#: Env var to force the WebView2 devtools (debug window) on.
DEBUG_ENV = "PDF2ZH_DESKTOP_DEBUG"


def _bypass_proxy_for_localhost() -> None:
    """Ensure localhost HTTP traffic never goes through a system proxy.

    Gradio 5 performs a startup self-check against http://127.0.0.1:<port>
    and fails (502) if a global proxy intercepts localhost. Applies also to
    real users running proxy software in global mode.
    """
    for key in ("NO_PROXY", "no_proxy"):
        existing = os.environ.get(key, "")
        additions = [x for x in ("127.0.0.1", "localhost") if x not in existing.split(",")]
        if additions:
            os.environ[key] = ",".join([existing, *additions]).lstrip(",")


def _free_port() -> int:
    """Pick a free TCP port on 127.0.0.1 for the local Gradio server."""
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _ensure_work_dir() -> Path:
    """Stabilise the process working directory.

    The GUI code writes relative paths (``pdf2zh_files``) and computes the
    PDF preview ``allowed_paths`` from ``Path.cwd()`` at import time, so we
    must chdir *before* importing ``pdf2zh_next.gui``.

    Preferred location is under %LOCALAPPDATA%; we fall back to the user
    home directory and finally to the current directory (e.g. sandboxed or
    read-only environments).
    """
    candidates = []
    base = os.environ.get("LOCALAPPDATA") or str(Path.home())
    candidates.append(Path(base) / "MoTranslate-next" / "work")
    candidates.append(Path.home() / "MoTranslate-next" / "work")
    candidates.append(Path.cwd())
    for work in candidates:
        try:
            work.mkdir(parents=True, exist_ok=True)
            os.chdir(work)
            log.info("Working directory: %s", work)
            return work
        except OSError as exc:
            log.warning("Cannot use working dir %s (%s); trying next", work, exc)
    return Path.cwd()


def _start_gradio(port: int, ready: threading.Event, holder: dict) -> None:
    """Start the Gradio server in the calling (daemon) thread.

    ``demo`` is a module-level singleton built when ``pdf2zh_next.gui`` is
    imported. We launch it with ``prevent_thread_lock=True`` so the server
    keeps running in this daemon thread while the main thread opens the
    native window, and ``inbrowser=False`` so Gradio never opens the system
    browser itself.
    """
    try:
        # Importing the GUI module also loads the user config (ConfigManager).
        from pdf2zh_next import gui as gui_module
        from pdf2zh_next.gui import pdf_preview_allowed_paths

        demo = gui_module.demo
        demo.launch(
            server_name="127.0.0.1",
            server_port=port,
            prevent_thread_lock=True,
            inbrowser=False,
            share=False,
            quiet=True,
            show_error=True,
            allowed_paths=[str(p) for p in pdf_preview_allowed_paths],
        )
        url = getattr(demo, "local_url", None) or f"http://127.0.0.1:{port}"
    except Exception as exc:  # surface startup failure to the main thread
        log.exception("Gradio server failed to start")
        holder["error"] = exc
        ready.set()
        return

    holder["url"] = url
    holder["demo"] = demo
    log.info("Gradio ready at %s", url)
    ready.set()


def main() -> int:
    # 0) never route localhost through a (possibly global) system proxy
    _bypass_proxy_for_localhost()

    # 1) babeldoc models: already restored from offline_assets_*.zip in the
    #    PyStand build, or downloaded once on first run.
    try:
        import babeldoc.assets.assets  # noqa: PLC0415

        log.info("Warmup babeldoc assets ...")
        babeldoc.assets.assets.warmup()
    except Exception:
        log.exception("babeldoc asset warmup failed; continuing anyway")

    # 2) stable working directory (must precede importing pdf2zh_next.gui)
    _ensure_work_dir()

    # 3) Gradio server in a daemon thread
    port = _free_port()
    ready = threading.Event()
    holder: dict = {}
    threading.Thread(
        target=_start_gradio, args=(port, ready, holder), daemon=True, name="gradio"
    ).start()
    if not ready.wait(timeout=GRADIO_START_TIMEOUT_S):
        log.error("Gradio server did not become ready within %ss", GRADIO_START_TIMEOUT_S)
        return 1
    if "error" in holder:
        return 1

    # 4) native window (must run on the main thread)
    try:
        import webview  # noqa: PLC0415
    except ImportError:
        log.error(
            "pywebview is not installed. Install the desktop extra first: "
            "pip install -e '.[desktop]'"
        )
        return 1

    url = holder["url"]
    log.info("Opening desktop window for %s", url)
    try:
        # Allow gr.File download buttons to save files (default: Downloads folder).
        webview.settings["ALLOW_DOWNLOADS"] = True
        webview.create_window(
            APP_NAME,
            url,
            width=DEFAULT_WIDTH,
            height=DEFAULT_HEIGHT,
            min_size=(DEFAULT_MIN_WIDTH, DEFAULT_MIN_HEIGHT),
            confirm_close=False,
            text_select=True,
        )
        webview.start(
            gui="edgechromium",
            debug=bool(os.environ.get(DEBUG_ENV)),
        )
    except Exception:
        log.exception("WebView window failed")
        return 1

    # 5) window closed -> shut the Gradio server down
    try:
        holder["demo"].close()
    except Exception:
        log.exception("Error while closing the Gradio server")
    log.info("Desktop app exited cleanly")
    return 0


if __name__ == "__main__":
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s %(message)s",
    )
    sys.exit(main())
