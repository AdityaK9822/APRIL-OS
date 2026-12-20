# APRIL Desktop (macOS)

A native SwiftUI control center and chat client for the local APRIL runtime.
No third-party dependencies, no web view, no Electron.

- **Location:** `apps/april-mac/`
- **Runtime:** Swift 6, SwiftUI, AppKit (`NSTextView`, `NSPanel`, `NSWindow`)
- **Deployment target:** macOS 15
- **Backend:** the existing FastAPI front door (`python3 -m april.cli.main --api`)

The app never reads `.env` directly and never displays `OPENAI_API_KEY`. Model
selection and credentials stay with the Python runtime; the Settings surface can
write a new provider/key/model through `PUT /api/settings/llm`, which the runtime
persists and hot-swaps without a restart.

---

## Build and run

```bash
cd apps/april-mac
./build-app.sh              # release, produces dist/APRIL.app
open dist/APRIL.app
```

Debug build with the assert-based self-check:

```bash
./build-app.sh debug
./dist/APRIL.app/Contents/MacOS/AprilDesktop   # prints "april-desktop self-check ok"
```

### The Command Line Tools SDK workaround

The CLT-only toolchain (no Xcode) ships SDK 27's SwiftUI, whose property
wrappers are macros backed by a `SwiftUIMacros` plugin that lives only in Xcode.
`swift build` fails with `external macro implementation type 'SwiftUIMacros.StateMacro'
could not be found`.

Older CLT SDKs declare the wrappers directly and build fine. `build-app.sh`
type-checks a tiny `@State` view against each installed SDK and picks the newest
one that compiles (currently `MacOSX26.5.sdk`). Override with:

```bash
APRIL_MAC_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./build-app.sh
```

With full Xcode installed, the default SDK works and the script still builds.

### App icon

The mark is a flame black hole rendered by a WebGL fragment shader in
`Resources/logo.html` — the shader is the art, so there is no vector source. Its
palette is the theme accent: `#7B3FA0` deep, `#B98FE8` bright, with a cool white
photon ring. The base is charcoal (`#1C1E22`), not pitch black, so the logo no
longer reads as a black box; the glow is intentionally flat (multipliers
1.0/1.5/1.2/1.5, pow 1.7/2.4) and the photon ring is one step wider (48/9)
so it doesn't vanish into the canvas. If `Theme.accent` changes, change those
`vec3` literals and re-render.
Both committed PNGs are that render with the black keyed out (alpha =
luminance, 46→70 of 255; the charcoal base and the horizon drop to transparent,
so the logo floats on the charcoal canvas with no box). `Resources/logo.png`
is the 1024 icon source; `Resources/logo-mark.png` is the 512 in-window mark.
Re-render with:

```bash
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new \
  --enable-unsafe-swiftshader --window-size=1024,1024 --virtual-time-budget=4000 \
  --screenshot=/tmp/hole.png "file://$PWD/Resources/logo.html"
```

then key the alpha in Pillow (luminance → alpha, LUT 46→70, `optimize=True`).
`build-app.sh` scales `logo.png` into `AppIcon.icns` inside the bundle (falling
back to the committed `Resources/AppIcon.icns`) and copies `logo-mark.png` in for
`LogoMark`. Edit the shader, re-render, never hand-edit the `.icns`.

Ceiling: the fire is dark-theme art keyed to transparent. On a white surface
the surviving outer embers still read as a faint grey haze, because semi-
transparent near-black over white is grey; the key (46→70) keeps the fire's
core solid while dropping the charcoal. If the icon needs a solid backing on
light wallpapers, restore a charcoal plate for `logo.png` only.

---

## Runtime modes

| Mode | Trigger | Data |
|---|---|---|
| **Live** | `GET /healthz` → 200 on `127.0.0.1:8000` | Sessions, tools, skills, MCP, patterns, events, chat |
| **Demo** | health probe fails | Fixtures only; empty states say what the live route would provide |
| **Probing** | launch / reconnect | transient |

The app does **not** start the server. Settings shows the command and re-probes.
There is no auto-reconnect loop while in demo mode; reconnect manually after
starting the API.

Demo data is never mixed into live mode. On going live the app clears device,
lesson, workflow, code, and diff fixtures; a surface with no route shows a plain
empty state and does not repeat the missing endpoint in the header. The one
labelled exception is the OCEAN panel: it shows the committed APRIL profile,
because the API exposes no persona route.

---

## API contract used

