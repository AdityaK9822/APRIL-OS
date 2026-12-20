"""Workspace-scoped file tools. Paths that escape the workspace are refused."""

from __future__ import annotations

import re
from pathlib import Path

from ..base import ToolResult, ToolSchema

PAGE_BYTES = 50_000
MAX_LINES = 2_000
MAX_MATCH_FILE = 2_000_000
SKIP_DIRS = {".git", "node_modules", "__pycache__", "dist", "build", ".venv"}


def resolve_in(workspace: Path, rel: str) -> Path:
    """Resolve a workspace-relative path; refusing anything outside it."""
    if not rel.strip():
        raise ValueError("path is required")
    path = (workspace / rel).resolve()
    if workspace != path and workspace not in path.parents:
        raise ValueError(f"path escapes the workspace: {rel}")
    return path


class FilesTool:
    def __init__(self, workspace: str | Path | None = None):
        self.workspace = Path(workspace or ".").resolve()

    def schemas(self) -> list[ToolSchema]:
        return [
            ToolSchema(
                name="read_file",
                description=(
                    "Read a text file inside the workspace, one page at a time "
                    "(offset is the 1-based line to start at). Binary files are refused."
                ),
                parameters={
                    "type": "object",
                    "properties": {
                        "path": {"type": "string"},
                        "offset": {"type": "integer", "default": 1},
                        "limit": {"type": "integer", "default": MAX_LINES},
                    },
                    "required": ["path"],
                },
            ),
            ToolSchema(
                name="write_file",
                description="Write a text file inside the workspace.",
                parameters={
                    "type": "object",
                    "properties": {
                        "path": {"type": "string"},
                        "content": {"type": "string"},
                    },
                    "required": ["path", "content"],
                },
            ),
            ToolSchema(
                name="list_dir",
                description="List entries of a directory inside the workspace.",
                parameters={
                    "type": "object",
                    "properties": {"path": {"type": "string"}},
                    "required": ["path"],
                },
            ),
            ToolSchema(
                name="edit",
                description=(
                    "Replace exact text in one file. old_string must match exactly "
                    "once; pass replace_all to replace every occurrence."
                ),
                parameters={
                    "type": "object",
                    "properties": {
                        "path": {"type": "string"},
                        "old_string": {"type": "string"},
                        "new_string": {"type": "string"},
                        "replace_all": {"type": "boolean", "default": False},
                    },
                    "required": ["path", "old_string", "new_string"],
                },
            ),
            ToolSchema(
                name="glob",
                description=(
                    "Find files by pattern, e.g. **/*.py. Paths are relative to the "
                    "workspace; hidden entries are skipped unless hidden is true."
                ),
                parameters={
                    "type": "object",
                    "properties": {
                        "pattern": {"type": "string"},
                        "path": {"type": "string", "default": "."},
                        "hidden": {"type": "boolean", "default": False},
                        "limit": {"type": "integer", "default": 100},
                    },
                    "required": ["pattern"],
                },
            ),
            ToolSchema(
                name="grep",
                description=(
                    "Search file contents under the workspace and return path:line "
                    "previews. pattern is a regular expression unless literal is true."
                ),
                parameters={
                    "type": "object",
                    "properties": {
                        "pattern": {"type": "string"},
                        "path": {"type": "string", "default": "."},
                        "include": {"type": "string"},
                        "literal": {"type": "boolean", "default": False},
                        "case_sensitive": {"type": "boolean", "default": True},
                        "limit": {"type": "integer", "default": 100},
                    },
                    "required": ["pattern"],
                },
            ),
        ]

    def dispatch(self, name: str, args: dict) -> ToolResult | None:
        if name == "glob":
            return self._glob(args)
        if name == "grep":
            return self._grep(args)
        if name not in {"read_file", "write_file", "list_dir", "edit"}:
            return None
        try:
            path = self._resolve(str(args.get("path") or ""))
            if name == "read_file":
                return self._read(path, args)
            if name == "write_file":
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(str(args.get("content") or ""), encoding="utf-8")
                return ToolResult(True, f"wrote {path.relative_to(self.workspace)}")
            if name == "edit":
                return self._edit(path, args)
            entries = sorted(p.name + ("/" if p.is_dir() else "") for p in path.iterdir())
            return ToolResult(True, "\n".join(entries))
        except (OSError, UnicodeDecodeError, ValueError) as exc:
            return ToolResult(False, f"Error: {exc}")

    def _read(self, path: Path, args: dict) -> ToolResult:
        data = path.read_bytes()
        if b"\x00" in data[:8192]:
            return ToolResult(
                False, f"Error: binary file: {path.relative_to(self.workspace)}"
            )
        lines = data.decode("utf-8", errors="replace").splitlines()
        start = max(1, _int(args.get("offset"), 1)) - 1
        limit = max(1, _int(args.get("limit"), MAX_LINES))
        body = "\n".join(lines[start : start + limit])
        if len(body) > PAGE_BYTES:
            body = body[:PAGE_BYTES] + "\n… truncated"
        return ToolResult(True, body)

    def _edit(self, path: Path, args: dict) -> ToolResult:
        old = str(args.get("old_string") or "")
        if not old:
            return ToolResult(False, "Error: old_string is required")
        new = str(args.get("new_string") or "")
        if old == new:
            return ToolResult(False, "Error: old_string and new_string are identical")
        text = path.read_text(encoding="utf-8")
        count = text.count(old)
        if count == 0:
            return ToolResult(
                False, f"Error: old_string not found in {path.relative_to(self.workspace)}"
            )
        replace_all = _flag(args.get("replace_all"))
        if count > 1 and not replace_all:
            return ToolResult(
                False,
                f"Error: old_string matches {count} times; add context or pass replace_all",
            )
        updated = text.replace(old, new) if replace_all else text.replace(old, new, 1)
        path.write_text(updated, encoding="utf-8")
        return ToolResult(
            True,
            f"edited {path.relative_to(self.workspace)} "
            f"({count if replace_all else 1} replacement(s))",
        )

    def _glob(self, args: dict) -> ToolResult:
        pattern = str(args.get("pattern") or "").strip()
        if not pattern:
            return ToolResult(False, "Error: pattern is required")
        try:
            root = self._resolve(str(args.get("path") or "."))
            hidden = _flag(args.get("hidden"))
            limit = max(1, _int(args.get("limit"), 100))
            found = []
            for path in root.glob(pattern):
                path = path.resolve()
                if path != self.workspace and self.workspace not in path.parents:
                    continue
                rel = path.relative_to(self.workspace)
                if not hidden and any(part.startswith(".") for part in rel.parts):
                    continue
                found.append(str(rel) + ("/" if path.is_dir() else ""))
        except (OSError, ValueError, RuntimeError) as exc:
            return ToolResult(False, f"Error: {exc}")
        found = sorted(set(found))
        if not found:
            return ToolResult(True, "no matches")
        shown = found[:limit]
        if len(found) > limit:
            shown.append(f"… {len(found) - limit} more")
        return ToolResult(True, "\n".join(shown))

    def _grep(self, args: dict) -> ToolResult:
        needle = str(args.get("pattern") or "")
        if not needle:
            return ToolResult(False, "Error: pattern is required")
        try:
            root = self._resolve(str(args.get("path") or "."))
        except ValueError as exc:
            return ToolResult(False, f"Error: {exc}")
        flags = 0 if args.get("case_sensitive") is not False else re.IGNORECASE
        try:
            regex = re.compile(
                re.escape(needle) if _flag(args.get("literal")) else needle, flags
            )
        except re.error as exc:
            return ToolResult(False, f"Error: bad pattern: {exc}")
        include = str(args.get("include") or "")
        limit = max(1, _int(args.get("limit"), 100))
        hits: list[str] = []
        for path in self._walk(root):
            if include and not path.match(include):
                continue
            try:
                if path.stat().st_size > MAX_MATCH_FILE:
                    continue
                data = path.read_bytes()
            except OSError:
                continue
            if b"\x00" in data[:8192]:
                continue
            text = data.decode("utf-8", errors="replace")
            for number, line in enumerate(text.splitlines(), 1):
                if not regex.search(line):
                    continue
                rel = path.relative_to(self.workspace)
                hits.append(f"{rel}:{number}: {line.strip()[:300]}")
                if len(hits) >= limit:
                    return ToolResult(
                        True, "\n".join(hits) + f"\n… stopped at {limit} matches"
                    )
        return ToolResult(True, "\n".join(hits) if hits else "no matches")

    def _walk(self, root: Path):
        if root.is_file():
            yield root
            return
        for path in sorted(root.rglob("*")):
            if path.is_symlink() or not path.is_file():
                continue
            if any(part in SKIP_DIRS for part in path.relative_to(self.workspace).parts):
                continue
            yield path

    def _resolve(self, rel: str) -> Path:
        return resolve_in(self.workspace, rel)


def _int(value, default: int) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def _flag(value) -> bool:
    return value is True or str(value or "").strip().lower() in ("1", "true", "yes", "on")
