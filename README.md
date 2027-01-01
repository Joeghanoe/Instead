# Instead

A minimal macOS Liquid Glass desktop widget that sticks to your desktop and pops over your screen when you open a watched website or app — reminding you of other things you could be doing.

![Instead widget](assets/instead-widget.png)

## Why Instead

It's easy to fall into doing things just to distract yourself — mindlessly scrolling YouTube, hunting for a video, moving through the day on autopilot instead of choosing how to spend your time.

**Instead** is not another to-do list. It's a quiet reminder of all the other things you could be doing away from your laptop. The idea is to keep a list with no goals, no checkboxes, and no finish line — just things worth doing for the sake of doing them, rather than to reach some next goal.

## Features
- **Minimal desktop bullet list**: Just your bullet points in native macOS 26 Liquid Glass, fixed in place on your desktop across Spaces. Press **Return** inside any bullet to add the next one, or click `+` at the bottom.
- **Exact website matching**: `youtube.com` matches `youtube.com` and `www.youtube.com`, while ignoring `music.youtube.com` (use `*.example.com` for all subdomains). Supports Safari, Safari Technology Preview, Orion, Chrome, Arc, Brave, Edge, Vivaldi, Opera, Chromium, and Dia.
- **Desktop app triggers**: Watch specific macOS apps (added via Settings → Triggers → Add App…).
- **Worktime & national holidays**: Configure your work hours (default `08:00–17:30`, Mon–Fri) and country holidays (plus custom days off). Each website or app rule can trigger **Always**, **Worktime**, or **Off-hours** (allowed during worktime, nudges on evenings, weekends, and national holidays).
- **Menu bar app**: Lives cleanly in your top menu bar (`Settings…`, `Reset Position`, `Quit Instead`) with no Dock icon.

## Build & Install

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
cp -R dist/Instead.app /Applications/Instead.app
open /Applications/Instead.app
```

The first time you switch to a browser while Instead is running, macOS will prompt for **Automation** permission so Instead can read the active tab URL.
