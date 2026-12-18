#!/usr/bin/env node
// Asserts what npm-pack wrote: which tarballs exist, what each holds, and the fields of each package.json. The expected
// values are written out here, not derived from pack.sh, so the test fails when pack.sh drifts.
// Usage: node assert.js <packs dir> <rids, comma separated> [--extra rid=file,...] [--readme]
"use strict";

const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");

const TOOL = "fakecli";
const BINARY = "Fake.Cli";
const SCOPE = "@nullean-fixture";
const VERSION = "1.2.3";
const REPOSITORY = "nullean/fixture";
const DESCRIPTION = "A fixture CLI.";

// The order the launcher lists its optional dependencies in.
const ORDER = ["osx-arm64", "linux-x64", "linux-arm64", "win-x64", "win-arm64"];
const PLATFORM = {
  "osx-arm64": { os: "darwin", cpu: "arm64" },
  "linux-x64": { os: "linux", cpu: "x64", libc: "glibc" },
  "linux-arm64": { os: "linux", cpu: "arm64", libc: "glibc" },
  "win-x64": { os: "win32", cpu: "x64" },
  "win-arm64": { os: "win32", cpu: "arm64" },
};

const args = process.argv.slice(2);
const dir = args[0];
const rids = args[1].split(",").filter(Boolean);
const extras = {};
const ei = args.indexOf("--extra");
if (ei >= 0) {
  for (const pair of args[ei + 1].split(",").filter(Boolean)) {
    const [rid, file] = pair.split("=");
    (extras[rid] = extras[rid] || []).push(file);
  }
}
const withReadme = args.includes("--readme");

const tgz = (name, version) => `${name.slice(1).replace("/", "-")}-${version}.tgz`;
const files = (file) => execFileSync("tar", ["-tzf", file], { encoding: "utf8" }).split("\n").filter(Boolean).sort();
const manifest = (file) =>
  JSON.parse(execFileSync("tar", ["-xzOf", file, "package/package.json"], { encoding: "utf8" }));
// the permission string of one tarball member, such as -rwxr-xr-x
const mode = (file, name) => {
  const line = execFileSync("tar", ["-tvzf", file], { encoding: "utf8" }).split("\n").find((l) => l.endsWith(` package/${name}`));
  assert.ok(line, `${name} is not in ${file}`);
  return line.split(/\s+/)[0];
};
const member = (file, name) => execFileSync("tar", ["-xzOf", file, `package/${name}`], { encoding: "utf8" });

const present = ORDER.filter((rid) => rids.includes(rid));
const platformName = (rid) => `${SCOPE}/${TOOL}-${PLATFORM[rid].os}-${PLATFORM[rid].cpu}`;

// the tarballs: one per platform and the launcher, nothing else
const expected = [...present.map((rid) => tgz(platformName(rid), VERSION)), tgz(`${SCOPE}/${TOOL}`, VERSION)].sort();
assert.deepEqual(fs.readdirSync(dir).filter((f) => f.endsWith(".tgz")).sort(), expected, "tarballs in " + dir);

for (const rid of present) {
  const p = PLATFORM[rid];
  const file = path.join(dir, tgz(platformName(rid), VERSION));
  const exe = p.os === "win32" ? `${BINARY}.exe` : BINARY;
  const want = ["package/package.json", `package/bin/${exe}`, ...(extras[rid] || []).map((f) => `package/bin/${f}`)].sort();
  assert.deepEqual(files(file), want, `${rid} files`);

  const pkg = manifest(file);
  const wantPkg = {
    name: platformName(rid),
    version: VERSION,
    description: `The native ${TOOL} binary for ${p.os}-${p.cpu}. Install ${SCOPE}/${TOOL}, not this package.`,
    license: "MIT",
    repository: { type: "git", url: `git+https://github.com/${REPOSITORY}.git` },
    os: [p.os],
    cpu: [p.cpu],
    ...(p.libc ? { libc: [p.libc] } : {}),
    files: ["bin"],
  };
  assert.match(mode(file, `bin/${exe}`), /^-rwx/, `${rid} binary is executable`);
  assert.deepEqual(pkg, wantPkg, `${rid} package.json`);
  assert.deepEqual(Object.keys(pkg), Object.keys(wantPkg), `${rid} package.json key order`);
}

const main = path.join(dir, tgz(`${SCOPE}/${TOOL}`, VERSION));
assert.deepEqual(
  files(main),
  ["package/package.json", `package/bin/${TOOL}.js`, ...(withReadme ? ["package/README.md"] : [])].sort(),
  "launcher files",
);
const pkg = manifest(main);
const wantMain = {
  name: `${SCOPE}/${TOOL}`,
  version: VERSION,
  description: DESCRIPTION,
  license: "MIT",
  homepage: `https://github.com/${REPOSITORY}`,
  repository: { type: "git", url: `git+https://github.com/${REPOSITORY}.git` },
  bin: { [TOOL]: `bin/${TOOL}.js` },
  files: [`bin/${TOOL}.js`],
  engines: { node: ">=18" },
  optionalDependencies: Object.fromEntries(present.map((rid) => [platformName(rid), VERSION])),
};
assert.deepEqual(pkg, wantMain, "launcher package.json");
assert.deepEqual(Object.keys(pkg), Object.keys(wantMain), "launcher key order");
assert.deepEqual(Object.keys(pkg.optionalDependencies), present.map(platformName), "optionalDependencies order");

assert.match(mode(main, `bin/${TOOL}.js`), /^-rwx/, "the launcher is executable");
const launcher = member(main, `bin/${TOOL}.js`);
assert.ok(!launcher.includes("__"), "the launcher has an unreplaced placeholder");
assert.ok(launcher.includes("`" + SCOPE + "/" + TOOL + "-${platform}/bin/${exe}`"), "the launcher resolves the platform package");
assert.ok(launcher.includes(`"${BINARY}.exe" : "${BINARY}"`), "the launcher names the binary");
assert.ok(launcher.includes("`" + TOOL + ": ${message}"), "the launcher prefixes its errors with the tool");

console.log(`ok: ${present.join(" ")}${Object.keys(extras).length ? " with extras" : ""}`);
