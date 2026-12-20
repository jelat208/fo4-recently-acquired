# Recently Acquired - NEW Inventory Tab

Recently Acquired adds a **NEW** tab under **INV** in the Fallout 4 Pip-Boy. It shows what you've picked up recently, how many you picked up and how long ago. Item actions use the carried stack, so check the quantity when dropping items.

This repository contains the source for the **FallUI edition, version 1.0.3**. For the installer, requirements and the separate Vanilla Pip-Boy edition, see [Recently Acquired on Nexus Mods](https://www.nexusmods.com/fallout4/mods/111672).

## What's in 1.0.3

This update fixes the freeze and missing or garbled label when using Z to sort on NEW. With FallUI's table columns turned off, press Z to sort by item name. Press it again to restore the original order. Other inventory tabs keep their usual sorting.

The fix was tested on Fallout 4 1.11.240. On Old Gen 1.10.163, the installer includes only the Pip-Boy tab. That setup still needs an in-game test.

## Working with the source

Start with [BUILDING.md](BUILDING.md) for the build tools and commands. [INSTALLER.md](INSTALLER.md) explains which player script to use for each installation option. Both options share the same light plugin, `RecentlyAcquired.esp`, supplied in the installer.

| Folder | Contents |
| --- | --- |
| [source](source) | Papyrus scripts for tracking recent items and handling inventory menus |
| [ui/pip-boy](ui/pip-boy) | Pip-Boy tab, inventory actions and sorting |
| [ui/transfer](ui/transfer) | ALL and NEW controls for container transfers |
| [native/identity-probe](native/identity-probe) | Optional F4SE helper for Container Transfer on 1.11.240 |
| [mcm](mcm) and [fomod](fomod) | Mod Configuration Menu settings and installer options |

The file checksums cover [Pip-Boy only](pip-boy-only-game-file-sha256.json) and [Pip-Boy with Container Transfer](game-file-sha256.json). The source for the helper's dependencies is included in [references](references) and [third-party-source](third-party-source). See the [third-party notices](THIRD-PARTY-NOTICES.txt) and [licenses](licenses) for the applicable terms and exceptions.
