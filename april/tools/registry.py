"""The Toolset: the one tool seam the runtime sees."""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any

from .base import HookDecision, HookEvent, ToolResult, ToolSchema, ToolSource


def default_tool_state_path() -> Path:
    root = os.getenv("APRIL_ADE_ROOT", "").strip()
    return (Path(root) if root else Path(".ade")) / "tools.json"


class Toolset:
    def __init__(self, sources: list[ToolSource], hooks: Any = None, state_path=None):
        self.sources = list(sources)
        self.hooks = hooks
        self.state_path = Path(state_path) if state_path else None
        self.disabled = self._load_disabled()
        for source in self.sources:
            bind = getattr(source, "bind", None)
            if callable(bind):
                bind(self.dispatch)

    def schemas(self) -> list[ToolSchema]:
        return self._schemas(include_disabled=False)

    def all_schemas(self) -> list[ToolSchema]:
        return self._schemas(include_disabled=True)

    def _schemas(self, *, include_disabled: bool) -> list[ToolSchema]:
        seen: dict[str, ToolSchema] = {}
        for source in self.sources:
            for schema in source.schemas():
                if not include_disabled and schema.name in self.disabled:
                    continue
                seen.setdefault(schema.name, schema)
        return list(seen.values())

    def to_openai(self) -> list[dict]:
        return [schema.to_openai() for schema in self.schemas()]

    def is_enabled(self, name: str) -> bool:
        return str(name or "").strip() not in self.disabled

    def set_enabled(self, name: str, enabled: bool) -> None:
        clean = str(name or "").strip()
        if enabled:
            self.disabled.discard(clean)
        else:
            self.disabled.add(clean)
        if self.state_path is None:
            return
        self.state_path.parent.mkdir(parents=True, exist_ok=True)
        self.state_path.write_text(
            json.dumps({"disabled": sorted(self.disabled)}, indent=2) + "\n",
            encoding="utf-8",
        )

    def _load_disabled(self) -> set[str]:
        if self.state_path is None:
            return set()
        try:
            payload = json.loads(self.state_path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return set()
        rows = payload.get("disabled") if isinstance(payload, dict) else None
        return {str(row).strip() for row in rows or [] if str(row).strip()}

    def context(self) -> str:
        parts = [source.context() for source in self.sources]
        return "\n\n".join(part for part in parts if part)

    def dispatch(self, name: str, args: dict | None = None) -> ToolResult:
        args = dict(args or {})
        if name in self.disabled:
            return ToolResult(False, f"Error: tool {name!r} is disabled.")
        if self.hooks is not None:
            decision = self.hooks.fire(
                HookEvent.PRE_TOOL_USE, {"tool_name": name, "tool_input": args}
            )
            if not decision.allow:
                return ToolResult(False, f"Blocked by hook: {decision.reason}")

        result: ToolResult | None = None
        for source in self.sources:
            result = source.dispatch(name, args)
            if result is not None:
                break
        if result is None:
            result = ToolResult(False, f"Error: unknown tool {name!r}")

        if self.hooks is not None:
            event = (
                HookEvent.POST_TOOL_USE
                if result.ok
                else HookEvent.POST_TOOL_USE_FAILURE
            )
            self.hooks.fire(event, {"tool_name": name, "tool_result": result.content})
        return result

    def fire_hook(self, event: HookEvent | str, payload: dict | None = None) -> HookDecision:
        if self.hooks is None:
            return HookDecision()
        return self.hooks.fire(event, payload or {})
