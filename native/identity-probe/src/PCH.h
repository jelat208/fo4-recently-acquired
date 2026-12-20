#pragma once

// The helper and the layout check need the same engine definitions.
// ContainerMenu resolves a visible inventory entry to its native stacks.
#include <F4SE/F4SE.h>
#include <RE/B/BGSInventoryInterface.h>
#include <RE/B/BGSInventoryItem.h>
#include <RE/C/ContainerMenu.h>
#include <RE/T/TESBoundObject.h>
#include <RE/U/UI.h>
#include <Scaleform/G/GFx_FunctionHandler.h>
#include <Scaleform/G/GFx_Movie.h>
#include <Scaleform/G/GFx_Value.h>

#include <cmath>
#include <cstdint>
#include <limits>
#include <optional>
#include <string_view>
#include <vector>
