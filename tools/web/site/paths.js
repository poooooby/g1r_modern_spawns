// Where the spawn finder's files are. This is the dev copy: the pages run from this checkout
// (served from the repo root), the engine's Lua from src/ and tools/web/, the snapshots from
// tools/web/out/. tools/web/publish.mjs writes its own paths.js for the WoobleDex site.
const here = new URL(".", import.meta.url);
const root = new URL("../../../", here); // the mod root

export const PATHS = {
  engineRoot: root,                                              // SOURCES in finder.js are relative to it
  snapshot: (game) => new URL(`tools/web/out/${game}.lua`, root),
  wasmoonJs: new URL("../node_modules/wasmoon/dist/index.js", here),
  wasmoonWasm: new URL("../node_modules/wasmoon/dist/glue.wasm", here),
  finder: new URL("./index.html", here),                         // the full finder page
  pokedex: "https://poooooby.github.io/national_dex_gen3/pokedex/",
  spawnsCss: new URL("./spawns.css", here),
};
