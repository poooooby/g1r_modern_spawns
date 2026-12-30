-- Standalone: luajit mods/modern_spawns/tests/gen4_ss_test.lua (needs SoulSilver imported).
-- gen4_test.lua on SoulSilver's own encounter data.
_G.MS_GEN4_VERSION = "soulsilver"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/gen4_test.lua")
