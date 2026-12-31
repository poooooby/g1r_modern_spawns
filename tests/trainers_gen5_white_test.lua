-- Standalone: luajit mods/modern_spawns/tests/trainers_gen5_white_test.lua (needs White imported).
-- trainers_gen5_test.lua on White.
_G.MS_GEN5_VERSION = "white"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/trainers_gen5_test.lua")