| Route | Use |
|---|---|
| `GET /healthz` | mode probe |
| `POST /api/chat` (SSE) | one turn |
| `GET /api/events` (SSE) | thinking, tool activity, telemetry, status, errors |
| `GET /api/sessions` | sidebar list (`include_archived`, title/pinned/archived flattened) |
| `GET /api/session/current` | active transcript (`session_id` optional) |
| `GET /api/session/{id}` | one transcript, timestamps included (`limit`, `before_id`) |
| `POST /api/sessions/new` | allocate a session id (stored on first turn) |
| `POST /api/session/restore` | switch session |
| `PATCH /api/session/{id}` | title / pinned / archived |
| `DELETE /api/session/{id}` | drop the session and its transcript |
| `GET /api/tokens` | usage in the inspector |
| `GET /api/tools` | tool names, descriptions, `source` group, `enabled` |
| `PATCH /api/tools/{name}` | enable/disable one tool (`.ade/tools.json`) |
| `GET /api/question` | pending `question` asks (pending only) |
| `POST /api/question/{id}` | answer a waiting ask (`{"answer": "..."}`) |
| `GET /api/skills` | skills, `enabled` per row, and workspace root |
| `GET /api/skills/{name}` | full SKILL.md body + raw text |
| `PATCH /api/skills/{name}` | enable/disable one skill (`.disabled` marker) |
| `GET /api/browser/status` | viewer state: open, URL, title, viewport, last action |
| `GET /api/browser/frame` | latest page frame as JPEG; `?after=N` → 204 when unchanged |
| `POST /api/browser/prewarm` | launch Chromium on about:blank (viewer open) |
| `POST /api/browser/input` | mouse/wheel/text/key forwarded to the page |
| `POST /api/browser/navigate\|back\|reload` | viewer address row and controls |
| `GET /api/mcp/servers` | registry list |
| `POST/PATCH/DELETE /api/mcp/servers/{id}` | registry CRUD |
| `POST /api/mcp/servers/{id}/test` | record/probe validation |
| `GET /api/body` | limbs (env + app-registered) with `source`/`removable`, plus detected USB `ports` |
| `POST /api/body` | register a limb (`name`, `transport` http\|serial, `address`, `risk`) |
| `DELETE /api/body/{id}` | remove an app-registered limb |
| `POST /api/body/{id}/test` | real read over the limb's transport (HTTP or serial) |
| `GET /api/patterns` | experience patterns |
| `PATCH /api/patterns/{id}/status` | approve / reject / candidate |
| `GET /api/settings/llm` | provider, endpoint, model, `key_set` |
| `PUT /api/settings/llm` | persist `.env` and hot-swap the live model |

### What the API actually does (and the UI reflects)

- **The browser viewer is a mirror, not a browser.** `BrowserWindow` polls
  `GET /api/browser/frame?after=<id>` every 50 ms into an aspect-fit image and
  posts clicks, scroll, text and common keys to `/api/browser/input`; Python
  owns the page. A 204 means the frame id is unchanged, so static pages cost
  no decode. The engine is headless, so no Chromium window appears; opening
  the window prewarms it (`POST /api/browser/prewarm`). The window opens from
  the sheet's browser button or automatically on a `browser_open` tool event.
  Closing it does not stop automation.
- **Chat is one SSE delta per model turn, not token streaming.** Live text
  arrives at the end of `runtime.respond`. The 18–45ms token reveal exists only
  in demo mode.
- **The model's thinking streams live on the event stream.** `runtime.respond`
  now drives the adapter's sync stream (`OpenAIModel.stream_sync`) and emits
  `thinking` events with `{text, elapsed, done}` — a growing snapshot of the
  step's reasoning every ~0.4s, then one `done` snapshot. The client shows it in
  a card while the step runs and attaches it to that step when it closes, so the
  finished "Worked for …" trace still carries every step's thinking. Adapters
  without `stream_sync` (Ollama, the fake) fall back to `complete` and get no
  live thinking. Traces stay session-local: they are not stored per message, so
  a restored chat shows prose only.
- **`/api/chat` and `/api/events` both emit `message.delta`, with different
  payloads.** The client owns assistant text from `/api/chat` and ignores
  `message.delta` on the event stream. Tool activity comes only from
  `tool_call.start` / `tool_call.done`.
- **Stop cancels the client stream.** `Runtime.respond` runs in a worker thread
  and has no abort path, so the turn may still finish and be stored. The UI
  marks the turn as interrupted.
- **No mid-turn steering.** ⌘⏎ queues a prompt for after `chat.done`; the label
  says Queue, not Steer.
- **No streaming tool calls.** A turn with tool calls is returned as one final
  text delta; tool events still arrive on the control stream.
- **Session replay restores text, timestamps and the turn trace.** Each
  assistant row carries `trace` (`[{title, detail, thinking, seconds, at}]`), so
  a reloaded chat still shows its `Worked for …` disclosure with every step's
  thinking. Blocked gates, attachments and tool output beyond the step summary
  are still never stored per message. Restoring is
  `POST /api/session/restore` **then** `GET /api/session/{id}` — the restore
  body carries an integer count, so the client validates the status and does not
  decode it (a strict `[String: String]` decode there broke every click and is
  the reason history looked dead).
