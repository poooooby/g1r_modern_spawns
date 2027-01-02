-- Standalone: luajit mods/modern_spawns/tests/randomized_red_test.lua (from the gen1recomp root).
-- randomized_test.lua on Red.
_G.RANDOMIZED_GAME = "red"
dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/randomized_test.lua")
