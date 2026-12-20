"""Headless Playwright Chromium with a screencast for the app's viewer.

One owner thread runs Playwright (its sync objects are bound to a thread); tool
calls and the viewer's routes submit work to it. The screencast is pumped
between jobs so frames keep flowing while the page is idle.

shortcut: one page, one turn at a time — a second tab opened by the user is not
adopted, and the viewer is a mirror, not a native web view.
"""

from __future__ import annotations

import atexit
import base64
import json
import os
import queue
import threading
import time
from pathlib import Path
from urllib.parse import urlparse

from ..base import ToolResult, ToolSchema
from .files import resolve_in

SNAPSHOT_CHARS = 10_000
EVAL_CHARS = 10_000
DEFAULT_PROFILE = "~/.april/browser/profile"
DEFAULT_SLOW_MO = 150
VIEWPORT = {"width": 1200, "height": 780}
KEYS = {
    "Enter": (13, "Enter", "\r"),
    "Tab": (9, "Tab", None),
    "Escape": (27, "Escape", None),
    "Backspace": (8, "Backspace", None),
    "Delete": (46, "Delete", None),
    "ArrowUp": (38, "ArrowUp", None),
    "ArrowDown": (40, "ArrowDown", None),
    "ArrowLeft": (37, "ArrowLeft", None),
    "ArrowRight": (39, "ArrowRight", None),
    "Home": (36, "Home", None),
    "End": (35, "End", None),
    "PageUp": (33, "PageUp", None),
    "PageDown": (34, "PageDown", None),
}


