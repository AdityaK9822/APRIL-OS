"""Ask the user a question; any frontend can answer it out of band."""

from __future__ import annotations

import os
import threading
import uuid

from .base import ToolResult, ToolSchema


class QuestionSource:
    name = "questions"

    def __init__(self, events=None, timeout: float = 300.0):
        self.events = events
        self.timeout = _timeout(timeout)
        self._lock = threading.Lock()
        self._gates: dict[str, threading.Event] = {}
        self._asks: dict[str, dict] = {}
        self._answers: dict[str, str] = {}

    def schemas(self) -> list[ToolSchema]:
        return [
            ToolSchema(
                name="question",
                description=(
                    "Ask the user to choose or answer. Blocks until a frontend "
                    "answers, then returns the answer."
                ),
                parameters={
                    "type": "object",
                    "properties": {
                        "header": {
                            "type": "string",
                            "description": "Short label for the ask.",
                        },
                        "question": {"type": "string"},
                        "options": {
                            "type": "array",
                            "items": {
                                "type": "object",
                                "properties": {
                                    "label": {"type": "string"},
                                    "description": {"type": "string"},
                                },
                                "required": ["label"],
                            },
                        },
                        "multiple": {"type": "boolean", "default": False},
                    },
                    "required": ["question"],
                },
            )
        ]

    def dispatch(self, name: str, args: dict) -> ToolResult | None:
        if name != "question":
            return None
        prompt = str(args.get("question") or "").strip()
        if not prompt:
            return ToolResult(False, "Error: question is required")
        request_id = uuid.uuid4().hex[:8]
        gate = threading.Event()
        ask = {
            "id": request_id,
            "header": str(args.get("header") or "").strip(),
            "question": prompt,
            "options": [
                option
                for option in (args.get("options") or [])
                if isinstance(option, dict) and option.get("label")
            ],
            "multiple": _flag(args.get("multiple")),
        }
        with self._lock:
            self._gates[request_id] = gate
            self._asks[request_id] = ask
        if self.events is not None:
            self.events.emit("question.request", ask)
        try:
            if not gate.wait(self.timeout):
                return ToolResult(
                    False, f"Error: no answer after {self.timeout:g}s"
                )
            with self._lock:
                answer = self._answers.pop(request_id, "")
                return ToolResult(True, answer or "(no answer)")
        finally:
            with self._lock:
                self._gates.pop(request_id, None)
                self._asks.pop(request_id, None)

    def answer(self, request_id: str, text: str) -> bool:
        with self._lock:
            gate = self._gates.get(request_id)
            if gate is None:
                return False
            self._answers[request_id] = str(text)
        gate.set()
        return True

    def pending(self) -> list[dict]:
        with self._lock:
            return list(self._asks.values())


def _timeout(default: float) -> float:
    try:
        return max(0.05, float(os.getenv("APRIL_QUESTION_TIMEOUT") or default))
    except ValueError:
        return default


def _flag(value) -> bool:
    return value is True or str(value or "").strip().lower() in ("1", "true", "yes", "on")
