# Foxlet for Mac

## Get started

**Click the fox at the top center of the display** or press **⌃⇧Space**. You can also use the small fox icon in the menu bar. Right-click that icon to jump to a page, pause clipboard history, or quit.

Choose **Start** on the illustrated card and press **Esc**. Your timer stays visible at the top. Click the fox again to pause or reset it. Small buttons beside the timer open active tools such as the metronome or a waiting agent.

**Find a tool** with **⌘K**. Try “QR”, “JSON”, “timer”, or “palette”. Use the arrow keys to select a result and press Return. Press Esc to clear a search, go back, or collapse the panel.

**Pin** the panel to keep it open when you click another app. Drag a file or folder from Finder onto either the closed fox or the open panel to add it to the Shelf.

**Settings** opens with **⌘,**. Choose your display, starting page, hover behavior, or login preference under General. Appearance has seven presets, four quick tools you can replace, three tab layouts, and seven accent colors. Selecting a preset resets your four quick tools and accent.

## Shortcuts

Inside the panel, **⌘1** through **⌘0** select the ten tabs in their current order. Hover over a tab to see its key. **⌘N** starts a note, **⌘K** searches tools, and **⌘F** focuses the current search in Clipboard or Tools. **⌘W** closes the panel. **⌘Q** quits Foxlet.

**Space** starts or pauses the timer on Home and Focus timer when you are outside a text field.

**⌘J** jumps to a new reply, your last agent chat, or the first connected agent. For a shortcut from other apps, go to **Settings → Shortcuts → Agent chat**. It starts off until you assign a key combination.

From another app, hold **Control and Shift** together and press one of the following keys.

- **Space** opens or closes Foxlet.
- **C** opens tool search.
- **V** opens clipboard history.
- **N** opens Notes.
- **F** opens the Shelf.
- **S** starts a screenshot selection.
- **P** starts the screen color picker.
- **M** opens Focus timer.
- **R** opens the Prompter.
- **K** toggles Keep Awake.

**Change a shortcut** in Settings → Shortcuts. Click the action and press two or more modifier keys together with a letter, digit, or Space. The key names use US keyboard positions. Delete disables one action, Esc cancels, and Reset keys restores the defaults. Pink means a shortcut could not be registered.

## Clipboard

**History starts off.** Click Enable history to capture new copies. Foxlet skips the item that was already on the clipboard. macOS may ask for pasteboard access.

**Keep copies until you delete them.** Turn on **Settings → Privacy → Keep history after quitting**. This saves the current session and future copies on this Mac. Saved history survives restarts with no item count, age or total size limit. Storage grows with use. Copying the same item again moves it to the front and preserves its pin.

**Find a copy** by typing text or an app name, selecting a type, or filtering by pins. Search covers all saved copies. Choose **Show earlier copies** to keep browsing. Use ↑ and ↓ and press Return to copy it back. Press **⌘V** in the destination app.

**Delete a copy** from its **… → Remove from history** menu. The trash button clears all unpinned copies after confirmation, even when a search is active. Pinned copies remain at the top. Pausing capture preserves existing history. Removing a copy leaves the system clipboard and any original files alone.

Foxlet captures text, links, hex colors, images and file references. Individual captures over 12 MiB, images over 24 megapixels and text over 1,000,000 UTF-8 bytes may be skipped. File copies store references, so moving or deleting a file can make it unavailable.

**Privacy** lets you pause collection, exclude apps by name or bundle ID, and choose whether history survives quitting. Separate app names with commas. Common password managers and items marked concealed are skipped when identifiable. App attribution is best effort. Pause collection before copying sensitive information.

Saved history is unencrypted. Turning off **Keep history after quitting** and confirming **Delete** removes all saved copies, including pins. With saving off, new copies stay in memory until you delete them or quit Foxlet. Capture and saving both start off on a new installation.

## Notes and focus

**Notes** saves plain text automatically. Its first line becomes the title. Pin important notes, export a note to the Shelf, or use one as your prompter script.

**Tasks** lets you add, star, edit, complete, filter, and remove items. **Cards** lets you write both sides of a study card, flip it, and track which ones you know.

**Focus timer** includes focus and break presets and a custom countdown. It uses a deadline, so sleep and a relaunch do not reset a running countdown. Completion is displayed the next time Foxlet runs or wakes. The chime can be turned off in General.

**Keep Awake** temporarily prevents idle display and system sleep. It ends on quit. Closing a laptop lid, manually selecting Sleep, and system power protections still apply.

**Up next** reads timed calendar events for the next seven days after you connect. A small countdown appears near the start of an event. Disconnect to clear the in-app list. Foxlet does not edit your calendar.

**Prompter** scrolls your script under the camera. Set the text size and pace. Voice mode uses microphone volume to pause during silence. Background noise can advance the text. No speech transcription or voice file is needed.

## Shelf and captures

