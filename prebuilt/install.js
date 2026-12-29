#!/usr/bin/env node
// dsh-termux postinstall (Plan B — precompiled native modules).
//
// Installs the patched @deepseek-ai/dsh globally WITHOUT compiling:
//   1. npm install -g --ignore-scripts --omit=dev @deepseek-ai/dsh@<pinned>
//   2. install @img/sharp-wasm32 matching the installed sharp version
//   3. apply the Termux source patches (bundled in patches/)
//   4. drop in the prebuilt android-arm64 native modules (bundled in prebuilt/)
//      - node-pty -> node-pty/build/Release/pty.node
//      - node-addon-system flock -> @deepseek-ai/node-addon-system-android-arm64
//   5. verify node-pty, sharp and the flock binding
//   6. patch bin.js to run with --expose-internals and --max-old-space-size=3072
//
// Everything is idempotent: re-running `npm i -g <tarball>` re-applies the
// patches and re-drops the natives (npm re-extracts dsh first, which wipes
// the previous copies).

"use strict";

const { execSync, execFileSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");

// Bump together with patches/: only a dsh version whose sources the patches
// apply to cleanly is safe to pin here. Overridable via DSH_VERSION.
const DSH_VERSION = process.env.DSH_VERSION || "0.4.0-rc.2";
const PKG_DIR = __dirname;

if (!/^[0-9A-Za-z._+-]+$/.test(DSH_VERSION)) {
  console.error(`[ERROR] invalid DSH_VERSION: ${DSH_VERSION}`);
  process.exit(1);
}

function sh(cmd, opts) {
  try {
    return execSync(cmd, { stdio: "pipe", ...opts }).toString().trim();
  } catch {
    return "";
  }
}

function runNode(args, cwd) {
  try {
    return execFileSync(process.execPath, args, { cwd, encoding: "utf8", stdio: "pipe" }).trim();
  } catch {
    return "";
  }
}

function readJson(file) {
  try {
    return JSON.parse(fs.readFileSync(file, "utf8"));
  } catch {
    return null;
  }
}

function supportedNode(version) {
  const [major, minor, patch] = version.split(".").map(Number);
  return (major === 24 && (minor > 22 || (minor === 22 && patch >= 3)))
    || (major === 26 && (minor > 13 || (minor === 13 && patch >= 1)))
    || major > 26;
}

function patchApplies(dir, patch, reverse) {
  try {
    execSync(`patch -p1 --dry-run --batch ${reverse ? "--reverse" : "--forward"} < "${patch}"`, {
      cwd: dir,
      stdio: "ignore",
    });
    return true;
  } catch {
    return false;
  }
}

// ── Pre-flight checks ───────────────────────────────────────────────────────
if (!supportedNode(process.versions.node)) {
  console.error(`[ERROR] dsh needs Node.js ^24.22.3 or >=26.13.1 (found ${process.version}).`);
  console.error("        On Termux:  pkg install nodejs");
  process.exit(1);
}
if (process.arch !== "arm64") {
  console.error(`[ERROR] this package ships android-arm64 binaries only (found ${process.arch}).`);
  console.error("        On an arm64 Termux device use the full install:  bash install.sh");
  process.exit(1);
}
if (process.platform !== "android") {
  console.warn("  [WARN] this package targets Termux/Android; continuing anyway");
}
console.log(`  [OK] ${process.platform}-${process.arch}, node ${process.version}`);

// ── Locate the npm global root ──────────────────────────────────────────────
let globalRoot = sh("npm root -g");
if (!globalRoot) {
  globalRoot = path.join(
    process.env.PREFIX || "/data/data/com.termux/files/usr",
    "lib",
    "node_modules",
  );
}
const dshDir = path.join(globalRoot, "@deepseek-ai", "dsh");
const dshPkgs = path.join(dshDir, "node_modules", "@deepseek-ai");

const REGISTRY_FALLBACKS = [null, "https://registry.npmjs.org", "https://registry.npmmirror.com"];

function installDsh(registry) {
  const flag = registry ? ` --registry="${registry}"` : "";
  execSync(`npm install -g --ignore-scripts --omit=dev --no-audit --no-fund @deepseek-ai/dsh@${DSH_VERSION}${flag}`, {
    stdio: "inherit",
    timeout: 600000,
  });
}

// ── Step 1: install dsh (download only, nothing compiles) ──────────────────
console.log(`==> [1/6] Installing @deepseek-ai/dsh@${DSH_VERSION} (no scripts — nothing compiles)`);
let dshInstalled = false;
for (const registry of REGISTRY_FALLBACKS) {
  try {
    installDsh(registry);
    dshInstalled = true;
    break;
  } catch {
    console.log(`  [WARN] registry ${registry ?? "(user default)"} failed — trying next`);
  }
}
if (!dshInstalled) {
  console.error("  [ERROR] could not install @deepseek-ai/dsh from any registry");
  process.exit(1);
}

const installedVersion = readJson(path.join(dshDir, "package.json"))?.version;
if (installedVersion !== DSH_VERSION) {
  console.error(`  [ERROR] installed version is '${installedVersion || "missing"}', expected '${DSH_VERSION}'`);
  process.exit(1);
}

// ── Step 2: sharp WebAssembly fallback ──────────────────────────────────────
console.log("==> [2/6] Installing sharp WebAssembly fallback...");
const sharpVersion = readJson(path.join(dshDir, "node_modules", "sharp", "package.json"))?.version;
const wasmPackageJson = path.join(dshDir, "node_modules", "@img", "sharp-wasm32", "package.json");
const wasmVersion = readJson(wasmPackageJson)?.version;
if (!sharpVersion) {
  console.log("  [WARN] sharp not found — skipping the WebAssembly fallback");
} else if (wasmVersion === sharpVersion) {
  console.log(`  [SKIP] @img/sharp-wasm32@${sharpVersion} already present`);
} else {
  let sharpOk = false;
  for (const registry of REGISTRY_FALLBACKS) {
    try {
      const flag = registry ? ` --registry="${registry}"` : "";
      execSync(`npm install --no-save --ignore-scripts --no-package-lock --omit=dev --no-audit --no-fund @img/sharp-wasm32@${sharpVersion}${flag}`, {
        cwd: dshDir,
        stdio: "pipe",
        timeout: 300000,
      });
      sharpOk = true;
      break;
    } catch {
      console.log(`  [WARN] sharp wasm registry ${registry ?? "(user default)"} failed — trying next`);
    }
  }
  if (!sharpOk) {
    console.error(`  [ERROR] could not install @img/sharp-wasm32@${sharpVersion}`);
    process.exit(1);
  }
  console.log(`  [OK] @img/sharp-wasm32@${sharpVersion} installed`);
}

// ── Step 3: apply the Termux source patches ────────────────────────────────
console.log("==> [3/6] Applying Termux patches...");
const PATCH_TARGETS = [
  ["01-terminal-bash-android-shell.patch", ["@deepseek-ai", "dsh-terminal-bash"]],
  ["02-session-persistence-jsonl-link-rename.patch", ["@deepseek-ai", "dsh-session-persistence-jsonl"]],
  ["03-subprocess-local-android.patch", ["@deepseek-ai", "dsh-subprocess-local"]],
  ["04-native-command-termux-open.patch", ["@deepseek-ai", "dsh-native-command"]],
  ["05-sandbox-local-proot-runner.patch", ["@deepseek-ai", "dsh-sandbox-local"]],
  ["06-util-ripgrep-android.patch", ["@deepseek-ai", "dsh-util-ripgrep"]],
  ["07-node-addon-system-flock-android.patch", ["@deepseek-ai", "node-addon-system"]],
  ["08-node-addon-require-builtin-expose-internals.patch", ["node-addon-require-builtin"]],
  ["09-session-persistence-sqlite-link-rename.patch", ["@deepseek-ai", "dsh-session-persistence-sqlite"]],
  ["10-attachment-local-android-fsync-link.patch", ["@deepseek-ai", "dsh-attachment-local"]],
];
let patchFailed = false;
for (const [file, dirParts] of PATCH_TARGETS) {
  const patch = path.join(PKG_DIR, "patches", file);
  const dir = path.join(dshDir, "node_modules", ...dirParts);
  if (!fs.existsSync(patch)) {
    console.error(`  [ERROR] patch file missing: ${file}`);
    patchFailed = true;
    continue;
  }
  if (!fs.existsSync(dir)) {
    console.error(`  [ERROR] patch target package missing: ${dir}`);
    patchFailed = true;
    continue;
  }
  if (patchApplies(dir, patch, false)) {
    try {
      execSync(`patch -p1 --forward --batch < "${patch}"`, { cwd: dir, stdio: "ignore" });
      console.log(`  [OK] ${file}`);
    } catch {
      console.error(`  [ERROR] ${file} failed to apply`);
      patchFailed = true;
    }
  } else if (patchApplies(dir, patch, true)) {
    console.log(`  [SKIP] ${file} (already applied)`);
  } else {
    console.error(`  [ERROR] ${file} does not apply to ${dir} — the DSH sources changed`);
    patchFailed = true;
  }
}
if (patchFailed) {
  console.error("  [ERROR] one or more patches failed; installation is incomplete");
  process.exit(1);
}

// ── Step 4: drop in the prebuilt native modules ────────────────────────────
console.log("==> [4/6] Installing prebuilt native modules (android-arm64)...");
const prebuiltDir = path.join(PKG_DIR, "prebuilt", "android-arm64");
const ptyDest = path.join(dshDir, "node_modules", "node-pty", "build", "Release", "pty.node");
const addonDir = path.join(dshPkgs, "node-addon-system");
const addonVersion = readJson(path.join(addonDir, "package.json"))?.version || "0.0.0";
const addonShim = path.join(dshPkgs, "node-addon-system-android-arm64");
const systemDest = path.join(addonShim, "bin", "system.node");
const natives = [
  ["pty.node", ptyDest],
  ["system.node", systemDest],
];
for (const [file, dest] of natives) {
  const src = path.join(prebuiltDir, file);
  if (!fs.existsSync(src)) {
    console.error(`  [ERROR] prebuilt module missing: ${file}`);
    process.exit(1);
  }
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.copyFileSync(src, dest);
  fs.chmodSync(dest, 0o755);
  console.log(`  [OK] ${file} -> ${path.relative(globalRoot, dest)}`);
}
fs.writeFileSync(path.join(addonShim, "package.json"), JSON.stringify({
  name: "@deepseek-ai/node-addon-system-android-arm64",
  version: addonVersion,
  description: "Termux Android-arm64 system addon: compiled flock binding for @deepseek-ai/node-addon-system.",
  license: "BSD-3-Clause",
  os: ["android"],
  cpu: ["arm64"],
  files: ["bin/"],
}, null, 2) + "\n");

// ── Step 5: verify the bundled modules ──────────────────────────────────────
console.log("==> [5/6] Verifying native modules...");
const verifyScript = `require(${JSON.stringify(path.join(dshDir, "node_modules", "node-pty"))}); require(${JSON.stringify(path.join(dshDir, "node_modules", "sharp"))}); require(${JSON.stringify(systemDest)}); console.log("ok")`;
const verify = runNode(["-e", verifyScript], dshDir);
if (!verify.includes("ok")) {
  console.error("  [ERROR] node-pty, sharp, or the flock addon failed to load on this Node.");
  console.error(`          Node version: ${process.version} | platform: ${process.platform}, ${process.arch}`);
  process.exit(1);
}
console.log("  [OK] node-pty, sharp and flock addon load");

const flockFile = path.join(dshDir, ".dsh-flock-check");
const flockScript = `import { open } from "node:fs/promises"; import { tryLockExclusive } from "@deepseek-ai/node-addon-system/flock"; const f = await open(${JSON.stringify(flockFile)}, "w"); await tryLockExclusive(f.fd); await f.close(); console.log("ok")`;
const flock = runNode(["--input-type=module", "-e", flockScript], dshDir);
fs.rmSync(flockFile, { force: true });
if (!flock.includes("ok")) {
  console.error("  [ERROR] session flock check failed");
  process.exit(1);
}
console.log("  [OK] session flock works");

const rgScript = `import { resolveRgPath } from "@deepseek-ai/dsh-util-ripgrep"; console.log(await resolveRgPath());`;
const rgPath = runNode(["--input-type=module", "-e", rgScript], dshDir);
if (rgPath && fs.existsSync(rgPath)) {
  console.log(`  [OK] ripgrep resolves to ${rgPath}`);
} else {
  console.warn("  [WARN] system ripgrep not found — install it with: pkg install ripgrep");
}

// ── Step 6: make the `dsh` bin run with --expose-internals and a larger heap ─
// The nested `npm install -g @deepseek-ai/dsh` links <prefix>/bin/dsh ->
// @deepseek-ai/dsh/lib/bin.js. That file's shebang is a bare `node`, but HMR
// and internal module access need --expose-internals, and Android's default
// V8 heap limit (~1.1 GiB) is too small for large sessions, so we bake both
// flags into the shebang. When the symlink is exec'd the kernel reads the
// target's shebang and passes the flags. (We do NOT declare bin.dsh in our own
// package.json: that would collide with @deepseek-ai/dsh's bin during the
// nested install.)
console.log("==> [6/6] Ensuring the dsh bin runs with --expose-internals and a larger heap...");
const binJs = path.join(dshDir, "lib", "bin.js");
const envBin = path.join(process.env.PREFIX || "/usr", "bin", "env");
const shebang = `#!${envBin} -S ${process.execPath} --expose-internals --max-old-space-size=3072`;
const content = fs.readFileSync(binJs, "utf8");
if (!content.startsWith("#!")) {
  console.log("  [WARN] bin.js has no shebang — leaving as-is");
} else if (content.startsWith(shebang)) {
  console.log("  [OK] bin.js shebang already has --expose-internals and --max-old-space-size=3072");
} else {
  fs.writeFileSync(binJs, shebang + "\n" + content.slice(content.indexOf("\n") + 1));
  fs.chmodSync(binJs, 0o755);
  console.log("  [OK] bin.js shebang ->", shebang);
}

// ── Summary ─────────────────────────────────────────────────────────────────
console.log("");
console.log("==> dsh-termux installed!");
console.log("");
console.log("Run:  dsh web");