- **Errors are SSE events**, not HTTP statuses: `event: error` with `{"message": ...}`.

The `question` tool raises a `question.request` event
(`{id, header, question, options:[{label, description}], multiple}`) and blocks
the turn until `POST /api/question/{id}` answers it. The client presents
`QuestionSheet` and clears the ask on answer or Skip (empty answer); because
`/api/events` does not replay history, `loadLive` also calls
`GET /api/question` once to recover an ask that arrived before launch.
- **Learning progress is real.** `status: learn` events carry
  `metadata.target` and `stage` (`propose`/`validate`/`evaluate`/`commit`/`done`),
  plus `index`/`k` for candidates. The sidebar's learning indicator appears only
  while a pass is running: a compositor-only circling arc, a four-stage progress
  bar and a percentage (25% per started stage, 0 while judging). Its tooltip and
  accessibility value name the target, stage, candidate count and percent. It
  disappears on done, so no final summary remains in the header.

### Routes that do not exist yet

These have no route, so the views show empty states rather than fabricated data:

| Surface | Missing route |
|---|---|
| Learning lessons | `GET /api/lessons` (`runs/lessons.jsonl` is real, unread by the API) |
| Runtime status | `GET /api/status` (model, base URL, persona, learn targets) |
| Persona profiles | `GET /api/persona`, profile writes |
| Workspace diff | git diff (the Code section reads and writes the picked folder directly) |
| Settings shells | Subagents, Commands, Hooks, Usage stats, Archive management have no routes yet |
| Ephemeral mode | a `remember: false` turn flag |

Actuation is not a UI control: `body_write` is the agent's tool, and the
Settings → Body shows the telemetry a limb returned rather than pretending a pin panel
exists. A high-risk limb still refuses every write until an approval surface
lands.

---

## Interaction

### Keyboard