**Shelf** stores references to files and folders. Drag a tile into another app, double-click it to open it, or right-click for more actions. Clearing the list keeps the originals. If you move an original in Finder, add it again.

**Screenshot** captures a region, window, or display as a PNG. Choose a delay or copy after saving. **Measure** copies the pixel dimensions of a rectangle. Press Esc to cancel a selection. **Pick color** copies a sampled color in the format you choose.

**Record screen** makes an MP4. Choose an area, a window in the system picker, or the selected display. Pointer and system audio have separate switches. Optionally save the first ten seconds as a silent GIF as well. Click the red timer to bring up recording controls, or right-click the menu bar fox and choose Stop recording.

**Mirror** previews the camera until you leave the tool. **Voice memo** saves a microphone recording as M4A. A recording keeps going when the panel closes. Wait for the save confirmation before quitting.

**Captures** lists screenshots, recordings, and voice memos made with Foxlet. The folder button reveals them in Finder. Removing a tile only removes its entry.

## Creative tools

Use **Shelf → Use files** or search with **⌘K**. The media tools show compatible Shelf files. You can also choose new files. Exports are separate files and leave the originals intact.

**Image tools** resizes the long edge and converts PNG, JPEG, HEIC, or TIFF. Background removal uses Apple Vision to find a foreground subject and exports a transparent PNG. Some images have no detectable subject.

**Video tools** exports MP4 or MOV and can make a short GIF from the beginning of a video. GIFs are silent and fit within 640 pixels on their longest edge.

**PDF tools** combines PDFs and images in the order you choose, or copies embedded text from a readable PDF. Locked documents and PDFs without copying permission are skipped with an error. For text in an image, use the image text recognition action.

**QR code** renders text or a link into a PNG and reads QR codes from images. Check a decoded address before opening it.

**Reference** floats pictures above your work and can cycle through them on a timer. **Palette** keeps recent picks and compares two colors for contrast.

## Text, music and Mac

**Transform** formats JSON and converts text case, URLs, Base64, and Unix time. **Generate** creates UUIDs, passwords, timestamps, and sample text. Generated passwords are marked concealed on copy. Other apps may still read the system clipboard.

**Dictionary** uses the dictionaries available on this Mac. **Translate** uses Apple Translation. The system may ask you to download languages the first time you use a pair.

**Metronome** plays a beat and shows the tempo when the panel is closed. **Tuner** measures pitch through the microphone. **Transpose** shifts chord symbols by semitones.

**Now playing** can load local audio. To control Music or Spotify, open that player and start a track, then connect it in Foxlet. macOS may ask for Automation permission. Disconnect to stop checking that player.

**System stats** shows CPU, memory, and disk measurements. **Battery** shows power information when available. **Speed test** runs Apple’s networkQuality utility only when you start it. The test sends and receives data and can use significant bandwidth.

## Agents

Open **Agents** in the tab bar, or press **⌘0** in the Everyday preset. Choose **Enable bridge** to begin or resume saved connections. The bridge starts off on a clean install and listens only on this Mac.

**Chat in the notch.** Right-click the closed fox or the menu bar fox, choose **Chat with** and pick an agent. You can also click an agent in the Agents tab. Type a message and press **Return** or the arrow. Use **Shift-Return** for a new line. Switch agents in the sidebar without losing drafts. Foxlet starts a separate conversation for each agent and continues it using the session returned by that client. It does not import past conversations or type into another window.

**Keep working** while a reply is on the way. Collapse Foxlet with **⌘W**. Click the bubble beside the fox to reopen the conversation. A dot marks an unread reply. Select text or use the copy button beside a reply or code block. **Esc** returns to the agent list. The arrow in a chat header opens the original app.

**Stop** ends Foxlet’s wait for the local client. The provider may still finish the request. Check there before sending it again. **Edit** puts a failed message back into an empty draft. Foxlet never retries a failed turn automatically.

**New chat** clears the selected draft and messages from Foxlet after confirmation. Foxlet keeps up to 120 recent entries per agent in memory. Quitting or disconnecting clears all chats. Removing a connection clears its chats. Each provider can retain its own history, apply its configured tools and policies, and charge for usage. Clearing Foxlet does not delete provider history.

**Client setup.** Sending uses the selected local command-line client and its own account. A desktop app may be signed in while its terminal client needs a separate login. Sign in through the client. Never paste passwords or access tokens into a message. The activity indicators describe the gateway and hooks. They cannot verify that a model is available.

**Chat modes.** Foxlet asks Hermes for an empty toolset and Codex for a read-only workspace. Claude Code runs with tools disabled. Antigravity uses its sandbox and plan mode. Grok Build chat requires its separate Grok CLI. If your Mac has Foxlet’s private copy, its sign-in command in Terminal is `"$HOME/Library/Application Support/Foxlet/Clients/grok" login`. A standalone Cursor installation supports activity only.

