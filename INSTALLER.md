# Source for the optional Transfer installer

The installer uses the files in `fomod` to choose between two player scripts. The plugin, quest script, Pip-Boy movie and MCM config are shared.

The light plugin is `RecentlyAcquired.esp`. Its start-enabled quest uses local FormID `800` and has a player alias.

- `source/pip-boy-only/NewInventoryPlayer.psc` corresponds to the Pip-Boy-only player script. It registers the Pip-Boy and leaves ordinary Transfer alone.
- `source/NewInventoryPlayer.psc` corresponds to the optional player script. It adds the ordinary container lifecycle and connects Transfer to the same recent history. The option also installs `ui/transfer/ContainerRecentProbe.as` compiled as a SWF and the DLL built from `native/identity-probe`.

Both scripts use the same saved declarations. To build either, put only the chosen `NewInventoryPlayer.psc` in the source folder next to `NewInventoryQuest.psc` and use the Papyrus instructions in `BUILDING.md`. `pip-boy-only-game-file-sha256.json` identifies the game files with Transfer off. `game-file-sha256.json` identifies the game files when Transfer is selected.

The FOMOD preselects Transfer on 1.11.240 or 1.11.240.0. Older, newer and unknown versions install Pip-Boy NEW only. The version check controls both wizard visibility and the actual file copy so a saved installer choice cannot add an incompatible DLL. The DLL also checks its runtime when F4SE loads it.
