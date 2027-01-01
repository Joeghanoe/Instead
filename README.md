# Instead

It's easy to fall into doing things just to distract yourself — mindlessly scrolling YouTube, hunting for a video, moving through the day on autopilot instead of choosing how to spend your time.

**Instead** is not another to-do list. It's a quiet reminder of all the other things you could be doing away from your laptop. The idea is to keep a list with no goals, no checkboxes, and no finish line — just things worth doing for the sake of doing them, rather than to reach some next goal.

## Features

- **Minimal fixed bullet list**: A list of bullet points, fixed in place on your desktop across Spaces.
- **Un-distraction mode**: `youtube.com` matches `youtube.com` and `www.youtube.com`, while ignoring `music.youtube.com` (use `*.example.com` for all subdomains). Supports Safari, Safari Technology Preview, Orion, Chrome, Arc, Brave, Edge, Vivaldi, Opera, Chromium, and Dia.
- **Desktop app triggers**: Watch specific macOS apps (added via Settings → Triggers → Add App…).
- **Worktime & national holidays**: Configure your work hours (default `08:00–17:30`, Mon–Fri) and country holidays (plus custom days off). Each website or app rule can trigger **Always**, **Worktime**, or **Off-hours** (allowed during worktime, nudges on evenings, weekends, and national holidays).

## Install

### Download a Release
Download the latest `Instead-<version>-macos.dmg` from [GitHub Releases](https://github.com/Joeghanoe/Instead/releases) and drag **Instead** into **Applications**.

> **macOS Gatekeeper note:** Releases are ad-hoc signed (not Apple notarized), so macOS may block the first launch with *"Apple could not verify 'Instead'"*. Either open **System Settings → Privacy & Security → Open Anyway**, or run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Instead.app
> ```

### Build from Source
```bash
make install
```

Other handy targets: `make build`, `make test`, `make package`, `make uninstall`.

The first time you switch to a browser while Instead is running, macOS will prompt for **Automation** permission so Instead can read the active tab URL.