**Hermes profiles** appear on the left. Choose **Manage → Hermes → Add profiles** while the local gateway is running. Foxlet checks which profiles it serves and asks its private socket for activity counts. No plugin, prompt or change to Hermes settings is required. Use **Refresh profiles** after adding or retiring a profile in Hermes.

**Online** means the gateway answered for that profile. **Working** counts active work. **Needs input** means you should open Hermes to answer an existing request there. A missing reply shows Offline. Short jobs can finish between readings. Returning to idle does not tell Foxlet whether a job succeeded.

**Coding agents** appear on the right. Choose **Connect an agent** or **Manage**, select a coding client and use **Add status hooks**. This changes that client's local user settings and backs up an existing file. **Hooks installed** confirms the entries on disk. A new event confirms that the client used them. Review your client's trust prompts and start a fresh session if needed.

**Activity** shows recent status changes in memory. Running and waiting counts are also available on the compact fox. Clear activity removes inactive entries. It does not stop agent work.

**Codex usage** works independently of hooks. Click Read limits for a one-time request through the installed [Codex app server](https://developers.openai.com/codex/app-server/). The CLI may contact OpenAI with its signed-in account. Percentages show usage, with the time windows and reset dates supplied by the account. Refresh manually or press Clear to discard the reading. Foxlet does not ask for a password or API key.

**Client settings** depend on the exact helper path. Install Foxlet in its permanent location first. To change locations, remove managed connections before moving and add them again afterward. Use **Copy JSON** for a manual setup. Merge entries carefully and avoid adding a second copy of a command.

- [Codex hooks](https://developers.openai.com/codex/hooks/) use `~/.codex/hooks.json`. Open **/hooks** in the Codex CLI and review Foxlet’s UserPromptSubmit, Stop and Interrupt entries. **Manage → Codex → Check trust** asks the installed CLI to list hooks once. It never grants trust. Remote environments may use different hooks.
- [Claude Code hooks](https://code.claude.com/docs/en/hooks) use `~/.claude/settings.json`. Your workspace trust and settings still apply.
- [Grok Build and Cursor hooks](https://docs.grok.com/build/agents-window/hooks) use `~/.cursor/hooks.json` for the local Agents Window. The terminal client has a separate format.
- [Antigravity hooks](https://antigravity.google/docs/hooks/) use a named status entry in `~/.gemini/config/hooks.json`.

**Default hooks show activity.** The helper reads each new event on standard input and forwards the client, session identifier, project label and status over a local Unix socket. It drops prompts and response text. It does not run tools, send a reply, or make decisions. Optional tool names, approvals and follow-ups require the manual JSON options.

**Include approval requests** is optional for Codex and Claude Code. The requested operation and working directory can contain sensitive data. Check the full input against the originating session. Allow once requires a second click. Defer, timeout, or disconnect leaves the decision to the client.

**Offer a follow-up** is optional for Codex, Claude Code, and Cursor. It can hold a completed turn for up to 45 seconds. If the client supplies the final message, Foxlet displays it in memory. Send returns the text you typed to the client as an instruction. Finish or timeout sends no instruction. Follow-ups are limited to the first stop of a turn.

Choose **Terminal** for examples using the bundled helper. A local `status` command displays activity, `ask` waits for typed input, and `done` marks the session complete. The caller receives the reply, so use only trusted scripts.

**Disconnect** stops polling, clears activity and chats, and closes the socket. Saved connections stay available. To remove an integration first choose **Manage → client → Remove**. Foxlet removes only unchanged entries it added. Remove any manually installed or customized hooks directly in the client.

## Files and privacy

Open **Settings → Privacy → Local files** to find `~/Library/Application Support/Foxlet`.

- `Library.json` contains notes, tasks, cards, your script, timer state, palette, and file references.
- `History.sqlite3` holds saved clipboard history. Foxlet imports and verifies an older `History.plist` before removing it.
- `Captures` and `Exports` hold generated files.
- `Connections.json` contains saved agent names and which status hooks Foxlet added.
- `Agent Backups` holds private copies of settings files changed through setup. They may include sensitive settings. Keep them private and remove unneeded copies after review.
- `Bridge` contains a local socket while the agent connection is enabled.
- `Chat Workspaces` gives each local client its own working directory. A provider can create its own files here or in its own storage.
- `Clients` may hold the optional Grok command-line client on this Mac.

Foxlet has no separate account, analytics, or cloud sync. Agent chat and usage requests can contact the provider through the installed client. Files are stored locally without extra encryption. Back them up as you would other personal files. Quit before copying a library between Macs. Original files on the Shelf need to be backed up separately.

**Review permissions** in System Settings → Privacy & Security. Camera, microphone, calendar, screen recording, clipboard, and playback access depend on the features you choose. If you deny access, you can still use the remaining tools.

**Remove Foxlet** by removing managed and manual hooks, disabling Open at login, quitting from the menu bar, and moving the app to Trash. The library stays in place. Back up files you want to keep before removing that folder.
