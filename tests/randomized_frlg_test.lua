-- Standalone: luajit mods/modern_spawns/tests/randomized_frlg_test.lua (from the gen1recomp root).
-- randomized_test.lua on FireRed.
_G.RANDOMIZED_GAME = "firered"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/randomized_test.lua")
