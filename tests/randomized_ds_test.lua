-- Standalone: luajit mods/modern_spawns/tests/randomized_ds_test.lua (from the gen1recomp root).
-- randomized_test.lua on HeartGold.
_G.RANDOMIZED_GAME = "heartgold"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/randomized_test.lua")
