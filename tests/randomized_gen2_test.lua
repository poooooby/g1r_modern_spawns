-- Standalone: luajit mods/modern_spawns/tests/randomized_gen2_test.lua (from the gen1recomp root).
-- randomized_test.lua on Crystal.
_G.RANDOMIZED_GAME = "crystal"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/randomized_test.lua")
