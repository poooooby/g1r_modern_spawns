// Parity check for the web spawn finder (dev tool, not shipped): runs the page's own engine
// (site/finder.js: WoobleSpawns' Lua in wasmoon, Lua 5.4 in WebAssembly, the same build the
// browser loads) over the snapshot from tools/web/export.lua and compares every line with the
// real mod's exports.encounters, which export.lua wrote to out/<game>_expected.txt.
//
//   cd tools/web && npm install && node parity.mjs [game ...]     (no game, or all: every game)
//
// WebAssembly does the same maths in every browser, so a pass here holds for the page.
import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";
import wasmoon from "wasmoon";
import { createFinder } from "./site/finder.js";
import { syncIgnore } from "./ignore.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const modRoot = path.resolve(here, "..", "..");
const ALL = ["red", "blue", "yellow", "gold", "silver", "crystal", "firered", "leafgreen", "ruby", "sapphire", "emerald"];
const args = process.argv.slice(2);
const games = args.length === 0 || args[0] === "all" ? ALL : args;

const readText = (rel) => readFile(path.join(modRoot, rel), "utf8");
// one engine for every game, as the page keeps one while the player switches
const finder = await createFinder({ LuaFactory: wasmoon.LuaFactory, readText });
let failed = 0;
for (const game of games) {
  const t0 = performance.now();
  const info = await finder.loadGame(game);
  const tLoad = performance.now() - t0;
  const expected = (await readText(`tools/web/out/${game}_expected.txt`)).split("\n").filter(Boolean);
  const got = [];
  let slowest = 0;
  for (const c of info.cases) {
    // "N" is GEN 1-N; a list ("9,10" with GENERATION X, "1,3,6" CUSTOM) is just those
    const gens = c.gen.includes(",") ? c.gen.split(",").map(Number) : Array.from({ length: Number(c.gen) }, (_, i) => i + 1);
    const t = performance.now();
    await finder.build({ seed: c.seed, mode: c.mode, generations: gens, timeOfDay: c.tod });
    slowest = Math.max(slowest, performance.now() - t);
    const key = [c.seed, c.mode, c.gen, c.tod, c.period ?? "-"].join(":");
    if (process.env.VERBOSE) console.log(key, ((performance.now() - t) / 1000).toFixed(2) + "s");
    const text = await finder.lines(c.period ?? null, key);
    if (text) got.push(...text.split("\n"));
  }
  let bad = 0;
  for (let i = 0; i < Math.max(got.length, expected.length); i++) {
    if (got[i] !== expected[i]) {
      bad++;
      if (bad <= 4) console.log(`  differs at line ${i + 1}:\n    game ${expected[i]}\n    web  ${got[i]}`);
    }
  }
  console.log(`${game}: ${info.cases.length} cases, ${expected.length} lines; wasmoon (Lua 5.4): ` +
    (bad === 0 ? "identical" : `${bad} lines differ`) +
    ` (load ${(tLoad / 1000).toFixed(1)}s, slowest build ${(slowest / 1000).toFixed(1)}s)`);
  if (bad) failed++;
}
await syncIgnore(); // out/ and node_modules/ stay out of the package
process.exit(failed === 0 ? 0 : 1);
