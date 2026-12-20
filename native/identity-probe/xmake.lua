set_xmakever("3.0.0")
set_project("NewInventoryIdentityProbe")
set_version("0.1.1")
set_languages("c++23")
set_arch("x64")
add_rules("mode.debug", "mode.releasedbg")
-- Map the source root to a relative path in compiler output.
add_cxxflags("/pathmap:" .. path.absolute("../..", os.scriptdir()) .. "=.", {force = true})
add_cxxflags("/experimental:deterministic", {force = true})

-- Use the bundled CommonLibF4 revision pinned in dependencies.json.
-- Build into the output folder so compiling leaves the game installation alone.
includes("../../references/commonlibf4-native-research")

target("NewInventoryIdentityProbe", function()
    set_kind("shared")
    set_default(true)
    add_deps("commonlibf4")
    add_files("src/main.cpp")
    set_pcxxheader("src/PCH.h")
    set_warnings("allextra")
    set_runtimes("MD")
    set_targetdir("../../build/native-identity-probe/bin")
    set_objectdir("../../build/native-identity-probe/obj")
    add_defines("WIN32_LEAN_AND_MEAN", "NOMINMAX")
    -- Keep only the symbol filename in the DLL debug directory.
    add_shflags("/PDBALTPATH:NewInventoryIdentityProbe.pdb", {force = true})
end)

-- Optional compile-only check for the ContainerMenu layout. This object
-- does not link into the F4SE plugin.
target("NewInventoryLayoutCheck", function()
    set_kind("object")
    set_default(false)
    add_deps("commonlibf4")
    add_files("src/layout.cpp")
    add_cxxflags("/d1reportSingleClassLayoutContainerMenu", {force = true})
    set_objectdir("../../build/native-identity-probe/layout-obj")
end)
