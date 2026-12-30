-- Standalone: luajit mods/modern_spawns/tests/trainers_gen4_ss_test.lua (needs SoulSilver imported).
-- trainers_gen4_test.lua on SoulSilver's own trainer data.
_G.MS_GEN4_VERSION = "soulsilver"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/trainers_gen4_test.lua")
