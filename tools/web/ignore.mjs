// Keeps the spawn finder's generated files out of WoobleSpawns' package. modkit only skips the
// exact paths .modkitignore lists (gen1recomp tools/modkit.py mod_files) and never reads
// .gitignore, so tools/web/out/ (the games' own data) and tools/web/node_modules/ are listed one
// file at a time in a managed block, rewritten on every run. parity.mjs, publish.mjs, export.lua
// and `npm install` (postinstall) run it; run it by hand with `node tools/web/ignore.mjs`.
import { readdir, readFile, writeFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";

const here = path.dirname(fileURLToPath(import.meta.url));
const modRoot = path.resolve(here, "..", "..");
const BEGIN = "# tools/web/out/ and node_modules/ (managed by tools/web/ignore.mjs; do not edit)";
const END = "# end tools/web/out/ and node_modules/";

async function walk(dir) {
  if (!existsSync(dir)) return [];
  const out = [];
  for (const e of await readdir(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) out.push(...await walk(p)); else out.push(p);
  }
  return out;
}

export async function syncIgnore() {
  const files = [...await walk(path.join(here, "out")), ...await walk(path.join(here, "node_modules"))]
    .map((p) => path.relative(modRoot, p).split(path.sep).join("/")).sort();
  const file = path.join(modRoot, ".modkitignore");
  const lines = existsSync(file) ? (await readFile(file, "utf8")).split(/\r?\n/) : [];
  const start = lines.indexOf(BEGIN);
  if (start >= 0) {
    const stop = lines.indexOf(END, start);
    lines.splice(start, (stop >= 0 ? stop : lines.length - 1) - start + 1);
  }
  while (lines.length && lines[lines.length - 1] === "") lines.pop();
  if (files.length) lines.push("", BEGIN, ...files, END);
  lines.push("");
  await writeFile(file, lines.join("\n"));
  return files.length;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  console.log(".modkitignore: " + await syncIgnore() + " generated files listed");
}
