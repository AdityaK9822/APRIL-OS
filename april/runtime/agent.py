"""The composer: the turn sequence and nothing else.

All mechanism lives behind the injected seams; this module only orders the
calls, applies the persona gate, and decides when to learn.
"""

from __future__ import annotations

import functools
import json
import re
import time
from datetime import datetime
from pathlib import Path
from typing import Any, AsyncIterator

from ..body.base import DeviceSource, Telemetry
from ..events import EventBus, session_scope
from ..learning.engine import Engine
from ..learning.intake import IntakeJudge, session_evidence
from ..learning.target import Trace, WorkflowDocTarget
from ..llm import ChatReply, ChatRequest, Model, ToolCall
from ..memory.base import MemoryInput, MemoryStore, Turn
from ..memory.extract import MemoryExtractor
from ..persona.profiles import Persona
from ..tools.base import HookEvent, ToolResult
from ..tools.registry import Toolset


def _workflow_doc_id(title: str) -> str:
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    slug = re.sub(r"[^a-z0-9]+", "-", (title or "data").lower()).strip("-")[:40]
    return f"workflow-{stamp}-{slug or 'data'}"


def _attributed(fn):
    """Run a turn inside its chat's event scope, so every emit it makes —
    status, tools, extraction, learning — carries that chat's id."""

    @functools.wraps(fn)
    def wrapper(self, user_input, *args, **kwargs):
        session_id = kwargs.get("session_id") or (args[0] if args else "default")
        with session_scope(session_id):
            return fn(self, user_input, *args, **kwargs)

    return wrapper


def _attributed_stream(fn):
    """The async-generator twin of ``_attributed``."""

    @functools.wraps(fn)
    async def wrapper(self, user_input, *args, **kwargs):
        session_id = kwargs.get("session_id") or (args[0] if args else "default")
        with session_scope(session_id):
            async for item in fn(self, user_input, *args, **kwargs):
                yield item

    return wrapper


