-- Standalone: luajit mods/modern_spawns/tests/gen5_white_test.lua (needs White imported).
-- gen5_test.lua on White's own encounter data.
_G.MS_GEN5_VERSION = "white"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/gen5_test.lua")
