# Claude Notch

A macOS notch that shows running Claude Code sessions, usage limits and alerts.
Works on Macs without a hardware notch too.

<p align="center"><img src="docs/open.png" width="500" alt="The open notch: both usage limits, four sessions and recent alerts"></p>

| At rest | Waiting for you | Finished |
|---|---|---|
| ![A small see-through pill](docs/pill.png) | ![The notch says a session needs you](docs/needs-you.png) | ![The notch says a session is done](docs/done.png) |

Clawd acts out what your sessions are doing: working, needs you, done and idle.

<p align="center"><img src="docs/clawd.gif" width="500" alt="Clawd hopping, waving, celebrating and sleeping"></p>

## What it does

- By default it rests as a small see-through pill in the menu bar (just below the camera on notched Macs).
- When a session finishes or needs you, the pill grows into a full notch for a few
  seconds to say so, then shrinks back.
- Its outline turns amber while any session is waiting for you, and a soft sound plays
  when one starts waiting. A quieter one plays when a session finishes.
- It also opens briefly when a limit reaches 75% or 90%, and when that limit resets.
- **Click a session** to jump to its Terminal tab. A background session with no tab open
  gets a new one. macOS asks once for permission to control Terminal. In other terminal
  apps, a click brings the app forward, not the exact tab.
- **Hover** to see limits, sessions and alerts. **Right-click** to quit.
- Clawd sits in the menu bar while the app runs. Click him to switch between
  the pill and a full black notch (Clawd, a session
  count or in amber how many need you, and both limits), to turn either
  sound off, to start at login, or to quit.

## Build

Needs macOS 14+, the Xcode Command Line Tools and Claude Code.

```sh
git clone https://github.com/muhammad-sadeed/claude-notch.git
cd claude-notch
./build.sh
open build/ClaudeNotch.app
```

Tests:

```sh
swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

## Connect usage limits

Claude Code only hands the 5-hour and weekly numbers to its
[status line](https://code.claude.com/docs/en/statusline.md), so your status line
script has to pass them on (needs `jq`). After the line that reads stdin
(`input=$(cat)`), add this, with the folder you cloned into:

```sh
printf '%s' "$input" | "$HOME/Projects/claude-notch/save-usage.sh"
```

No status line yet? Set `save-usage.sh` itself as the `statusLine` command in
`~/.claude/settings.json`. The numbers appear after the next reply in any session,
on Pro and Max plans.

## Where the data comes from

- Sessions and alerts: `claude agents --json`
- Limits: `~/Library/Application Support/ClaudeNotch/usage.json`, written by `save-usage.sh`

No network calls, and it never reads your credentials.

## Credits

The resting pill is inspired by [HeyClicky](https://heyclicky.com). Claude and Clawd
belong to Anthropic; this is an unofficial project, not affiliated with or endorsed by them.

## License

[MIT](LICENSE) for the code. It doesn't cover Anthropic's names or mascot.