| Keys | Action |
|---|---|
| `⌘1` … `⌘5` | New task, Dashboard, Learning, Code, 3D |
| `⌘N` | New task |
| `⌘K` | Quick search / command palette |
| `↑` / `↓` | Move the command-palette selection |
| `⏎` | Run the selected palette result |
| `⌘\` | Toggle sidebar |
| `⌥Space` | Quick Entry panel (Carbon global hotkey) |
| `⌘,` | Settings |
| `⇧⌘N` | New file in the Code section |
| `⌘S` | Save the open Code file |
| `⌥⌘X` / `⌥⌘C` / `⌥⌘V` | Cut / copy / paste a file in the Code tree |
| `⌥⌘I` | Code assistant |
| `⌘=` / `⌘-` / `⌘0` | Editor text size up / down / reset |
| `⏎` / `⇧⏎` / `⌘⏎` | Send / newline / queue |
| `esc` | Close palette or quick entry |

`⌥Space` is registered with Carbon. If another app owns it, registration fails
silently; the menu item still opens Quick Entry.

The sidebar starts visible. It is a layout column, not an overlay: `⌘\` or the
sidebar's toggle adds or drops its 240pt column. Its top row carries the window
controls, the sidebar toggle and the learning indicator; below it are New task,
Dashboard, Learning, Code and 3D, a hairline, then the Task list (the search
icon opens the ⌘K palette). The five section rows are the navigation. The Task
list keeps pinned and date groups plus an Archived group; rows are one line
(title, unread dot, age) and every row restores its transcript and lands on New
task. The footer is the workspace chip, the mark and name, the appearance
toggle and the settings gear.

The workspace itself is an inset rounded sheet on the window's glass, not a
full-bleed page: the sheet has its own 44pt top bar (the task or page title on
the left; browser, body telemetry and live logs on the right), a 12pt radius and
an 8pt gap on the top, trailing and bottom edges. The sidebar and the window
backdrop stay translucent; the sheet stays opaque.

Each section carries its own context rail inside the sheet, beside the detail:
Learning keeps its 220pt intake + lesson rail and Code keeps the 220pt workspace
tree. **Dashboard is an empty surface** — its title over the sheet canvas,
deliberately cleared for a redesign. The limb list, connection card, telemetry
and runtime events live in **Settings → Agent capabilities → Body**, where the
limb list is a card above the detail. The Code workspace header carries a folder
`+` when nothing is mounted and an ellipsis menu otherwise (`Choose Folder…`, the
recent folders, `Disconnect` — the same menu the composer's workspace row uses).
The Code detail's empty state lists those recents too.

The app opens on New task every launch; the previous transcript is not restored.
`⌘N` and the sidebar's New task row start a fresh task (disabled while a turn is
streaming). Clicking a task restores it and returns to New task.

### Settings surface

`⌘,` opens a full-window Settings surface: a 240pt grouped sidebar (top row =
window controls, then `Back to task`) and one inset page sheet. `⌘,` again or
the gear returns to the task. The sidebar footer carries the mark, Live/Demo
status and the endpoint. The sheet's top bar shows the breadcrumb
(`Settings / <page>`) and the same browser/telemetry/log utilities; the page
title is the 34pt serif hero inside the sheet.

- **Basics** — General (Runtime bridge: port, Reconnect, start command + copy),
  Appearance (light/dark), Model settings (provider tiles, base URL, model,
  write-only key, Save, Local-only callout), Keyboard shortcuts (the full list
  of wired keys).
- **Agent capabilities** — Memory & Persona (the OCEAN/pattern card and the
  passive-learning toggle in one centered column, no inner rail), Body (the
  limb list as a card above the connection card, telemetry and runtime events;
  the register sheet lives here), Subagents
  (shell), Plugins (tool catalog grouped by source in collapsible sections,
  with search and a real enable switch per tool), MCP servers (search + count,
  `New`, and a row per server with a transport line, a real enable switch and a
  Test/Delete menu), Skills (searchable list in the main window: scope/count
  pills, an enable switch per row, and a click-to-read description sheet),
  Commands (shell), Hooks (shell).
- **Data and statistics** — Usage stats (shell), Archive management (shell).

Settings sheets are opaque `Theme.card` on the inset sheet; the page content is
one 760pt column centered in the pane — no settings page uses an inner sidebar.
Skill enablement is real: the switch writes a `.disabled` marker in the skill
directory through `PATCH /api/skills/{name}`, and a disabled skill leaves the
agent's skill context and refuses `load_skill`. MCP enablement is real too: the
switch writes `PATCH /api/mcp/servers/{id}` and the changed row is refetched.

### Composer

`NativePromptTextView` wraps `NSTextView` (not `TextEditor`) so IME commits,
undo, and dictation keep working. `insertNewline:` and `cancelOperation:` are
intercepted in `doCommand(by:)`; Return sends, Shift-Return inserts a newline,
Command-Return queues.

- The card opens with a workspace row (folder icon, mounted name, chevron)
  above one hairline; the prompt follows, then a plain `+ / Models /
  Intelligence` strip with the amethyst send at the trailing edge. The old
  workspace chip below the card and the purple bloom are gone.
- The input grows 44 → 200pt from the text container's used height.
- `/` shows local command suggestions. Commands are handled client-side:
  `/dashboard` (or `/body`), `/learning`, `/workflows` (Learning's data intake),
  `/mcp`, `/memory`, `/code`, `/settings`, `/shortcuts`, `/new`, `/clear`,
  `/help`. Anything else is sent as a normal prompt.
- Attachments (files, demo devices, workflow references) are folded into the
  prompt as an "Attached context" block; the chat route accepts text only.

### Code section

The Code section is the one editable surface; every file operation goes through
`AppState.workspaceURL`, which refuses absolute paths, `..` traversal, and
symlinks that resolve outside the mounted folder. The rail's rows carry a
context menu (New File/New Folder on folders, Paste Into Folder, Cut, Copy,
Rename…, Move to Trash) and the app has a **Code** menu with the same actions so
each one has a keyboard path. Delete goes to the macOS Trash, never `unlink`.

The editor is an `NSTextView` with undo and the platform key bindings; `⌘S`
writes the file and clears its dirty mark. `⌘=` / `⌘-` / `⌘0` resize its text
(10–28pt, so 14pt reaches 200%), which is the app's answer to WCAG 1.4.4.
Edits live in `codeDrafts` per path,
so switching files never loses work and no "discard changes?" dialog is needed;
the rail shows an accent dot for an unsaved file and the toolbar shows
`Unsaved`. Drafts do not survive relaunch. Binary or unreadable files open
read-only (`isCodeSentinel`) so a read error can never be saved back over the
file.

The **code assistant** is a bottom drawer (`⌥⌘I`, Escape closes), not a card in
the page. It sends the open file and any selected text with the question to
`POST /api/code/assist` and shows the reply as Markdown; each reply can be
copied, inserted at the caret, or swapped for the selection, which applies an
unsaved edit. It needs the live runtime — demo mode says so instead of faking a
reply.

Caps: 256 KB source preview, depth 6 / 3000 entries in the tree, no syntax
highlighting, no line numbers and no in-folder search.

### Turn trace

Every assistant turn carries a step trace, seeded with "Sending to the
runtime" and closed with a terminal step — "Replied", "Failed" or "Stopped".
Completed replies keep the same expandable `Worked for …s · N steps`
disclosure that stopped/failed turns always had, so the trace stays
inspectable after the model has answered. Steps are session-local: the backend
stores role/content only, so a restored transcript has no steps.

### New task

A new task is a landing composition, not a bottom-docked composer
(`NewChatLanding.swift`). The hero (app mark, title, composer, quick-start
chips) is centred in the page; a past task is reached from the sidebar or
the ⌘K palette instead of a bottom band. The wordmark reads **A.P.R.I.L.**
with **Adaptive Personal Reasoning & Interaction Layer** beneath it.

- Below 700pt the view falls back to a scrolling column so the hero cannot clip.
- The app opens here every launch. The previous transcript is not restored.

The mark is `LogoMark`, which loads `logo-mark.png` from the bundle (the same
flame black hole as the app icon).
The first submitted prompt swaps the landing for the transcript layout, where the
composer returns to the bottom.

### Sessions

Each sidebar row is one hit target: the row background (active / hover) wraps the
title, the message meta line, and the `⋯` menu button, so the highlight covers
the dots instead of stopping short of them. The dots only fade in on hover,
pinned rows, and the active row; their 24pt slot is always laid out so the row
never reflows.

The row menu (identical to the right-click context menu) offers Mark as unread,
Pin/Unpin, Rename…, Archive/Unarchive, Delete… (confirmed), and Copy session ID.

- **Live mode**: every mutation writes through — `PATCH /api/session/{id}` for
  title, `pinned`, `archived`; `DELETE` drops the session row and its
  `conversations` in one transaction. Deleting is real, not cosmetic, and a
  deleted session reports 404 if anything still asks for it. Learned memory
  survives: it is cross-session knowledge, not transcript.
- **Demo mode** (`runtime == .demo`) has no server, so the same state lives in
  UserDefaults: `april.unread`, `april.pinned`, `april.archived` id sets plus an
  `april.titles` map. That path is fixtures only and never mixes with live data.
- **Unread is local in both modes** — a per-device marker, not server state. The
  dot clears when the session is opened.
- Titles come from the server: the first user turn names the session
  (`_title_if_needed`, 48 chars) and a rename persists in `sessions.metadata`.
  The client's optimistic title is overwritten by the next `/api/sessions` load.
- **A session is stored when it has a turn.** `POST /api/sessions/new` only
  allocates the id; the `sessions` row is created by the first `remember()`.
  The server filters `message_count = 0` rows and the client lists
  `savedSessions` only, so legacy empty rows and brand-new windows stay out of
  the sidebar, recents, and palette. Demo mode follows the same rule.

### Omitted from v1

- Voice input. macOS system dictation works inside the `NSTextView`; there is no
  in-app waveform toggle.
- Subagent pipeline mode and Harness² probe-depth pickers — neither is a
  per-turn API parameter.
- Mid-turn steering. Stop is client-side; ⌘⏎ queues after the turn.
- Resizable sidebar (fixed 240pt). No "open in new window", projects, sections,
  or cross-device sync — one main window plus the browser viewer, and no
  project model. Search across transcripts is not built; only the ⌘K palette
  over session titles.
- Message versioning/branching; Retry appends a new turn.
- Line-level PR comments; review notes are local strings.

---

## Architecture

```
apps/april-mac/
├── Package.swift
├── Info.plist
├── build-app.sh
└── Sources/AprilDesktop/
    ├── AprilDesktopApp.swift     @main, Window scene, commands, AppDelegate,
    │                             window config, debug self-check
    ├── ContentView.swift         shell, inset content sheet, section routing,
    │                             Settings takeover, sheets
    ├── ThemeTokens.swift         palette, type, radii, motion, shared controls
    ├── Models.swift              @Observable AppState, all domain models
    ├── MockData.swift            fixtures + canned demo turns
    ├── AprilRuntimeClient.swift  URLSession + SSE, live routes, demo stream
    ├── TopDockBarView.swift      sheet utilities, window controls, learning
    │                             indicator, body telemetry popover
    ├── SidebarView.swift         navigation + Task list, pinning, footer, theme
    ├── ChatCanvasView.swift      transcript, markdown renderer, tool/gate cards
    ├── NewChatLanding.swift      new-task greeting, composer, starters
    ├── BrowserWindow.swift       APRIL-owned viewer for the Playwright page:
    │                             screencast image, input forwarding, address bar
    ├── ComposerView.swift        input, attachments, suggestions, send states
    ├── NativePromptTextView.swift  NSTextView bridge
    ├── AprilSparkleView.swift    living mark + sparkline
    ├── FeatureTabsView.swift     Dashboard shell, Body detail, Learning, Memory detail, Code,
    │                             section rails and shared page chrome
    ├── SettingsView.swift        full-window Settings: grouped sidebar, pages,
    │                             provider / MCP / skills / memory
    ├── PurpleScrollBar.swift     trackless purple scroll thumb for vertical scrolls
    └── OverlaysAndModals.swift   palette, MCP add, artifact sheet,
                                  Quick Entry panel + hotkey
