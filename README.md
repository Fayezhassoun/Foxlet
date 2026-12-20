# Foxlet

A native macOS 15+ utility that lives at the top center of a display. Built in SwiftUI and AppKit with an original fox mark and mountain scene. The panel accounts for the camera on MacBooks and works on external monitors. Local utilities work without a Foxlet account. Optional agent chats use the provider accounts on your Mac.

[Read the user guide](Docs/Guide.md) for all 30 tools, the ten tabs, keyboard controls, local data, and optional integrations.

## Start

Open `Foxlet.app` and click the top-center fox or press **Control Shift Space**. **⌘K** finds a tool. Try searching for “JSON”, “QR”, or “timer”. Drag a file from Finder onto the closed fox to add it to the Shelf.

Right-click the menu bar fox to open the guide or quit. There is no Dock icon. The guide is bundled in the app and works offline.

## Build from source

Use a Mac with full Xcode, a Swift 6 toolchain and a macOS 15 or newer SDK. Select Xcode as your active developer directory. This is a Swift Package with no third-party package dependencies.

```sh
Scripts/build.sh
open dist/Foxlet.app
```

For a universal release, run `Scripts/build.sh --universal`. The app and its command-line helper each contain arm64 and x86_64 slices. The script draws the icon, builds the binaries, assembles the bundle, applies an ad hoc local signature, verifies the signature, and writes `dist/Foxlet.zip`.

Use the bundle when testing. Launching the bare SwiftPM binary bypasses the bundled guide, permission descriptions, helper path, and app identity. Choose a stable location for the app before enabling login or connecting hooks. The build script does not install or launch the app.

`Scripts/package.sh` builds the universal app, validates a newly extracted ZIP, and creates a separate source ZIP and checksums. The release is intended for local use. Public distribution requires a Developer ID signing, entitlement, and notarization workflow.

## Test

```sh
swift test
Scripts/check.sh --render
```

The first command runs unit tests. The second runs unit tests, packages the debug app with a distinct bundle identifier, and launches it for in-process checks and optional view renders. A logged-in graphical Mac session is required for the native checks. Omitting `--render` skips the visual pass.

The checks use an isolated temporary library, a private pasteboard, generated media, and a private test socket. They exercise the panel geometry, shortcuts, all tool routes, timers, storage, QR, PDF, conversions, OCR, helper requests, reply routing, timeouts, and a synthetic Codex usage server. The helper does not execute reviewed commands. No connected agent, live account, or hardware recording permission is needed by these tests.

For an interactive test run, build with `Scripts/build.sh --debug` and launch the QA executable as follows.

```sh
"dist/Foxlet QA.app/Contents/MacOS/Foxlet" --isolated
```

The isolated build skips global key registration and uses temporary state. Manual actions like opening files or requesting the camera still invoke the real macOS services. The release build excludes the test entry points and test socket override.

## Clipboard history

Turn on **Capture new clipboard items** and **Keep history after quitting** in **Settings → Privacy**. Foxlet keeps each saved copy on this Mac until you delete it. There is no item count, age or total size limit. Copying an identical item moves it to the front and preserves its pin. Pausing capture leaves existing copies intact.

Search covers the entire archive. Choose **Show earlier copies** to browse further. Use a copy’s **… → Remove from history** to delete it, or use the trash button to clear all unpinned copies. Turning off persistence asks for confirmation before deleting the entire saved archive, including pins.

