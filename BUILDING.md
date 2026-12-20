# Building the 1.0.3 sources

`game-file-sha256.json` lists the SHA-256 digests for the 1.0.3 game files with Container Transfer enabled. The Pip-Boy-only install has its own list in `pip-boy-only-game-file-sha256.json`.

## Native Transfer helper

Use Windows x64, Microsoft C++ Build Tools with a Windows SDK, and Xmake 3.1.2. Run these commands from the repository root.

```text
xmake f -P native/identity-probe -m releasedbg -y
xmake b -P native/identity-probe NewInventoryIdentityProbe
```

The target writes `build/native-identity-probe/bin/NewInventoryIdentityProbe.dll`. The Xmake project uses the bundled CommonLibF4 and CommonLib Shared trees and requests spdlog v1.16.0. The corresponding spdlog source tree is under `third-party-source/spdlog-1.16.0`. `native/identity-probe/dependencies.json` records the exact pins. Different compiler and SDK builds can produce different binary bytes.

## Papyrus and Scaleform

`source/` contains the player and quest scripts. Compile them with the Fallout 4 Creation Kit Papyrus compiler and the game and F4SE script declarations. Use the matching `Institute_Papyrus_Flags.flg`.

`ui/pip-boy/` and `ui/transfer/` contain the two ActionScript bridges. Compile `NewInventoryTabBridge.as` and `ContainerRecentProbe.as` separately with Apache Flex 4.16.1, using each folder as its source path. The original builds targeted Flash Player 11.1, SWF version 15, with optimization enabled and debugging disabled.

`mcm/config.json` is the editable settings file. Its save binding uses quest form `RecentlyAcquired.esp|800`. The ESP in the installer contains the existing start-enabled quest and its player alias. The game, F4SE and third-party UI mods supply the runtime interface assets and compiler imports.

## Rebuild the interface files

With the Flex SDK on your path, run the following commands from the repository root. Replace `PLAYERGLOBAL_PATH` with the path to the Flash Player 11.1 `playerglobal.swc` file.

```text
mxmlc -load-config= -compiler.external-library-path="PLAYERGLOBAL_PATH" -compiler.source-path=ui/pip-boy -target-player=11.1 -swf-version=15 -debug=false -optimize=true -output=NewInventoryTabBridge.swf ui/pip-boy/NewInventoryTabBridge.as
```

Both installation options use `Interface/NewInventoryTabBridge.swf`. If you also want Container Transfer, build `Interface/ContainerRecentProbe.swf` with this command.

```text
mxmlc -load-config= -compiler.external-library-path="PLAYERGLOBAL_PATH" -compiler.source-path=ui/transfer -target-player=11.1 -swf-version=15 -debug=false -optimize=true -output=ContainerRecentProbe.swf ui/transfer/ContainerRecentProbe.as
```

Flex may warn about `!reader` in `NativeContainerIdentity.as`. This check tests whether the helper callback is available before the code calls it with the player inventory.

The compiler records the build time in each movie, so a rebuild can have a different SHA-256 digest. See [INSTALLER.md](INSTALLER.md) for the two Papyrus source layouts.