```

### State and concurrency

`AppState` is a `@MainActor @Observable` singleton. It is shared with the Quick
Entry panel and the Carbon hotkey, so a singleton is cheaper than threading an
environment through AppKit. Views read it directly. Preferences use the named
`foundation.april.desktop` defaults suite, so a bare SwiftPM launch and another
local app named "APRILDesktop" cannot collide.

`AprilRuntimeClient` is `@MainActor`; the SSE loops are `Task`s that suspend on
`URLSession.AsyncBytes.lines`. No `Task.detached`, no crossing actors, no
locks in the UI. Every stream exposes `onTermination` cancellation.

`URLSession` is ephemeral with a 600s request timeout because a tool-using turn
can outlive the 60s default.

### Theming

Tokens are dynamic `NSColor`s built with `NSColor(name:dynamicProvider:)`. Both
SwiftUI and AppKit-backed views resolve the same value. `app.themeMode` is
stored in the `foundation.april.desktop` defaults suite (key `theme`);
`ContentView` applies `.preferredColorScheme` and `NSApp.appearance` is set for
`NSTextView`/panels.

Dark is the fresh-install default, independent of the system appearance.
The sidebar sun/moon button flips it; the stored choice wins on later launches.

### Window

The window is non-opaque with a clear backing; its content backdrop is an
`underWindowBackground` vibrancy view blending behind the window under the
`Theme.windowGlass` charcoal tint (10% light / 55% dark), so the desktop and
other apps show through the blur. The sidebar draws its own 14pt
red/yellow/green controls at the top of its 44pt header so they sit inside the
rail; the native titlebar buttons are hidden. Hover shows ×/−/expand,
Option-click on green zooms instead of entering full screen, and the cluster
dims when the window is inactive. A visibility guard centers the window only
when its restored frame has no usable slice on any attached display. The
sidebar is 240pt; the section rail is 220pt and Settings' sidebar is 240pt.

The sheet's 44pt top bar carries the task/page title on the leading edge and
three icon buttons on the trailing edge: **browser** (`globe`), **body
telemetry** (`sensor.tag.radiowaves.forward`) and **live logs**
(`info.circle`, `⌘I`). Body telemetry opens `BodyTelemetryPopover` as a 620pt
popover anchored to the button — limb chips, the link sparkline with `Probe`,
the last probed metrics, and risk/kind/transport/source for the selected limb.
It reads `app.devices` and `app.bodyPane`, the same state the Body page uses, so
picking a limb in one selects it in the other; an empty body shows "No limb
registered". Nothing is open on launch and nothing is remembered. When the
sidebar is hidden, a sidebar button joins the leading edge of that row.

The **live log** (300pt trailing overlay, clipped inside the content sheet) is
the runtime bus, not a chat log:
`message.start/delta/done` and `thinking` never enter it. It has two scopes —
**This chat** and **App**. Chat scope is keyed by the session id the backend
stamps on every event emitted during a turn: switching tasks swaps the rows, a
new task starts empty, and each chat's history is seeded from
`GET /api/events/history?session_id=…` when it is opened. App scope holds the
events that belong to no chat (reflection/workflow intake, startup, dashboard
reads); it is live-only. Each row carries a 24-hour clock and a category tag —
Tools, Runtime, Errors, Body, Learning, Logs — and the chip row under the scope
tabs filters by category with live counts. Consecutive rows with the same event
type and subject fold into one `×N` row (errors never fold); clicking the row
expands the members. It scrolls to the newest entry on open, on scope/filter
change, and as rows arrive. The backend must be restarted with this build:
events recorded before it are untagged and belong to no view.

---

## Design tokens

| Token | Light | Dark |
|---|---|---|
| Canvas | `#F8F8F8` | `#161616` |
| Content sheet | `#FFFFFF` | `#202020` |
| Sidebar | `#F0F0F0` | `#161616` |
| Card / composer | `#FFFFFF` | `#2B2B2B` |
| Hover | `#0D0D0D` @ 6% | `#FFFFFF` @ 7% |
| Prompt pill | `#F0F0F0` | `#2B2B2B` |
| Hairline | `#0D0D0D` @ 10% | `#FFFFFF` @ 10% |
| Input border | `#8A8A8A` | `#7A7A7A` |
| Primary ink | `#171717` | `#E9E9E9` |
| Body text | `#404040` | `#B8B8B8` |
| Muted | `#737373` | `#8C8C8C` |
| Accent (amethyst) | `#7B3FA0` | `#B98FE8` |
| On accent | `#FFFFFF` | `#171717` |
| Window glass tint | `#16171A` @ 10% | `#16171A` @ 55% |
| Sidebar glass tint | `#16171A` @ 5% | `#16171A` @ 30% |