Foxlet 1.3 stores saved history in an unencrypted SQLite database in the user’s Application Support folder. On upgrade it imports the old property list in a transaction and checks the contents before removing the old file. The database grows with use. Consider pausing capture for sensitive information and clearing large items if storage gets low. The [guide](Docs/Guide.md#clipboard) explains exclusions and individual copy sizes.

## Agents

Open **Agents** with **⌘0** in the Everyday preset. Enable the local bridge and use **Manage** to add profiles or install status hooks. Select a row, or right-click the closed fox and choose **Chat with** to jump to a specific agent. Press **Return** to send and **Shift-Return** for a new line. **⌘J** returns to the last conversation or opens a new reply. Assign a system-wide key in **Settings → Shortcuts → Agent chat** if desired.

Each agent has an independent draft, one active turn at a time, and an in-memory conversation. Closing the panel keeps the reply running. A compact bubble returns you to an unread chat. **New chat** clears the current thread. Quit or disconnect to clear all Foxlet chats. The provider may retain messages independently and charge for usage.

Chat uses a user-initiated local client process per turn. Messages go through standard input. The first turn creates a separate session. Follow-ups pass only the session ID returned for that route. The client runs in a private folder under `Chat Workspaces`, separate from your projects. Foxlet does not import unrelated sessions, send the clipboard automatically, or grant approvals. Signed-in terminal clients are required. The Grok executable is distributed separately by xAI and is excluded from both archives.

| Destination | Local interface | Chat configuration |
| --- | --- | --- |
| Hermes profiles | `hermes --profile … chat` | One-shot JSON events, explicit empty toolset at session creation |
| [Codex](https://developers.openai.com/codex/noninteractive/) | `codex exec` | Read-only workspace, no subagents |
| [Claude Code](https://code.claude.com/docs/en/headless) | `claude --print` | Tools and slash commands disabled |
| [Antigravity](https://antigravity.google/docs/cli/headless/) | `agy` | Plan mode, sandboxed JSON stream |
| [Grok Build](https://docs.grok.com/build/cli/headless-scripting) | `grok` | Prompt on standard input, explicit session UUID, web search and subagents disabled |

Activity is separate. Hermes uses the local gateway’s read-only, profile-specific `active-work` query. The helper for coding clients uses a same-user socket and verifies the app’s path. Only explicit manual JSON options enable approval or follow-up interaction. The local Grok Build Agents Window uses the Cursor-compatible lifecycle format. Standalone Cursor installations support status only.

Chat tests use synthetic clients in temporary folders. They cover prompt transport, event filtering, cancellation, timeouts, profile separation, resuming, focus, Unicode text, draft switching, unread replies and clearing. Neither `swift test` nor the isolated checks send a prompt to a real provider.

The helper supports the same local setup from Terminal. Run only the commands for the clients you want, using the installed copy of the app.

```sh
helper="$HOME/Applications/Foxlet.app/Contents/Helpers/foxlet-bridge"
"$helper" connect hermes
"$helper" connect codex
"$helper" connect claude
"$helper" connect antigravity
"$helper" connect cursor
"$helper" inspect
```

For a custom label use `connect hermes --default-name NAME`. Use `remove` with a client name to undo managed entries. Existing files are backed up under the local Foxlet application support directory. Installers skip disabled hooks, unfamiliar formats and linked settings files. The Cursor option targets the local Cursor or Grok Build Agents Window. Review the exact commands in each client. In Codex, open `/hooks` and review the three lifecycle handlers. Foxlet has a read-only trust check in **Manage → Codex**.

## Project map

- `Sources/Foxlet` contains the window host, native views and service integrations.
- `Sources/FoxletCore` contains the local models, matching, conversions, audio analysis, hook protocol, and usage parsing.
- `Sources/FoxletBridge` contains the companion command-line executable.
- `Tests/FoxletCoreTests` contains the XCTest suites.
- `Docs/Guide.md` supplies the in-app user guide.
- `Resources/Info.plist` declares the app identity and privacy descriptions.
- `Scripts` contains the build, visual review, validation, and packaging commands.

## Scope and permissions

Clipboard history, disk persistence of copies, login startup, and the agent bridge are optional. An initial launch neither scans chat history nor edits agent configuration. The usage button is separate and sends an explicit, one-time request through a supported local Codex CLI. Hook integration depends on the client version, trust settings, execution environment, and policies.

Foxlet stores its data under `~/Library/Application Support/Foxlet`. It does not provide application-level encryption, cloud sync, analytics, or a licensing service. Speed test, optional language downloads, external players, help links, agent chat, and the optional Codex usage request can use network services.

Live permission-dependent features need separate checks on the target Mac. These include recording, microphone input, camera, Calendar, and playback automation. The teleprompter responds to voice volume. Keep Awake suppresses idle sleep while running and respects system sleep controls.
