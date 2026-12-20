"""Image generation tool: one prompt in, one saved file out."""

from __future__ import annotations

import time
import uuid
from pathlib import Path

from ..base import ToolResult, ToolSchema
from .files import resolve_in


class ImageTool:
    name = "generate_image"

    def __init__(self, images=None, workspace: str | Path | None = None):
        self.images = images
        self.workspace = Path(workspace or ".").resolve()

    @property
    def enabled(self) -> bool:
        return self.images is not None

    def schema(self) -> ToolSchema:
        return ToolSchema(
            name=self.name,
            description=(
                "Generate one image from a prompt and save it in the workspace. "
                "Returns the saved path."
            ),
            parameters={
                "type": "object",
                "properties": {
                    "prompt": {"type": "string"},
                    "path": {
                        "type": "string",
                        "description": "Optional workspace-relative output path.",
                    },
                    "size": {"type": "string", "default": "1024x1024"},
                },
                "required": ["prompt"],
            },
        )

    def dispatch(self, args: dict) -> ToolResult:
        prompt = str(args.get("prompt") or "").strip()
        if not prompt:
            return ToolResult(False, "Error: prompt is required")
        if self.images is None:
            return ToolResult(False, "Error: no image model configured")
        size = str(args.get("size") or "1024x1024")
        try:
            data = self.images.generate(prompt, size=size)
        except Exception as exc:
            return ToolResult(False, f"Error: {exc}")
        rel = str(
            args.get("path")
            or f"runs/images/{time.strftime('%Y%m%d-%H%M%S')}-{uuid.uuid4().hex[:6]}.png"
        )
        try:
            target = resolve_in(self.workspace, rel)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        except (OSError, ValueError) as exc:
            return ToolResult(False, f"Error: {exc}")
        return ToolResult(
            True,
            f"saved {target.relative_to(self.workspace)} ({len(data)} bytes)",
        )
