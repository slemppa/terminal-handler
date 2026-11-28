# Terminal Handler

Run Claude Code on your Mac from your iPhone. Talk to it, approve what it wants to do, and see and control the Mac's screen, without opening a remote desktop app or a single port to the internet.

At the desk, the same app is a small floating island that keeps you on top of every [Ghostty](https://ghostty.org) terminal and every [Claude Code](https://claude.com/claude-code) session you have open.

- **Jarvis:** a headless Claude Code session on your Mac that you talk to instead of a terminal. Speak or type a command on the phone (or say "Hey Siri, Jarvis"), and the Mac does the work and reports back.
- **Approve from the phone:** every question the island holds, from Jarvis or any Claude session in Ghostty, is listed in the app under *Odottaa sinua*. Answer *Salli* (Allow), *Kiellä* (Deny) or pick an `AskUserQuestion` option there or in the island, whichever is closer. Each card shows the exact command, the folder, the diff of an edit and any host the command connects to.
- **Bound to what you saw:** an answer counts only while the repo is on the same branch and commit as when the question arrived. If it moves, the question goes back to Claude's own prompt in the terminal and the phone tells you why.
- **The Mac's screen on the phone:** tap to click, long-press to right-click, scroll, drag and type with the iPhone keyboard (dictation included).
- **Private by design:** the phone reaches the Mac over [Tailscale](https://tailscale.com) with `tailscale serve`, so only your own devices can connect. Every request needs an API key, and screen control is off until you turn it on.
- **The island at the desk:** one dot per terminal shows which Claude is waiting for you, and you answer permission requests and `AskUserQuestion` prompts straight from it.

> The UI is currently in Finnish. Pull requests for localization are welcome.

## Requirements

- macOS 26 or later
- Ghostty 1.4 or later (uses its AppleScript dictionary)
- Claude Code with hooks (tested with 2.1.x)
- Xcode / Swift 6.2+ toolchain to build
- For remote use: Tailscale on the Mac and the iPhone, and an Apple developer account to install the iPhone app

## Install on the Mac

```sh
git clone https://github.com/slemppa/terminal-handler.git
cd terminal-handler
scripts/bundle.sh          # builds, signs (Apple Development identity if found, else ad-hoc) and installs ~/Applications/TerminalHandler.app
open ~/Applications/TerminalHandler.app
mkdir -p ~/Jarvis          # Jarvis's working folder; add a CLAUDE.md here to give it instructions
```

On first launch:

1. macOS asks for permission to control Ghostty. Allow it.
2. Right-click the island → **Asenna Claude-hookit…** (*Install Claude hooks*). You see exactly what is added to `~/.claude/settings.json`; a backup is written first and your existing hooks are kept. Restart running Claude sessions to pick them up.

Remove the hooks from the same menu.

## Set up the phone

1. **Tailscale:** sign in on the Mac and the iPhone with the same account, and turn on MagicDNS and HTTPS Certificates in the Tailscale admin console. Then, on the Mac:

   ```sh
   tailscale serve --bg 8765
   tailscale serve status     # shows your address, e.g. https://my-mac.tail1234.ts.net
   ```

   Never use `tailscale funnel`: it would put Jarvis on the open internet.

2. **Build the iPhone app:**

   ```sh
   brew install xcodegen
   cd iOS
   JARVIS_TEAM_ID=<your Apple team id> ./generate.sh   # optional: JARVIS_BUNDLE_ID=com.you.jarvis
   open JarvisPhone.xcodeproj                         # pick your iPhone, press ⌘R
   ```

3. **Connect:** copy the API key from the island (right-click → Jarvis → **Kopioi API-avain**) and enter it in the app's settings together with the address from `tailscale serve status`.

4. **Screen control (optional):** right-click the island → Jarvis → **Salli ruudun ohjaus puhelimesta**, and allow Screen Recording and Accessibility when macOS asks. While the phone is watching, the island shows a red phone badge and macOS shows its own recording indicator. Turn it off from the same menu.

No iPhone app? A Siri Shortcut works too. Full setup, the Shortcut and the HTTP API: [`docs/jarvis-puhelin.md`](docs/jarvis-puhelin.md) (Finnish).

### "Tell me when it's done" notifications

For long jobs (a build, an overnight Claude task), `th-notify` pushes a notification to your phone:

```sh
scripts/setup-notify.sh                      # once: ntfy server, Tailscale port, secret topic, ~/.local/bin/th-notify
th-notify "Build finished"
th-notify -t "Overnight task" -p high "Done: 12 tickets"
npm run build; th-notify "Build exited with $?"
```

Then install the [ntfy](https://ntfy.sh) app on the iPhone and subscribe to the server and topic the script prints. The ntfy server runs on your Mac (`127.0.0.1:2586`, reachable only over your tailnet), so message text never leaves it: iOS only lets apps with Apple's push key wake a phone, so ntfy.sh relays a wake-up carrying a message id, and the app fetches the text from your Mac. This works with a free Apple developer account.

To have Claude do it, add a line like this to `~/.claude/CLAUDE.md`: *When I ask to be notified when something is done, run `th-notify "<one-line result>"` as the last step.*

### What is safe to expect

- Jarvis listens on `127.0.0.1:8765` only. `tailscale serve` forwards your tailnet to it; nothing else can reach it.
- Every phone request needs the API key, and browser requests are refused. With screen control on, the key gives full mouse and keyboard control of the Mac, so keep it private.
- From the phone, Jarvis runs in Claude Code's `default` permission mode, so anything outside `~/Jarvis`'s allow list asks you first. On the Mac it runs in `auto` mode. Change them with `defaults write fi.slemppa.TerminalHandler jarvisRemotePermissionMode <mode>` and `jarvisPermissionMode <mode>`.
- While you are at the Mac, a question for the terminal you are looking at goes straight to that terminal, as before. After 2 minutes without keyboard or mouse input, or while the phone is watching the screen, it is held for the island and the phone instead.
- `defaults write fi.slemppa.TerminalHandler jarvisRemoteApprovals -bool false` keeps the phone to Jarvis's own questions.
- `defaults write fi.slemppa.TerminalHandler jarvisRemoteEnabled -bool false` turns off every phone route.

## At the desk

### The island

- **One dot per terminal:** orange = Claude is waiting for you, blue = Claude finished its turn, green = Claude is working, dim green = some other command is running, grey = idle.
- **Hover to expand:** see each terminal's repo, git branch and what it is doing. Click a row to jump straight to that Ghostty tab.
- **Answer Claude from the island:** permission requests (Allow / Deny) and `AskUserQuestion` multiple-choice questions pop open the island with a sound and a notification.
- **The question follows you:** if you go to the terminal yourself (or click *Open window ↗*), the question is handed back to Claude's own prompt.
- **Drag it anywhere.** It floats above all apps and Spaces and remembers its position.
- **Never gets in Claude's way:** if the app isn't running, hangs, or is quit mid-question, Claude carries on exactly as without it (the hook gives up after 3 s without an acknowledgement, and held questions are returned after 30 min).

### Jarvis on the Mac

Dictate with [FluidVoice](https://github.com/altic-dev/FluidVoice)'s Command Mode, which Terminal Handler serves as a local OpenAI-compatible endpoint on `127.0.0.1:8765`. The answer is read aloud with the macOS voice Satu. Notes: [`docs/jarvis-handoff.md`](docs/jarvis-handoff.md).

### Keyboard

- **⌃⌥Space** toggles the list; then **⌘1…⌘9** jumps to a terminal and **Esc** closes it.
- Change the hotkey with `defaults write fi.slemppa.TerminalHandler hotkeyKeyCode -int <keycode>` and `hotkeyModifiers -int <carbon modifiers>`.

## How it works

- `th-hook` is a tiny helper Claude Code runs for its hooks. It finds the TTY of the `claude` process that ran it and forwards the hook payload to the app over a Unix socket in `~/Library/Application Support/TerminalHandler/`.
- The app polls Ghostty over AppleScript for its terminals (id, TTY, working directory) and joins them to Claude sessions by TTY. Git repo and branch are read straight from `.git`.
- Blocking hooks (`PermissionRequest`, `PreToolUse` for `AskUserQuestion`) are held until you answer in the island, or released with no output so Claude shows its normal prompt.
- The phone long-polls `/jarvis/pending` for the island's held questions and answers one with `/jarvis/pending/answer`. The Mac checks the answer against the question, and the repo's branch and commit against the ones recorded when it arrived, before Claude gets it.
- Jarvis runs `claude -p --output-format stream-json` in `~/Jarvis` and keeps resuming the same conversation until it has been idle for 15 minutes. Phone commands are jobs the phone polls for status, prompts and the final answer.
- The phone's screen view is JPEG frames from ScreenCaptureKit, and its taps and keys are replayed on the Mac as CGEvents.

Design notes: [`docs/superpowers/specs`](docs/superpowers/specs).

## Development

```sh
swift test     # THCore: session state, hook protocol, git, settings installer, Jarvis routes
swift build
```

## License

[MIT](LICENSE)