Three colours: white, black, and one amethyst. Every grey above is a tint of the
first two; there is no second or third hue. The shell's surfaces follow the
ZCode reference: a near-black window, one step lighter content sheet, a glass
sidebar, and cards one step lighter again; the amethyst is reserved for the
primary action, selection, focus, live state and the mark.

- Type: New York serif for page titles, workspace headers and assistant prose;
  SF Pro for chrome, prompts and controls; SF Mono for code, telemetry, and
  diffs. Nothing renders below 12pt; the debug self-check asserts the floor and
  that the scale never inverts.
- Radii: 8 / 12 / 14pt continuous superellipses (the sheet and composer use 14).
- Controls follow shadcn's anatomy, not its CSS: `AprilButton`
  (primary/secondary/outline/ghost/link; xs/sm/md = 28/32/36pt), `Kbd`,
  `.fieldStyle()` inputs at 36pt, 16pt icons, a 2pt full-accent focus ring, and
  disabled controls at 50%. Card padding stays 16pt here because the sections are
  information-dense.
- Components ported from shadcn: `Card` with `CardHeader`/`CardContent`/
  `CardFooter` (`cardSurface()` is the shared border/fill), `Badge` (primary/
  secondary/outline/muted), `Separator`, `Callout` (shadcn `Alert`), `Tabs`,
  `Sidebar` with `SidebarGroup`/`SidebarItem`, `ChartContainer` + `BarChart`
  (the device sparkline is a filled chart), `EmptyState`, and `PageHeader`.
  Views compose these instead of drawing their own rounded rectangles.
