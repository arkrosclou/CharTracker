# CharTracker

All your World of Warcraft 3.3.5a characters, from every account, on one local web page.

CharTracker is a small in-game addon plus a Windows background app. The addon saves character data, the app merges it across accounts and serves a dashboard at http://localhost:8765 that reloads when new data arrives. No server, no registration.

![CharTracker dashboard](docs/screenshot.png)

## Features

- Gold, emblems, Champion's Seals and other currencies, with totals; add your own currency or item rows
- Professions and skill levels
- Daily random heroic and weekly raid quest status, with a countdown to the next reset
- Raid lockouts; the section collapses to eight rows
- Bags and bank contents with item tooltips (open the bank once per character to record it)
- Both talent specs, with one-click links to the [wowsims](https://wowsims.github.io/wotlk/) simulator
- Drag columns and sections to reorder them, right-click a quest or raid cell to mark it
- `/ct` in game prints a short summary of all characters

## Requirements

- Windows 10 or 11
- WoW 3.3.5a with the **English** client (professions and raids are matched by English names)
- Character names in the dashboard link to the Warmane armory

## Installation

1. Close the game.
2. Download `CharTracker-Setup-x.y.z.exe` from [Releases](../../releases/latest).
3. Run it and select your WoW folder (the one with `Wow.exe`).
4. Log in and out once with each character.
5. Open **CharTracker Dashboard** from the Start menu.

Python is not required. The installer is not code-signed, so Windows SmartScreen may warn you: **More info → Run anyway**.

The app starts with Windows. **Stop CharTracker** in the Start menu stops it until the next logon.

`CharTracker-Addon.zip` contains only the addon, for manual installation into `Interface\AddOns`.

## What the addon changes in game

- Expands collapsed headers in the currency and skill lists in order to read them.
- If you already use the Equipment Manager, it creates an **empty equipment set** named after each talent spec that has none. Put gear into it to have it included in the simulator link. Existing sets are never modified.

## Data and privacy

| What | Where |
| --- | --- |
| Database, settings, logs | `%LOCALAPPDATA%\CharTracker` |
| Source data (only read) | `WTF\Account\*\SavedVariables\CharTracker.lua` |
| Shared data for `/ct` (generated) | `Interface\AddOns\CharTracker\Data.lua` |

The database includes character names and **account folder names**. Do not share these files, and check screenshots before posting them.

The server listens on `127.0.0.1` only. The dashboard page loads icons and tooltips from Wowhead and glyph data from GitHub, so those need an internet connection.

Uninstall from Windows settings or the Start menu. Your data is kept unless you choose to delete it.

## Troubleshooting

- **No characters:** check that the addon is enabled, then log out of a character and wait a few seconds.
- **Dashboard does not open:** start it from the Start menu. If port 8765 is taken, one of the next ports is used.
- **Anything else:** see `%LOCALAPPDATA%\CharTracker\logs\app.log`.

## Development

```text
addon/CharTracker/   the WoW addon
dashboard/           dashboard template (HTML, CSS, JS)
src/                 background app: collector, server
installer/           Inno Setup script and build script
```

Run from source (stop the installed app first):

```bat
py src\main.py --open --wow "D:\Games\World of Warcraft"
```

Build the installer (Python 3 and Inno Setup 6 or 7): run `installer\build.bat`. Output goes to `release\`.

Release: push a tag and GitHub Actions builds and publishes it.

```bash
git tag v1.0.0
git push origin v1.0.0
```

The addon has its own version in `CharTracker.toc`.
