-- Standalone: luajit mods/modern_spawns/tests/starter_choice_white_test.lua (needs White imported).
-- starter_choice_bw_test.lua on White.
_G.MS_GEN5_VERSION = "white"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/starter_choice_bw_test.lua")
