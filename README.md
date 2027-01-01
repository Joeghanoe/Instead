# Instead

A minimal macOS Liquid Glass desktop widget that sticks to your desktop and pops over your screen when you open a watched website or app — reminding you of other things you could be doing.

## Features
- **Minimal desktop bullet list**: Just your bullet points in native macOS 26 Liquid Glass, fixed in place on your desktop across Spaces. Press **Return** inside any bullet to add the next one, or click `+` at the bottom.
- **Exact website matching**: `youtube.com` matches `youtube.com` and `www.youtube.com`, while ignoring `music.youtube.com` (use `*.example.com` for all subdomains). Supports Safari, Safari Technology Preview, Orion, Chrome, Arc, Brave, Edge, Vivaldi, Opera, Chromium, and Dia.
- **Desktop app triggers**: Watch specific macOS apps (added via Settings → Triggers → Add App…).
- **Worktime & national holidays**: Configure your work hours (default `08:00–17:30`, Mon–Fri) and country holidays (plus custom days off). Each website or app rule can trigger **Always**, **Worktime**, or **Off-hours** (allowed during worktime, nudges on evenings, weekends, and national holidays).
- **Menu bar & Settings**: Access Settings (`⌘,`), Reset Position, and Quit (`⌘Q`) from the macOS menu bar or status bar icon.

## Build & Run

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open dist/Instead.app
```

The first time you switch to a browser while Instead is running, macOS will prompt for **Automation** permission so Instead can read the active tab URL.
