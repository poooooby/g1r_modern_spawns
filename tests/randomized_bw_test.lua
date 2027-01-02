-- Standalone: luajit mods/modern_spawns/tests/randomized_bw_test.lua (from the gen1recomp root).
-- randomized_test.lua on Black.
_G.RANDOMIZED_GAME = "black"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/randomized_test.lua")