class Runtime:
    def __init__(
        self,
        model: Model,
        model_name: str,
        memory: MemoryStore,
        persona: Persona,
        tools: Toolset,
        events: EventBus,
        devices: DeviceSource,
        engines: dict[str, Engine] | None = None,
        *,
        recall_k: int = 8,
        history_k: int = 20,
        learn_targets: tuple[str, ...] = (),
        max_turns: int = 8,
        extractor: MemoryExtractor | None = None,
        base_identity: str = "",
        pricing: dict | None = None,
        intake: IntakeJudge | None = None,
        passive: bool = False,
        lessons=None,
        workflows_root: str | Path = "runs/workflows",
    ):
        self.model = model
        self.model_name = model_name
        self.memory = memory
        self.persona = persona
        self.tools = tools
        self.events = events
        self.devices = devices
        self.engines = dict(engines or {})
        for name, engine in self.engines.items():
            try:
                engine.on_stage = self._stage_emitter(name)
            except Exception:
                pass
        self.recall_k = max(1, int(recall_k))
        self.history_k = max(1, int(history_k))
        self.learn_targets = tuple(learn_targets)
        self.learn_targets = tuple(learn_targets)
        self.max_turns = max(1, int(max_turns))
        self.extractor = extractor
        self.base_identity = str(base_identity or "").strip()
        # Selective learning: the intake gate + whether turns may learn without
        # an explicit user selection. Default off — learning is never silent.
        self.intake = intake
        self.passive = bool(passive)
        self.lessons = lessons
        self.workflows_root = Path(workflows_root)
        self.pricing = dict(pricing or {"input": 0.0, "output": 0.0})
        self.usage = {
            "prompt_tokens": 0,
            "completion_tokens": 0,
            "total_tokens": 0,
            "calls": 0,
            "estimated_cost_usd": 0.0,
        }

    def configure_model(
        self,
        model: Model,
        model_name: str,
        pricing: dict | None = None,
    ) -> None:
        """Swap the provider in place; sessions, the event bus and the library survive."""
        self.model = model
        self.model_name = model_name
        if pricing is not None:
            self.pricing = dict(pricing)
        for engine in self.engines.values():
            engine.model = model
            engine.model_name = model_name
            proposer = getattr(engine, "proposer", None)
            if proposer is not None:
                proposer.model = model
                proposer.model_name = model_name
        if self.extractor is not None:
            self.extractor.llm = model
            self.extractor.model = model_name
        # A shared intake judge rides the runtime model; a separately configured
        # one (`APRIL_JUDGE_*`) is never hot-swapped.
        if getattr(self.intake, "shared", False):
            self.intake.model = model
            self.intake.model_name = model_name

    def _streamed_reply(self, req: ChatRequest, step: dict | None = None) -> ChatReply:
        """One model step, streamed when the adapter can, so its thinking shows live.

        Falls back to ``complete`` for adapters with no sync stream (Ollama,
        reply-only test doubles): the turn is identical, only the live thinking is
        missing. Either way ``step`` receives the settled thinking for the trace.
        """
        stream = getattr(self.model, "stream_sync", None)
        if stream is None:
            started = time.monotonic()
            reply = self.model.complete(req)
            if step is not None and reply.reasoning:
                step["thinking"] = reply.reasoning[:4000]
                step["seconds"] = round(time.monotonic() - started, 1)
            return reply
        started = time.monotonic()
        text = reasoning = ""
        usage = finish = None
        calls: dict[int, ToolCall] = {}
        last_emit = 0.0

        def snapshot(final: bool) -> None:
            nonlocal last_emit
            now = time.monotonic()
            if not reasoning or (not final and now - last_emit < 0.4):
                return
            last_emit = now
            elapsed = round(now - started, 1)
            self.events.emit_thinking(reasoning[:4000], elapsed, final)
            if final and step is not None:
                step["thinking"] = reasoning[:4000]
                step["seconds"] = elapsed

        for delta in stream(req):
            if delta.usage is not None:
                usage = delta.usage
            if delta.finish_reason:
                finish = delta.finish_reason
            if delta.reasoning:
                reasoning += str(delta.reasoning)
                snapshot(False)
            if delta.text:
                text += delta.text
            for part in delta.tool_calls:
                call = calls.setdefault(part.index, ToolCall(id="", name="", arguments=""))
                call.id = part.id or call.id
                call.name = part.name or call.name
                call.arguments += part.arguments or ""
        snapshot(True)
        return ChatReply(
            text=text,
            tool_calls=[calls[index] for index in sorted(calls)],
            usage=usage,
            finish_reason=finish,
            reasoning=reasoning,
        )

    @_attributed
    def respond(
        self,
        user_input: str,
        session_id: str = "default",
        *,
        think: Any = None,
    ) -> str:
        submitted = self.tools.fire_hook(
            HookEvent.USER_PROMPT_SUBMIT, {"prompt": user_input}
        )
        if not submitted.allow:
            return f"Blocked by hook: {submitted.reason}"

        context = self.memory.recall(user_input, k=self.recall_k)
        history = self.memory.history(session_id, limit=self.history_k)
        self.events.emit_status(
            "recall", {"memories": len(context), "history": len(history)}
        )
        # What this turn did, stored with the reply so a restored chat keeps the
        # "Worked for …" disclosure: one step per dict, thinking attached as it
        # closes.
        trace: list[dict] = []

        def note(title: str, detail: str = "") -> dict:
            if not trace or trace[-1]["title"] != title:
                trace.append(
                    {
                        "title": title,
                        "detail": detail,
                        "thinking": "",
                        "seconds": 0.0,
                        "at": datetime.now().isoformat(),
                    }
                )
            return trace[-1]

        note(
            f"Recalled {len(context)} memories · {len(history)} turns"
            if context
            else f"No memories yet · {len(history)} turns"
        )
        messages = self._messages(context, history, user_input)
        tool_schemas = self.tools.to_openai()
        reply = ChatReply(text="")
        reasoning = ""

        for step in range(1, self.max_turns + 1):
            self.events.emit_status(
                "model",
                {"model": self.model_name, "step": step, "tools": len(tool_schemas)},
            )
            current = note(
                f"Asking {self.model_name}" if step == 1 else "Reading the tool result"
            )
            reply = self._streamed_reply(
                ChatRequest(
                    model=self.model_name,
                    messages=messages,
                    tools=tool_schemas,
                    temperature=self.persona.temperature,
                    think=think,
                ),
                current,
            )
            if getattr(reply, "reasoning", ""):
                reasoning = str(reply.reasoning)
            self._record_usage(reply.usage)
            self.events.emit_message_delta(reply.text, is_assistant=True)
            if not reply.tool_calls:
                break
            messages.append(
                {
                    "role": "assistant",
                    "content": reply.text,
                    "tool_calls": [
                        {
                            "id": call.id,
                            "type": "function",
                            "function": {
                                "name": call.name,
                                "arguments": call.arguments,
                            },
                        }
                        for call in reply.tool_calls
                    ],
                }
            )
            for call in reply.tool_calls:
                note(f"Running {call.name}", call.arguments[:160])
                result = self._dispatch(call)
                note(
                    f"{call.name} returned" if result.ok else f"{call.name} failed",
                    result.content[:160],
                )
                messages.append(
                    {
                        "role": "tool",
                        "tool_call_id": call.id,
                        "content": result.content,
                    }
                )

        note("Replied")
        self.memory.remember(Turn(session_id, "user", user_input))
        self.memory.remember(Turn(session_id, "assistant", reply.text, trace=trace))
        self._remember_reflection(session_id, reasoning)
        self._extract(session_id)
        self.events.emit_message_done("reply", reply.text, is_assistant=True)
        self.tools.fire_hook(HookEvent.STOP, {"reply": reply.text})
        self._learn(session_id, user_input, reply.text)
        return reply.text

    @_attributed_stream
    async def stream(
        self, user_input: str, session_id: str = "default"
    ) -> AsyncIterator[str]:
        """Stream the final answer.

        shortcut: a streamed tool call is not handled here; call ``respond`` for
        turns that need tools.
        """
        context = self.memory.recall(user_input, k=self.recall_k)
        history = self.memory.history(session_id, limit=self.history_k)
        messages = self._messages(context, history, user_input)
        text = ""
        usage = None
        reasoning = ""
        async for delta in self.model.stream(
            ChatRequest(
                model=self.model_name,
                messages=messages,
                temperature=self.persona.temperature,
            )
        ):
            if delta.usage is not None:
                usage = delta.usage
            if getattr(delta, "reasoning", None):
                reasoning += str(delta.reasoning)
            if delta.text:
                text += delta.text
                yield delta.text
        self._record_usage(usage)
        self.memory.remember(Turn(session_id, "user", user_input))
        self.memory.remember(Turn(session_id, "assistant", text))
        self._remember_reflection(session_id, reasoning)
        self.events.emit_message_done("reply", text, is_assistant=True)

    def device_status(self) -> list[Telemetry]:
        return [self.devices.read(device.id) for device in self.devices.devices()]

    def _dispatch(self, call: ToolCall) -> ToolResult:
        try:
            args = json.loads(call.arguments or "{}")
        except json.JSONDecodeError:
            args = {}
        allowed, reason = self.persona.check(call.arguments or "")
        if not allowed:
            return ToolResult(False, f"Blocked by persona: {reason}")
        self.events.emit_tool_call_start(call.name, args, call.id)
        result = self.tools.dispatch(call.name, args)
        self.events.emit_tool_call_done(
            call.name, result.content, call.id, result.ok
        )
        return result

    def _messages(self, context, history, user_input: str) -> list[dict]:
        system = self.persona.system_text
        if self.base_identity:
            system = (
                f"{self.base_identity}\n\n{system}" if system else self.base_identity
            )
        lines = [
            f"- {memory.content.get('text', '')}"
            for memory in context
            if memory.content.get("text")
        ]
        if lines:
            system = f"{system}\n\nRelevant memories:\n" + "\n".join(lines)
        messages: list[dict] = [{"role": "system", "content": system}]
        for row in history:
            messages.append(
                {
                    "role": str(row.get("role", "user")),
                    "content": str(row.get("content", "")),
                }
            )
        messages.append({"role": "user", "content": user_input})
        return messages

    def _record_usage(self, usage) -> None:
        if usage is None:
            return

        def value(name):
            if isinstance(usage, dict):
                return usage.get(name)
            return getattr(usage, name, None)

        prompt = int(value("prompt_tokens") or 0)
        completion = int(value("completion_tokens") or 0)
        total = int(value("total_tokens") or (prompt + completion))
        self.usage["prompt_tokens"] += prompt
        self.usage["completion_tokens"] += completion
        self.usage["total_tokens"] += total
        self.usage["calls"] += 1
        cost = (prompt / 1000.0) * float(self.pricing.get("input", 0.0)) + (
            completion / 1000.0
        ) * float(self.pricing.get("output", 0.0))
        self.usage["estimated_cost_usd"] = round(
            self.usage["estimated_cost_usd"] + cost, 6
        )

    def _extract(self, session_id: str) -> None:
        if self.extractor is None:
            return
        pending = self.memory.unprocessed(session_id)
        if not pending:
            return
        self.events.emit_status("extract", {"messages": len(pending)})
        history = self.memory.history(session_id, limit=1000)
        old = history[: max(0, len(history) - len(pending))]
        extractions = self.extractor.extract_incremental(old, pending)
        source_ids = [row.get("id", 0) for row in pending if row.get("id")]
        for extraction in extractions:
            self.memory.add_memory(
                MemoryInput(
                    memory_type=str(extraction.get("type") or "fact"),
                    content=dict(extraction.get("content") or {}),
                    confidence=float(extraction.get("confidence") or 0.5),
                    tags=list(extraction.get("tags") or []),
                    session_id=session_id,
                    source_ids=source_ids,
                )
            )
        self.memory.mark_processed(source_ids)

    def _learn(self, session_id: str, user_input: str, reply_text: str) -> None:
        if self.intake is not None and not self.passive:
            # Select-to-learn: with a gate wired, nothing enters the engine
            # passively; the user selects chats through the intake route.
            return
        evidence = f"{user_input}\n{reply_text}"
        if self.intake is not None:
            admission = self.intake.judge(evidence, session_id=session_id)
            self.events.emit_status(
                "intake",
                {
                    "admitted": admission.admitted,
                    "reason": admission.reason[:160],
                    "session_id": session_id,
                },
            )
            if not admission.admitted:
                return
        for name in self.learn_targets:
            engine = self.engines.get(name)
            if engine is not None:
                self.events.emit_status("learn", {"target": name})
                engine.run(
                    Trace(
                        session_id=session_id,
                        evidence=evidence,
                    )
                )

    def intake_sessions(self, session_ids: list[str]) -> list[dict]:
        """Channel 1: user-selected sessions → judge → engine.

        Returns one admission record per session so the caller sees what was
        admitted, why, and which targets learned. Each session's events are
        stamped with its id, even though this runs outside a turn.
        """
        records: list[dict] = []
        for sid in session_ids:
            with session_scope(sid):
                evidence = session_evidence(self.memory, sid)
                if self.intake is None:
                    records.append(
                        {
                            "session_id": sid,
                            "admitted": False,
                            "reason": "no intake judge configured",
                            "tags": [],
                            "lessons": [],
                        }
                    )
                    continue
                admission = self.intake.judge(evidence, session_id=sid)
                self.events.emit_status(
                    "intake",
                    {
                        "admitted": admission.admitted,
                        "reason": admission.reason[:160],
                        "session_id": sid,
                    },
                )
                record = {
                    "session_id": sid,
                    "admitted": admission.admitted,
                    "reason": admission.reason,
                    "tags": admission.tags,
                    "lessons": [],
                }
                if admission.admitted:
                    for name in self.learn_targets:
                        engine = self.engines.get(name)
                        if engine is None:
                            continue
                        self.events.emit_status("learn", {"target": name})
                        lesson = engine.run(
                            Trace(session_id=sid, evidence=evidence)
                        )
                        if lesson is not None:
                            record["lessons"].append(name)
                records.append(record)
        return records

    def _reflections(self, limit: int = 5) -> list:
        """Stored thinking traces, newest first.

        ponytail: recall-all filtered by type; promote to a typed query when
        the memory store outgrows a few hundred reflections.
        """
        found = [
            memory
            for memory in self.memory.recall("", k=max(200, int(limit) * 10))
            if memory.memory_type == "reflection"
        ]
        return found[: max(0, int(limit))]

    def _remember_reflection(self, session_id: str, reasoning: str) -> None:
        """Persist the model's thinking trace as a distinct evidence type."""
        text = str(reasoning or "").strip()
        if not text:
            return
        self.memory.add_memory(
            MemoryInput(
                memory_type="reflection",
                content={"text": text[:4000]},
                confidence=0.5,
                tags=["reflection"],
                session_id=session_id,
            )
        )

    def intake_reflections(self, limit: int = 5) -> dict:
        """Channel 3: captured thinking traces → judge → engine."""
        if self.intake is None:
            return {"records": [], "reason": "no intake judge configured"}
        records = []
        for memory in self._reflections(limit):
            text = str(memory.content.get("text") or "")
            admission = self.intake.judge(text, kind="reflection")
            self.events.emit_status(
                "intake",
                {
                    "admitted": admission.admitted,
                    "reason": admission.reason[:160],
                    "channel": "reflection",
                },
            )
            record = {
                "id": memory.id,
                "admitted": admission.admitted,
                "reason": admission.reason,
                "tags": admission.tags,
                "lessons": [],
            }
            if admission.admitted:
                for name in self.learn_targets:
                    engine = self.engines.get(name)
                    if engine is None:
                        continue
                    self.events.emit_status("learn", {"target": name})
                    lesson = engine.run(Trace(evidence=text))
                    if lesson is not None:
                        record["lessons"].append(name)
            records.append(record)
        return {"records": records}

    # -- channel 2: data → workflow

    def _stage_emitter(self, target: str):
        """One real engine stage → one SSE status line for the Learning tab."""
        def emit(stage: str, metadata: dict) -> None:
            self.events.emit_status(
                "learn",
                {"target": target, "stage": stage, **metadata},
            )

        return emit

    def _author_workflow(self, data: str) -> str:
        reply = self.model.complete(
            ChatRequest(
                model=self.model_name,
                temperature=0.3,
                messages=[
                    {
                        "role": "system",
                        "content": (
                            "You turn supplied data into a reusable workflow. Write "
                            "concrete, ordered steps an agent can follow: inputs, "
                            "actions, outputs, and how to handle failure. Markdown "
                            "only; no preamble."
                        ),
                    },
                    {"role": "user", "content": f"DATA:\n{data[:20000]}"},
                ],
            )
        )
        return str(reply.text or "").strip()

    def learn_workflow_from_data(self, data: str, title: str = "") -> dict:
        """Channel 2: data → authored workflow → engine pass → lesson."""
        record = {
            "admitted": False,
            "reason": "",
            "workflow": "",
            "path": "",
            "lesson": None,
        }
        if self.intake is None:
            record["reason"] = "no intake judge configured"
            return record
        admission = self.intake.judge(data, kind="data")
        self.events.emit_status(
            "intake",
            {
                "admitted": admission.admitted,
                "reason": admission.reason[:160],
                "channel": "data",
            },
        )
        if not admission.admitted:
            record["reason"] = admission.reason
            record["tags"] = admission.tags
            return record

        authored = self._author_workflow(data)
        if not authored:
            record["reason"] = "the model returned no workflow"
            return record
        target = WorkflowDocTarget(self.workflows_root, _workflow_doc_id(title))
        target.commit({"workflow": authored})
        record.update(
            admitted=True,
            reason=admission.reason,
            workflow=authored,
            path=str(target.path),
        )

        engine = Engine(
            target,
            self.model,
            self.model_name,
            library=self.lessons,
            k=1,
            on_stage=self._stage_emitter("workflow"),
        )
        lesson = engine.run(Trace(task_id=f"data/{target.doc_id}", evidence=data))
        if lesson is not None:
            record["workflow"] = target.read()["workflow"]
            record["lesson"] = {
                "cue": lesson.cue,
                "action": lesson.action,
                "evidence": lesson.evidence,
                "score": lesson.score,
            }
        return record

    # -- code assistant

    def code_assist(
        self, instruction: str, *, path: str = "", content: str = "", selection: str = ""
    ) -> str:
        """One-shot editor assistant: no tools, no session writes, no memory.

        The editor sends the open file (and the selected text) with the request;
        the reply is prose plus, when a change is proposed, one fenced block the
        client can insert.
        """
        parts = [f"REQUEST:\n{instruction.strip()[:8000]}"]
        if selection.strip():
            parts.append(f"\n\nSELECTED TEXT:\n{selection[:8000]}")
        if content.strip():
            parts.append(f"\n\nFILE {path or 'untitled'}:\n{content[:24000]}")
        reply = self.model.complete(
            ChatRequest(
                model=self.model_name,
                temperature=0.2,
                messages=[
                    {
                        "role": "system",
                        "content": (
                            "You are a code assistant inside an editor. Answer the "
                            "request with the smallest correct change. Put code that "
                            "should be applied in one fenced block; keep prose to one "
                            "or two sentences. No preamble."
                        ),
                    },
                    {"role": "user", "content": "\n".join(parts)},
                ],
            )
        )
        return str(reply.text or "").strip()
