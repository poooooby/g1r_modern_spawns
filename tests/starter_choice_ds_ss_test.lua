-- Standalone: luajit mods/modern_spawns/tests/starter_choice_ds_ss_test.lua (needs SoulSilver imported).
-- starter_choice_ds_test.lua on SoulSilver.
_G.MS_GEN4_VERSION = "soulsilver"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/starter_choice_ds_test.lua")
