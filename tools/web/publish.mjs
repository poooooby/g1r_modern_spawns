// Copies the spawn finder into the WoobleDex Pokédex site (GitHub Pages serves national_dex_gen3's
// docs/), as docs/spawns/: the full finder page, the MAP tab the Pokédex imports, WoobleSpawns'
// own Lua for the engine, each game's snapshot from tools/web/out/ and wasmoon (MIT, vendored so
// the page never depends on a CDN). Nothing is committed or pushed: that is a separate step.
//
//   cd tools/web && node publish.mjs [path to national_dex_gen3]     (default: ../../../national_dex_gen3)
//
// Run export.lua for every game and `node parity.mjs all` first: the page runs whatever is in out/.
// The folder is rewritten whole each time (only if it is ours: it holds a .woobspawns marker), and
// every file in it is listed in a managed block of national_dex_gen3/.modkitignore, because modkit
// only skips exact paths and the site must never ship inside WoobleDex's mod package.
import { cp, mkdir, readFile, readdir, rm, stat, writeFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";
import { SOURCES } from "./site/finder.js";
import { syncIgnore } from "./ignore.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const modRoot = path.resolve(here, "..", "..");
const dexRoot = path.resolve(process.argv[2] || path.join(modRoot, "..", "national_dex_gen3"));
const dest = path.join(dexRoot, "docs", "spawns");
const GAMES = ["red", "blue", "yellow", "gold", "silver", "crystal", "firered", "leafgreen", "ruby", "sapphire", "emerald"];
const MARK = ".woobspawns";

if (!existsSync(path.join(dexRoot, "docs", "pokedex", "index.html"))) {
  console.error("not a WoobleDex checkout (no docs/pokedex/index.html): " + dexRoot);
  process.exit(1);
}
if (existsSync(dest)) {
  if (!existsSync(path.join(dest, MARK))) {
    console.error(dest + " exists and isn't the finder's: not touching it");
    process.exit(1);
  }
  await rm(dest, { recursive: true });
}
await mkdir(dest, { recursive: true });

const copy = async (from, to) => { await mkdir(path.dirname(path.join(dest, to)), { recursive: true }); await cp(from, path.join(dest, to)); };

// the pages and their modules (paths.js is the site's own, below)
for (const f of ["index.html", "finder.js", "spawns.js", "spawns.css", "maptab.js"]) await copy(path.join(here, "site", f), f);
// the engine's Lua, at the same relative paths finder.js asks for
for (const rel of Object.values(SOURCES)) await copy(path.join(modRoot, rel), path.join("engine", rel));
// the snapshots (served as text, so GitHub Pages compresses them)
const missing = [];
for (const g of GAMES) {
  const f = path.join(here, "out", g + ".lua");
  if (existsSync(f)) await copy(f, path.join("games", g + ".txt")); else missing.push(g);
}
// wasmoon, with its licence
const wm = path.join(here, "node_modules", "wasmoon");
await copy(path.join(wm, "dist", "index.js"), "vendor/wasmoon.js");
await copy(path.join(wm, "dist", "glue.wasm"), "vendor/glue.wasm");
await copy(path.join(wm, "LICENSE"), "vendor/wasmoon-LICENSE.txt");

const manifest = JSON.parse(await readFile(path.join(modRoot, "manifest.json"), "utf8"));
await writeFile(path.join(dest, "paths.js"), `// Where the spawn finder's files are on the WoobleDex site. Written by WoobleSpawns'
// tools/web/publish.mjs (WoobleSpawns ${manifest.version}); don't edit here, publish again.
const here = new URL(".", import.meta.url);

export const PATHS = {
  engineRoot: new URL("./engine/", here),
  snapshot: (game) => new URL(\`./games/\${game}.txt\`, here),
  wasmoonJs: new URL("./vendor/wasmoon.js", here),
  wasmoonWasm: new URL("./vendor/glue.wasm", here),
  finder: new URL("./", here).href,
  pokedex: new URL("../pokedex/", here).href,
  spawnsCss: new URL("./spawns.css", here),
};
`);
await writeFile(path.join(dest, MARK), "Published by g1r_modern_spawns tools/web/publish.mjs. This folder is rewritten on every publish.\n");

// the managed block in WoobleDex's .modkitignore
async function walk(dir) {
  const out = [];
  for (const e of await readdir(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) out.push(...await walk(p)); else out.push(p);
  }
  return out;
}
const files = (await walk(dest)).map((p) => path.relative(dexRoot, p).split(path.sep).join("/")).filter((p) => !p.split("/").pop().startsWith(".")).sort();
const BEGIN = "# docs/spawns/ (managed by g1r_modern_spawns tools/web/publish.mjs; do not edit)";
const END = "# end docs/spawns/";
const ignorePath = path.join(dexRoot, ".modkitignore");
let lines = existsSync(ignorePath) ? (await readFile(ignorePath, "utf8")).split(/\r?\n/) : [];
const start = lines.indexOf(BEGIN);
if (start >= 0) {
  const stop = lines.indexOf(END, start);
  lines.splice(start, (stop >= 0 ? stop : lines.length - 1) - start + 1);
}
while (lines.length && lines[lines.length - 1] === "") lines.pop();
lines.push("", BEGIN, ...files, END, "");
await writeFile(ignorePath, lines.join("\n"));

await syncIgnore(); // and this repo's own generated files stay out of WoobleSpawns' package

let bytes = 0;
for (const f of await walk(dest)) bytes += (await stat(f)).size;
console.log(`published ${files.length} files (${(bytes / 1048576).toFixed(1)} MB) to ${dest}`);
if (missing.length) console.log("no snapshot (run export.lua) for: " + missing.join(", "));