class BrowserTool:
    name = "browser"

    def __init__(
        self,
        workspace: str | Path | None = None,
        enabled: bool | None = None,
        *,
        profile: str | None = None,
        headless: bool | None = None,
        slow_mo: int | None = None,
        channel: str | None = None,
    ):
        self.workspace = Path(workspace or ".").resolve()
        self._enabled = _available() if enabled is None else enabled
        self.profile = str(
            Path(profile or os.getenv("APRIL_BROWSER_PROFILE") or DEFAULT_PROFILE).expanduser()
        )
        env_headless = os.getenv("APRIL_BROWSER_HEADLESS", "1")
        self.headless = (
            env_headless.strip().lower() not in ("0", "false", "no", "off")
            if headless is None
            else headless
        )
        self.slow_mo = (
            _int(os.getenv("APRIL_BROWSER_SLOWMO"), DEFAULT_SLOW_MO)
            if slow_mo is None
            else slow_mo
        )
        self.channel = (
            channel if channel is not None else os.getenv("APRIL_BROWSER_CHANNEL", "")
        ).strip()
        self._playwright = None
        self._context = None
        self._page = None
        self._cdp = None
        self._last_dialog = ""
        self._last_action = ""
        self._frame = b""
        self._frame_id = 0
        self._queue: queue.Queue = queue.Queue()
        self._worker = None
        self._worker_lock = threading.Lock()
        if self._enabled:
            atexit.register(self.close)

    @property
    def enabled(self) -> bool:
        return self._enabled

    def schemas(self) -> list[ToolSchema]:
        if not self._enabled:
            return []
        return [
            ToolSchema(
                name="browser_open",
                description=(
                    "Open an http(s) URL in APRIL's browser and show it in the "
                    "viewer window."
                ),
                parameters={
                    "type": "object",
                    "properties": {"url": {"type": "string"}},
                    "required": ["url"],
                },
            ),
            ToolSchema(
                name="browser_snapshot",
                description=(
                    "Return the current page's title, URL and visible text, plus "
                    "any JavaScript dialog raised since the last snapshot."
                ),
                parameters={"type": "object", "properties": {}},
            ),
            ToolSchema(
                name="browser_click",
                description=(
                    "Click the first element matching a CSS selector. The target "
                    "is outlined briefly in the viewer."
                ),
                parameters={
                    "type": "object",
                    "properties": {"selector": {"type": "string"}},
                    "required": ["selector"],
                },
            ),
            ToolSchema(
                name="browser_type",
                description=(
                    "Clear an input and type into it visibly, one character at a "
                    "time, after outlining the field."
                ),
                parameters={
                    "type": "object",
                    "properties": {
                        "selector": {"type": "string"},
                        "text": {"type": "string"},
                    },
                    "required": ["selector", "text"],
                },
            ),
            ToolSchema(
                name="browser_eval",
                description=(
                    "Run JavaScript in the current page and return its value as "
                    "JSON. This has the page's own authority, not the host's."
                ),
                parameters={
                    "type": "object",
                    "properties": {"script": {"type": "string"}},
                    "required": ["script"],
                },
            ),
            ToolSchema(
                name="browser_screenshot",
                description="Save a PNG screenshot inside the workspace.",
                parameters={
                    "type": "object",
                    "properties": {"path": {"type": "string"}},
                    "required": ["path"],
                },
            ),
            ToolSchema(
                name="browser_close",
                description="Close the browser and stop the screencast.",
                parameters={"type": "object", "properties": {}},
            ),
        ]

    # -- tool seam (runs on the owner thread) ------------------------------

    def dispatch(self, name: str, args: dict) -> ToolResult | None:
        if not self._enabled or not name.startswith("browser_"):
            return None
        try:
            return self._run(self._handle, name, args)
        except Exception as exc:
            return ToolResult(False, f"Error: {exc}")

    def _handle(self, name: str, args: dict) -> ToolResult:
        if name == "browser_close":
            self._close_on_worker()
            return ToolResult(True, "browser closed")
        page = self._ensure_on_worker()
        if name == "browser_open":
            return self._open_on_worker(page, args)
        if name == "browser_snapshot":
            return self._snapshot(page)
        if name == "browser_click":
            selector = str(args.get("selector") or "")
            if not selector:
                return ToolResult(False, "Error: selector is required")
            self._spotlight(page, selector)
            page.click(selector, no_wait_after=True)
            self._last_action = f"clicked {selector}"
            return ToolResult(True, f"clicked {selector}")
        if name == "browser_type":
            selector = str(args.get("selector") or "")
            if not selector:
                return ToolResult(False, "Error: selector is required")
            self._spotlight(page, selector)
            field = page.locator(selector).first
            field.fill("")
            field.press_sequentially(str(args.get("text") or ""), delay=40)
            self._last_action = f"typed into {selector}"
            return ToolResult(True, f"typed into {selector}")
        if name == "browser_eval":
            return self._eval(page, args)
        if name == "browser_screenshot":
            return self._screenshot(page, args)
        return ToolResult(False, f"Error: unknown tool {name!r}")

    def _open_on_worker(self, page, args: dict) -> ToolResult:
        url = str(args.get("url") or "").strip()
        parsed = urlparse(url)
        if parsed.scheme not in ("http", "https") or not parsed.netloc:
            return ToolResult(False, "Error: only http(s) URLs are supported")
        page.goto(url, wait_until="domcontentloaded")
        try:
            page.bring_to_front()
        except Exception:
            pass
        self._start_screencast()
        self._last_action = f"opened {url}"
        return ToolResult(True, f"{page.title()}\n{page.url}")

    def _snapshot(self, page) -> ToolResult:
        dialog = self._last_dialog
        self._last_dialog = ""
        prefix = f"[dialog {dialog}]\n" if dialog else ""
        text = page.inner_text("body")[:SNAPSHOT_CHARS]
        return ToolResult(True, f"{prefix}{page.title()}\n{page.url}\n\n{text}")

    def _eval(self, page, args: dict) -> ToolResult:
        script = str(args.get("script") or "")
        if not script.strip():
            return ToolResult(False, "Error: script is required")
        value = page.evaluate(script)
        if isinstance(value, (dict, list, int, float, bool)) or value is None:
            text = json.dumps(value, ensure_ascii=False, default=str)
        else:
            text = str(value)
        return ToolResult(True, text[:EVAL_CHARS])

    def _spotlight(self, page, selector: str) -> None:
        """Outline the target for a beat; a failure never blocks the action."""
        try:
            page.eval_on_selector(
                selector,
                """el => {
                    el.scrollIntoView({block: 'center', inline: 'center'});
                    const r = el.getBoundingClientRect();
                    const box = document.createElement('div');
                    box.id = '__april_spot';
                    box.style.cssText =
                        'position:fixed;pointer-events:none;z-index:2147483647;' +
                        `left:${r.left - 3}px;top:${r.top - 3}px;` +
                        `width:${r.width + 6}px;height:${r.height + 6}px;` +
                        'border:3px solid #ff3b30;border-radius:4px;' +
                        'box-shadow:0 0 0 2px rgba(255,255,255,.55);';
                    (document.body || document.documentElement).appendChild(box);
                }""",
            )
            page.wait_for_timeout(250)
        except Exception:
            pass
        try:
            page.evaluate("document.getElementById('__april_spot')?.remove()")
        except Exception:
            pass

    def _screenshot(self, page, args: dict) -> ToolResult:
        rel = str(args.get("path") or "runs/browser.png")
        try:
            target = resolve_in(self.workspace, rel)
            target.parent.mkdir(parents=True, exist_ok=True)
            page.screenshot(path=str(target))
        except (OSError, ValueError) as exc:
            return ToolResult(False, f"Error: {exc}")
        self._last_action = f"saved {target.relative_to(self.workspace)}"
        return ToolResult(True, f"saved {target.relative_to(self.workspace)}")

    # -- viewer seam (also runs on the owner thread) -----------------------

    def status(self) -> dict:
        if not self._enabled:
            return _closed_status("")
        try:
            return self._run(self._status_on_worker, timeout=5)
        except Exception as exc:
            return _closed_status(str(exc))

    def frame(self) -> tuple[int, bytes]:
        return self._frame_id, self._frame

    def prewarm(self) -> dict:
        return self._run(self._prewarm_on_worker)

    def navigate(self, url: str) -> dict:
        return self._run(self._navigate_on_worker, url)

    def back(self) -> dict:
        return self._run(self._back_on_worker)

    def reload(self) -> dict:
        return self._run(self._reload_on_worker)

    def input(self, payload: dict) -> dict:
        return self._run(self._input_on_worker, payload)

    def _status_on_worker(self) -> dict:
        page = self._page
        open_page = page is not None and not page.is_closed()
        return {
            "available": True,
            "open": open_page,
            "url": page.url if open_page else "",
            "title": page.title() if open_page else "",
            "width": VIEWPORT["width"],
            "height": VIEWPORT["height"],
            "last_action": self._last_action,
        }

    def _navigate_on_worker(self, url: str) -> dict:
        url = str(url or "").strip()
        parsed = urlparse(url)
        if parsed.scheme not in ("http", "https") or not parsed.netloc:
            raise ValueError("only http(s) URLs are supported")
        page = self._ensure_on_worker()
        page.goto(url, wait_until="domcontentloaded")
        self._start_screencast()
        self._last_action = f"opened {url}"
        return self._status_on_worker()

    def _prewarm_on_worker(self) -> dict:
        self._ensure_on_worker()
        return self._status_on_worker()

    def _back_on_worker(self) -> dict:
        page = self._ensure_on_worker()
        page.go_back(wait_until="domcontentloaded")
        self._start_screencast()
        self._last_action = "went back"
        return self._status_on_worker()

    def _reload_on_worker(self) -> dict:
        page = self._ensure_on_worker()
        page.reload(wait_until="domcontentloaded")
        self._start_screencast()
        self._last_action = "reloaded"
        return self._status_on_worker()

    def _input_on_worker(self, payload: dict) -> dict:
        self._ensure_on_worker()
        cdp = self._ensure_cdp()
        kind = str(payload.get("type") or "")
        if kind == "mouse":
            event = str(payload.get("event") or "click")
            x = _coord(payload.get("x"), VIEWPORT["width"])
            y = _coord(payload.get("y"), VIEWPORT["height"])
            button = str(payload.get("button") or "left")
            if event == "move":
                cdp.send(
                    "Input.dispatchMouseEvent",
                    {"type": "mouseMoved", "x": x, "y": y},
                )
                self._last_action = "moved the pointer"
            elif event == "wheel":
                cdp.send(
                    "Input.dispatchMouseEvent",
                    {
                        "type": "mouseWheel",
                        "x": x,
                        "y": y,
                        "deltaX": 0.0,
                        "deltaY": float(payload.get("deltaY") or 0.0),
                    },
                )
                self._last_action = "scrolled"
            else:
                cdp.send(
                    "Input.dispatchMouseEvent",
                    {
                        "type": "mousePressed",
                        "x": x,
                        "y": y,
                        "button": button,
                        "clickCount": 1,
                    },
                )
                cdp.send(
                    "Input.dispatchMouseEvent",
                    {
                        "type": "mouseReleased",
                        "x": x,
                        "y": y,
                        "button": button,
                        "clickCount": 1,
                    },
                )
                self._last_action = f"clicked at {int(x)},{int(y)}"
            return {"ok": True}
        if kind == "text":
            cdp.send("Input.insertText", {"text": str(payload.get("text") or "")})
            self._last_action = "typed text"
            return {"ok": True}
        if kind == "key":
            return self._key_on_worker(cdp, str(payload.get("key") or ""))
        raise ValueError(f"unknown input type {kind!r}")

    def _key_on_worker(self, cdp, key: str) -> dict:
        code, name, text = KEYS.get(key, (None, "", None))
        if code is None:
            raise ValueError(f"unsupported key {key!r}")
        base = {
            "key": name,
            "code": name,
            "windowsVirtualKeyCode": code,
            "nativeVirtualKeyCode": code,
        }
        down = {"type": "keyDown", **base}
        if text:
            down["text"] = text
        cdp.send("Input.dispatchKeyEvent", down)
        cdp.send("Input.dispatchKeyEvent", {"type": "keyUp", **base})
        self._last_action = f"pressed {name}"
        return {"ok": True}

    # -- Playwright owner thread ------------------------------------------

    def _run(self, fn, *args, timeout: float = 60.0):
        self._ensure_worker()
        done = threading.Event()
        box: dict = {}
        self._queue.put((fn, args, done, box))
        if not done.wait(timeout):
            raise TimeoutError("the browser did not answer in time")
        if "error" in box:
            raise box["error"]
        return box.get("value")

    def _ensure_worker(self) -> None:
        with self._worker_lock:
            if self._worker is None or not self._worker.is_alive():
                self._worker = threading.Thread(
                    target=self._work, name="april-browser", daemon=True
                )
                self._worker.start()

    def _work(self) -> None:
        while True:
            try:
                fn, args, done, box = self._queue.get_nowait()
            except queue.Empty:
                self._pump()
                continue
            try:
                box["value"] = fn(*args)
            except BaseException as exc:
                box["error"] = exc
            finally:
                done.set()

    def _pump(self) -> None:
        """Let Playwright deliver screencast frames between jobs."""
        page = self._page
        if page is None:
            time.sleep(0.02)
            return
        try:
            if not page.is_closed():
                page.wait_for_timeout(16)
        except Exception:
            pass

    def _launch_options(self) -> dict:
        options = {
            "user_data_dir": self.profile,
            "headless": self.headless,
            "slow_mo": self.slow_mo,
            "viewport": dict(VIEWPORT),
            "accept_downloads": True,
        }
        if self.channel:
            options["channel"] = self.channel
        return options

    def _ensure_on_worker(self):
        if self._context is not None:
            if self._page is not None and not self._page.is_closed():
                return self._page
            self._close_on_worker()
        from playwright.sync_api import sync_playwright

        Path(self.profile).mkdir(parents=True, exist_ok=True)
        self._playwright = sync_playwright().start()
        try:
            self._context = self._playwright.chromium.launch_persistent_context(
                **self._launch_options()
            )
        except Exception:
            self._close_on_worker()
            raise
        self._page = (
            self._context.pages[0] if self._context.pages else self._context.new_page()
        )
        self._page.set_default_timeout(15_000)
        self._page.on("dialog", self._on_dialog)
        self._start_screencast()
        return self._page

    def _ensure_cdp(self):
        if self._cdp is None and self._context is not None:
            self._cdp = self._context.new_cdp_session(self._page)
            self._cdp.on("Page.screencastFrame", self._on_frame)
        return self._cdp

    def _start_screencast(self) -> None:
        cdp = self._ensure_cdp()
        if cdp is None:
            return
        try:
            cdp.send(
                "Page.startScreencast",
                {
                    "format": "jpeg",
                    "quality": 60,
                    "maxWidth": VIEWPORT["width"],
                    "maxHeight": VIEWPORT["height"],
                    "everyNthFrame": 1,
                },
            )
        except Exception:
            pass

    def _on_frame(self, params: dict) -> None:
        try:
            data = base64.b64decode(params.get("data") or "")
            if data:
                self._frame = data
                self._frame_id += 1
        except Exception:
            return
        cdp = self._cdp
        if cdp is not None:
            try:
                cdp.send(
                    "Page.screencastFrameAck",
                    {"sessionId": params.get("sessionId")},
                )
            except Exception:
                pass

    def close(self) -> None:
        worker = self._worker
        if worker is None or not worker.is_alive():
            return
        if threading.current_thread() is worker:
            self._close_on_worker()
            return
        try:
            self._run(self._close_on_worker, timeout=5)
        except Exception:
            pass

    def _close_on_worker(self) -> None:
        self._frame = b""
        self._cdp = None
        for closer in (self._context, self._playwright):
            try:
                if closer is not None:
                    closer.close() if closer is self._context else closer.stop()
            except Exception:
                pass
        self._page = self._context = self._playwright = None

    def _on_dialog(self, dialog) -> None:
        self._last_dialog = f"{dialog.type}: {dialog.message}"
        try:
            dialog.accept()
        except Exception:
            pass


def _closed_status(error: str) -> dict:
    return {
        "available": False,
        "open": False,
        "url": "",
        "title": "",
        "width": VIEWPORT["width"],
        "height": VIEWPORT["height"],
        "last_action": "",
        "error": error,
    }


def _coord(value, size: int) -> float:
    try:
        number = float(value)
    except (TypeError, ValueError):
        number = 0.0
    return max(0.0, min(float(size), number))


def _int(value, default: int) -> int:
    try:
        return max(0, int(value))
    except (TypeError, ValueError):
        return default


def _flag(value) -> bool:
    return str(value or "").strip().lower() in ("1", "true", "yes", "on")


def _available() -> bool:
    try:
        import playwright.sync_api  # noqa: F401
    except ImportError:
        return False
    return True
