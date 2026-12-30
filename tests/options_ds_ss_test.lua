-- Standalone: luajit mods/modern_spawns/tests/options_ds_ss_test.lua (needs SoulSilver imported).
-- options_ds_test.lua on SoulSilver.
_G.MS_GEN4_VERSION = "soulsilver"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/options_ds_test.lua")
