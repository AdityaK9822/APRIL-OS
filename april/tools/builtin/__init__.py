"""Built-in tools: shell + workspace files + web + body + code mode, one source.

A new tool module dropped into this package is discovered on the next
``schemas()``/``dispatch()`` — no restart. The convention is one function:

    def build(workspace): return SomeTool(workspace)   # .schemas() + .dispatch()

Modules already imported (everything wired below) are left alone.
"""

from __future__ import annotations

import importlib.util
import sys
from pathlib import Path

from ..base import ToolResult, ToolSchema
from .body import BodyTool
from .browser import BrowserTool
from .code_mode import CodeModeTool
from .files import FilesTool
from .images import ImageTool
from .shell import ShellTool
from .web import WebSearchTool, WebTool


class BuiltinSource:
    name = "builtin"

    def __init__(
        self,
        workspace: str | Path | None = None,
        devices=None,
        images=None,
        pkg: str | Path | None = None,
    ):
        self.workspace = Path(workspace or ".").resolve()
        self.shell = ShellTool()
        self.files = FilesTool(workspace)
        self.web = WebTool()
        self.search = WebSearchTool()
        self.code = CodeModeTool(workspace)
        self.images = ImageTool(images, workspace)
        self.browser = BrowserTool(workspace)
        self.body = BodyTool(devices) if devices is not None else None
        self.pkg = Path(pkg) if pkg is not None else Path(__file__).resolve().parent
        self._stamp: int | None = None
        self._auto: dict[str, object] = {}
        self._refresh()

    def bind(self, dispatch) -> None:
        self.code.bind(dispatch)

    def _refresh(self) -> None:
        """Load tool modules added to the package since the last scan."""
        try:
            stamp = self.pkg.stat().st_mtime_ns
        except OSError:
            return
        if stamp == self._stamp:
            return
        self._stamp = stamp
        for path in sorted(self.pkg.glob("*.py")):
            module_name = f"{__name__}.{path.stem}"
            if path.stem == "__init__" or module_name in sys.modules:
                continue
            try:
                spec = importlib.util.spec_from_file_location(module_name, path)
                module = importlib.util.module_from_spec(spec)
                sys.modules[module_name] = module
                spec.loader.exec_module(module)
                build = getattr(module, "build", None)
                tool = build(self.workspace) if callable(build) else None
            except Exception as exc:  # a broken file must not take the agent down
                sys.modules.pop(module_name, None)
                print(f"april: built-in tool {path.name} not loaded: {exc}", file=sys.stderr)
                continue
            if tool is not None:
                self._auto[path.stem] = tool
        for stem in [stem for stem in self._auto if not (self.pkg / f"{stem}.py").is_file()]:
            del self._auto[stem]

    def schemas(self) -> list[ToolSchema]:
        self._refresh()
        schemas = [
            self.shell.schema(),
            *self.files.schemas(),
            self.web.schema(),
            self.code.schema(),
        ]
        if self.search.enabled:
            schemas.append(self.search.schema())
        if self.images.enabled:
            schemas.append(self.images.schema())
        schemas.extend(self.browser.schemas())
        if self.body is not None:
            schemas.extend(self.body.schemas())
        for tool in self._auto.values():
            if getattr(tool, "enabled", True):
                schemas.extend(tool.schemas())
        return schemas

    def dispatch(self, name: str, args: dict) -> ToolResult | None:
        self._refresh()
        if name == self.shell.name:
            return self.shell.dispatch(args)
        if name == self.web.name:
            return self.web.dispatch(args)
        if name == self.code.name:
            return self.code.dispatch(args)
        if self.search.enabled and name == self.search.name:
            return self.search.dispatch(args)
        if self.images.enabled and name == self.images.name:
            return self.images.dispatch(args)
        if self.browser.enabled:
            result = self.browser.dispatch(name, args)
            if result is not None:
                return result
        if self.body is not None:
            result = self.body.dispatch(name, args)
            if result is not None:
                return result
        for tool in self._auto.values():
            if not getattr(tool, "enabled", True):
                continue
            result = tool.dispatch(name, args)
            if result is not None:
                return result
        return self.files.dispatch(name, args)

    def context(self) -> str:
        return ""
