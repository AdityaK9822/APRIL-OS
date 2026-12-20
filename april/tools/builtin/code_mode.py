"""Code Mode: Python that calls the tool catalog over a JSON bridge.

The child is a separate process. Its stdout is the protocol, so the user's
``print`` output is captured inside the child and returned as data.

shortcut: ``select`` on the pipes is POSIX-only; Windows would need a reader
thread.
"""

from __future__ import annotations

import json
import select
import subprocess
import sys
import time
from pathlib import Path
from typing import Callable

from ..base import ToolResult, ToolSchema

MAX_OUTPUT = 50_000

_RUNNER = '''\
import contextlib, io, json, sys, traceback


def call(name, **kwargs):
    sys.__stdout__.write(json.dumps({"call": name, "args": kwargs}) + "\\n")
    sys.__stdout__.flush()
    line = sys.__stdin__.readline()
    if not line:
        raise RuntimeError("tool bridge closed")
    reply = json.loads(line)
    if not reply.get("ok"):
        raise RuntimeError(reply.get("content") or "tool failed")
    return reply.get("content") or ""


class _Tools:
    call = staticmethod(call)


tools = _Tools()
_out = io.StringIO()
_status = 0
try:
    with contextlib.redirect_stdout(_out):
        exec(compile(_CODE, "<execute>", "exec"), {"tools": tools, "__name__": "__main__"})
except Exception:
    sys.__stdout__.write(json.dumps({"error": traceback.format_exc(limit=3)}) + "\\n")
    _status = 1
else:
    sys.__stdout__.write(json.dumps({"stdout": _out.getvalue()}) + "\\n")
raise SystemExit(_status)
'''


class CodeModeTool:
    name = "execute"

    def __init__(
        self,
        workspace: str | Path | None = None,
        timeout: float = 30.0,
        max_output: int = MAX_OUTPUT,
    ):
        self.workspace = Path(workspace or ".").resolve()
        self.timeout = timeout
        self.max_output = max_output
        self._dispatch: Callable[[str, dict], ToolResult] | None = None

    def bind(self, dispatch: Callable[[str, dict], ToolResult]) -> None:
        self._dispatch = dispatch

    def schema(self) -> ToolSchema:
        return ToolSchema(
            name=self.name,
            description=(
                "Run Python in the workspace that can call tools as "
                "`tools.call('glob', pattern='**/*.py')`. Print what you want "
                "returned. Every tool except execute is available."
            ),
            parameters={
                "type": "object",
                "properties": {
                    "code": {"type": "string"},
                    "timeout": {"type": "integer", "default": 30},
                },
                "required": ["code"],
            },
        )

    def dispatch(self, args: dict) -> ToolResult:
        code = str(args.get("code") or "")
        if not code.strip():
            return ToolResult(False, "Error: code is required")
        if self._dispatch is None:
            return ToolResult(False, "Error: tool catalog is not bound")
        try:
            timeout = max(1.0, float(args.get("timeout") or self.timeout))
        except (TypeError, ValueError):
            timeout = self.timeout
        script = f"_CODE = {code!r}\n" + _RUNNER
        proc = subprocess.Popen(
            [sys.executable, "-c", script],
            cwd=self.workspace,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        out: list[str] = []
        deadline = time.monotonic() + timeout
        timed_out = False
        errored = False
        try:
            while True:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    timed_out = True
                    break
                ready, _, _ = select.select([proc.stdout], [], [], remaining)
                if not ready:
                    continue
                line = proc.stdout.readline()
                if not line:
                    break
                try:
                    message = json.loads(line.decode("utf-8", errors="replace"))
                except json.JSONDecodeError:
                    out.append(line.decode("utf-8", errors="replace"))
                    continue
                if "call" in message:
                    result = self._call(message)
                    proc.stdin.write(
                        (json.dumps({"ok": result.ok, "content": result.content}) + "\n").encode()
                    )
                    proc.stdin.flush()
                elif "stdout" in message:
                    out.append(str(message.get("stdout") or ""))
                elif "error" in message:
                    errored = True
                    out.append(str(message.get("error") or ""))
            if timed_out:
                proc.kill()
                detail = _cap("\n".join(part for part in out if part), self.max_output)
                return ToolResult(
                    False,
                    f"Error: execute timed out after {timeout:g}s"
                    + (f"\n{detail}" if detail else ""),
                )
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        finally:
            if proc.poll() is None:
                proc.kill()
            if proc.stdin is not None:
                proc.stdin.close()
        stderr = proc.stderr.read().decode("utf-8", errors="replace") if proc.stderr else ""
        if proc.stderr is not None:
            proc.stderr.close()
        text = _cap("\n".join(part for part in out if part), self.max_output)
        if proc.returncode != 0 and not text:
            return ToolResult(
                False, f"Error: exit {proc.returncode}\n{stderr.strip()[-2000:]}"
            )
        return ToolResult(not errored, text or "(no output)")

    def _call(self, message: dict) -> ToolResult:
        name = str(message.get("call") or "")
        args = message.get("args")
        if name == self.name:
            return ToolResult(False, "Error: execute cannot call itself")
        if not isinstance(args, dict):
            return ToolResult(False, "Error: tool args must be an object")
        return self._dispatch(name, args)


def _cap(text: str, limit: int) -> str:
    return text if len(text) <= limit else text[:limit] + "\n… truncated"