- Each section is a `SectionScaffold`: a 220pt rail inside the sheet beside one
  scrolling detail. The page title (34pt serif) is the first line of the scroll,
  followed by the detail; there is no separate title band. The main sidebar has
  a 44pt header (traffic lights, sidebar toggle, learning indicator), then the
  five navigation rows, a hairline, and the Task list. A `SourceGroupHeader`
  carries the count or the group action (Browse, Add); a detail opens with
  `DetailHeader` — sentence-case eyebrow, serif title, optional trailing reading
  (address, score, temperature, diff stat) — followed by the item's cards and
  any supporting panels. New task is the chat surface and has no rail.
- Scrollbars: vertical `ScrollView`s use `PurpleScrollBar`, a 4pt trackless
  amethyst thumb with no outline and no gutter. It floats over the trailing
  edge (9pt drag target), follows the clip bounds, and passes wheel events
  through; native indicators stay hidden. Horizontal chip strips keep the
  system indicator.
- Glass: the window content backdrop is `NSVisualEffectView`
  (`.underWindowBackground`, `.behindWindow`) over `Theme.windowGlass`
  (charcoal at 10% light / 55% dark); the window is non-opaque, so other apps
  and the desktop show through the blur. The sidebar is a `.sidebar` vibrancy
  panel under `Theme.sidebarGlass` (`#16171A` at 5% light / 30% dark); the
  content sheet is opaque `Theme.panel` with an 8pt gap on the top, trailing
  and bottom edges, so the glass reads around it. The sheet itself has no
  lensing: `glassPanel` is a plain vibrancy fill, and `glassSurface()` /
  `glassCapsule()` are flat card surfaces for the palette, sheets and pills.
  Reduce Transparency falls back to the opaque sidebar and card tokens. The
  sidebar mounts as a layout column (the workspace reflows); the live log
  remains a trailing overlay, clipped inside the sheet.

### Type scale

| Role | Size | Face |
|---|---|---|
| Display / wordmark | 32 / 30 | New York |
| Title (section pages) | 34 | New York |
| Assistant H1 / H2 | 26 / 22 | New York |
| Assistant H3 | 17 | SF Pro semibold |
| Prose | 17 | New York |
| Prompt / input | 16 | SF Pro |
| UI default | 15 | SF Pro |
| Overline (section labels, eyebrows) | 12 | SF Pro semibold |
| Code | 14 / 13 | SF Mono |
| Labels, badges, kbd | 13 / 12 | SF Pro / SF Mono |

The page title is the first line of the sheet's scroll (34pt serif, one line,
scaling down to 80% rather than clipping); the item's 26pt `DetailHeader` is the
second step. There is no separate title band. The wordmark is the only place the
serif is the hero: the New-task landing keeps `A.P.R.I.L.` at 30pt.

The roles do not overlap. `overline` owns the section labels, card eyebrows and
`DetailHeader`'s eyebrow; labels are sentence case (12pt semibold), not tracked
uppercase. `micro` (13) is counts, badges, state words and trailing metadata; it
never carries a sentence. Anything that reads as prose is `ui` (15) at `muted`,
or `prose` (17, New York) in the transcript. The composer's `NSTextView` is 16pt
to match `prompt`, so its placeholder and its text sit on the same baseline.
Section headers are a single serif title: no subtitle line, and no status badge —
a surface that has no route says so once, in its own empty state, instead of
repeating it in the chrome.

