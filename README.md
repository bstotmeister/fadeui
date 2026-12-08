# FadeUI

Auto hide the World of Warcraft UI out of combat for a clean, immersive screen. Each
Blizzard element (action bars, player frame, minimap, chat...) can be shown **Always**,
**In combat**, **Combat/Target**, **Out of combat**, or **Never**, like pressing Alt-Z
but per element and automatic. Each element can also have its own settings in a
**situation**: in a dungeon, a raid or a battleground, on a flight path, or in a city or inn.
Visibility is driven by secure state drivers, so
elements appear and disappear in combat without taint errors, and keybinds keep
working on hidden bars.

## Usage

- `/fadeui` or `/fui` — open the options window
- Keybindings → AddOns → FadeUI — toggle FadeUI (like Alt-Z) or open options
- Addon compartment (minimap) button — left-click toggles, right-click opens options

Drag the grip in the options window's bottom-right corner to make it bigger or smaller, from
75% to 150%, and double-click it to go back to 100%.

## Development

Addon source lives in `FadeUI/`. Link it into your WoW client so changes load on `/reload`:

```sh
scripts/link.sh                # _forever_ (default)
scripts/link.sh _retail_       # or any other flavor folder
```

Set `WOW_DIR` if WoW isn't installed at `/Applications/World of Warcraft` (macOS) or
`C:\Program Files (x86)\World of Warcraft` (Windows, given as WSL sees it, such as
`/mnt/d/Games/World of Warcraft`). On Windows, run it from WSL: the game can't follow a link
into WSL, so the script copies the folder instead. Run it again after each change, then
`/reload`. A copy it made has a `.copied-from` file in it, and is copied over the next time;
any other folder of that name is moved aside first, as on macOS.

To support another addon, add a file for it to `FadeUI/Addons/` and list it in
`FadeUI/Addons/Addons.xml`. `FadeUI/Addons.lua` describes what a file can declare, and
`Addons/Questie.lua` and `Addons/Chattynator.lua` are examples.

## Contributing

Report bugs and request features with the [issue forms](https://github.com/bstotmeister/fadeui/issues/new/choose).
For branches, pull requests, labels, milestones and releasing, see [CONTRIBUTING](.github/CONTRIBUTING.md).
