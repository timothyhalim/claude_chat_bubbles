# Claude bubbles

Floating desktop bubbles for your Claude Code sessions, one bubble each. See which session is working, finished or needs you, and click to open it.

![A chat window next to the strip of session bubbles](screenshot.png)

Needs Windows, Windows Terminal and Claude Code.

## Install

```
claude plugin marketplace add timothyhalim/claude_chat_bubbles
claude plugin install bubbles@claude-bubbles
```

The bubbles open with your next Claude Code session. `/bubbles:start` opens them by hand.

## Use

| Bubble | Meaning |
| --- | --- |
| Spinning yellow ring | Working |
| Red `!` | Needs you |
| Green tick | Finished |
| Coloured outline | Not read yet |

- Click a bubble to open its session. Click it again to hide a background session.
- Drag any bubble to move the strip.
- Right-click the robot in the system tray to lock the strip to a corner of the main screen (**Lock position**) or lay it out vertically or horizontally (**Direction**). Both are remembered. When locked, the `+` sits in the corner and sessions grow away from it, clear of the taskbar.
- `+` starts a new background session in a folder you pick.
- Hover a finished background session and click the x in its corner to close and remove it.
- To quit, right-click the robot in the system tray. Background sessions keep running.

## Auto-start

On by default, so the bubbles come back with the next session after you quit them. To stop that, turn off "Open automatically" in `/config`.

## Without the plugin

```
conhost.exe --headless powershell.exe -NoProfile -Sta -ExecutionPolicy Bypass -File C:\path\to\bubbles.ps1
```

Put a shortcut to that command in the Startup folder (`shell:startup`) to open the bubbles at sign-in.

## Notes

- Everything stays on your computer. It runs the `claude` command and reads session files in `~/.claude` to tell when a turn is over. Those files are internal to Claude Code, so an update can break this.
- Run the self-check with `powershell -ExecutionPolicy Bypass -File bubbles.ps1 -Test`.

## License

MIT