- One accent only. Amethyst marks live state, selection, the primary action,
  links, and focus. Status is carried by icon, label, fill weight, and
  inversion — never by hue. Errors and blocked gates use ink, not red. There
  are no decorative gradients; the only gradients are the glass specular
  stroke and two faint neutral light radials behind the workspace that give
  the glass something to refract.
- Motion: `spring(0.34, 0.88)` for layout, `spring(0.26, 0.84)` for overlays, 0.96 press scale at 0.10s.
  Every app animation routes through `Motion.enabled(_:reduce:)`, so Reduce
  Motion makes them instant; the living mark stops. Status dots are static — a
  repeating SwiftUI pulse forced a full-window AppKit drag-region pass every
  frame and cost ~40% CPU while idle, so the live state is carried by the label
  beside the dot instead. In-flight phase dots advance at 1 Hz, and the old
  repeat-forever shimmer was removed for the same reason. The command palette is
  deliberately unanimated — it is keyboard-initiated.

### Accessibility

- WCAG 2.1 AA contrast holds in both appearances: body 10.4:1, muted 7.0:1,
  accent 6.24:1 minimum (light pill); accent glyphs on a fill use `onAccent`
  (white in light, near-black in dark) at 6.86 / 7.73.
- Inputs carry a 1pt `inputBorder` at 3.13:1 or better against both the field
  fill and the card (WCAG 1.4.11).
- Every plain button and row gets a 2pt full-accent focus ring; `AprilButton`
  and `ChromeIconButton` draw their own. Icon-only controls carry
  `accessibilityLabel`; decorative dots are hidden from VoiceOver. Limb
  reachability and MCP enablement use filled/hollow/dotted glyphs plus an
  accessibility value, never colour alone; the selected rail row carries a 2pt
  accent bar in addition to its tint.
- Plain text actions keep a 24pt pointer target via `actionTarget()` (WCAG
  2.5.8); the custom traffic lights are 24pt frames. Page, detail, card and
  source-group titles carry `.isHeader` traits for the VoiceOver rotor; form
  fields have stable labels, the palette results expose a selected trait, and
  the telemetry sparkline carries a samples/latest/range summary.
- Hover-only actions still exist for density, but each has a keyboard path:
  message actions are always visible; session and diff rows expose the same
  actions through a context menu.
- Small icon targets are 24pt (pointer platform); primary controls are 32/36.
- No state is carried by hue alone: device cards print "online"/"offline",
  status chips carry their word, diffs keep `+`/`−`.

---

## Verification

Built and launched on macOS 27 with Swift 6.4.2 / CLT SDK 26.5:

- Release `.app` builds and launches.
- Debug self-check asserts the markdown block parser, persona temperature
  (0.69), the demo "poll nodes" turn, the nav order (New task, Dashboard,
  Learning, Code, 3D), the settings group order, and the type floor.
- Demo mode: New task landing and a transcript, markdown/code/table, tool pills,
  persona gate card, artifact sheet, all five sections, command palette, Quick
  Entry panel, and the Settings pages.
- Live mode against `python3 -m april.cli.main --api`: `/healthz`, sessions,
  tools, MCP list, patterns, `/api/events` subscription; Settings → Body lists the
  mounted limbs and the registration form adds/removes
  through `/api/body` (verified against a loopback HTTP limb: add → probe →
  the agent's `body_read` sees it → delete).
- Light and dark appearances rendered.
- Three-column layout: 240pt sidebar + 220pt section rail + detail. At the
  1120pt minimum the detail keeps 660pt (minus the sheet's 8pt gaps); the
  Settings surface uses 240pt for its sidebar and 760pt max form width.

Not verified in this environment:

- A real model-backed chat turn (the configured endpoint was offline; the app's
  SSE error path is wired but only exercised by code review).
- Real ESP32 telemetry, real MCP servers, and actuation (none exist/wired).
- Multi-display restoration beyond the "fully off-screen" guard.

---

## Extending

1. Add the route in `april/api/app.py` with a test in `tests/test_april_api.py`.
2. Add a decode struct + method in `AprilRuntimeClient`.
3. Load it in `AppState.loadLive()`, and clear the corresponding fixture.
4. Render it; if the route is absent, show an honest empty state.

Do not add fixture data to live mode "just to show the screen". The point of
this client is that live and demo are visibly different.

For a new section: add an `AppSection` case (title, icon; the shortcut derives
from the order), a switch arm in `ContentView`, and the view in
`FeatureTabsView`. The sidebar and the `Navigate` menu are generated from
`allCases`; keep the rail inside the section content.

For a new Settings page: add a `SettingsPage` case (title, icon, group) and a
page in `SettingsView`; the grouped sidebar and the self-check order follow the
enum. The `Keyboard shortcuts` page must be updated with any new key.
