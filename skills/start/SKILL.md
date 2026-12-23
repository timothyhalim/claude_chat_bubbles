---
name: start
description: Show the floating session bubbles on the desktop
disable-model-invocation: true
---

Run this with the PowerShell tool. If only Bash is available, wrap it in `powershell.exe -NoProfile -Command`.

```powershell
Start-Process conhost.exe -WorkingDirectory $HOME -ArgumentList '--headless powershell.exe -NoProfile -Sta -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}\bubbles.ps1"'
```

It returns at once and does nothing if the bubbles are already open. Then say the bubbles are open, in one line. On an error, show the error.
