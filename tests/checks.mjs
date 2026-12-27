#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { runInNewContext } from "node:vm";

const repo = path.resolve(process.argv[2] || path.join(path.dirname(new URL(import.meta.url).pathname), ".."));
let passed = 0;
let failed = 0;

function pass(name) { console.log("PASS: " + name); passed += 1; }
function fail(name, detail) { console.error("FAIL: " + name + (detail ? ": " + detail : "")); failed += 1; }
function check(name, fn) {
  try {
    fn();
    pass(name);
  } catch (error) {
    fail(name, error instanceof Error ? error.message : String(error));
  }
}
function assert(condition, message) { if (!condition) throw new Error(message); }
function read(relative) { return fs.readFileSync(path.join(repo, relative), "utf8"); }
function exists(relative) { return fs.existsSync(path.join(repo, relative)); }

const patchesDir = path.join(repo, "patches");
const actualPatches = fs.readdirSync(patchesDir).filter((name) => name.endsWith(".patch")).sort();
const installSh = read("install.sh");
const installJs = read("prebuilt/install.js");

function parseInstallShTargets(text) {
  const match = text.match(/^PATCH_TARGETS=\(\n([\s\S]*?)\n\)/m);
  assert(match, "PATCH_TARGETS array not found in install.sh");
  const targets = new Map();
  for (const rawLine of match[1].split("\n")) {
    const line = rawLine.trim();
    if (!line || line.startsWith("#")) continue;
    const entry = line.match(/^"([^"]+\.patch)\|([^"]+)"$/);
    assert(entry, "unexpected PATCH_TARGETS entry in install.sh: " + line);
    const pkg = entry[2].split("/").filter(Boolean).pop();
    assert(!targets.has(entry[1]), "duplicate patch entry in install.sh: " + entry[1]);
    targets.set(entry[1], pkg);
  }
  return targets;
}

function parseInstallJsTargets(text) {
  const match = text.match(/const PATCH_TARGETS = \[([\s\S]*?)\n\];/);
  assert(match, "PATCH_TARGETS array not found in prebuilt/install.js");
  const targets = new Map();
  const entryPattern = /^\s*\["([^"]+\.patch)",\s*\[([^\]]+)\]\],?\s*$/gm;
  let entry;
  while ((entry = entryPattern.exec(match[1])) !== null) {
    const dirParts = JSON.parse("[" + entry[2] + "]");
    assert(Array.isArray(dirParts) && dirParts.length > 0, "empty target for " + entry[1]);
    const pkg = dirParts[dirParts.length - 1];
    assert(!targets.has(entry[1]), "duplicate patch entry in prebuilt/install.js: " + entry[1]);
    targets.set(entry[1], pkg);
  }
  const lines = match[1].split("\n").filter((line) => line.trim() && !line.trim().startsWith("//"));
  assert(lines.length === targets.size, "unparsed entries in prebuilt/install.js PATCH_TARGETS");
  return targets;
}

let shTargets = new Map();
let jsTargets = new Map();
check("install.sh PATCH_TARGETS parses", () => { shTargets = parseInstallShTargets(installSh); });
check("prebuilt/install.js PATCH_TARGETS parses", () => { jsTargets = parseInstallJsTargets(installJs); });
check("patch inventory matches patches/*.patch in install.sh", () => {
  assert(JSON.stringify([...shTargets.keys()].sort()) === JSON.stringify(actualPatches), "install.sh PATCH_TARGETS differ from patches/*.patch");
});
check("patch inventory matches patches/*.patch in prebuilt/install.js", () => {
  assert(JSON.stringify([...jsTargets.keys()].sort()) === JSON.stringify(actualPatches), "prebuilt/install.js PATCH_TARGETS differ from patches/*.patch");
});
check("patch target packages agree between install.sh and prebuilt/install.js", () => {
  for (const file of actualPatches) {
    assert(shTargets.get(file) === jsTargets.get(file), file + ": " + shTargets.get(file) + " vs " + jsTargets.get(file));
  }
});
check("installers set the Termux heap limit in the dsh shebang", () => {
  for (const [relative, text] of [
    ["install.sh", installSh],
    ["prebuilt/install.js", installJs],
    ["scripts/build-prebuilt.sh", read("scripts/build-prebuilt.sh")],
  ]) {
    assert(text.includes("--max-old-space-size=3072"), relative + " missing --max-old-space-size=3072");
  }
});

for (const readme of ["README.md", "README.zh-CN.md"]) {
  check(readme + " references every patch with its package", () => {
    const lines = read(readme).split("\n");
    for (const file of actualPatches) {
      const pkg = shTargets.get(file);
      const mentioned = lines.filter((line) => line.includes(file));
      assert(mentioned.length > 0, file + " is not mentioned");
      assert(pkg && mentioned.some((line) => line.includes(pkg)), file + " is not paired with " + pkg);
    }
  });
}

const referenceFiles = [
  "README.md",
  "README.zh-CN.md",
  "prebuilt/README.md",
  "prebuilt/README.zh-CN.md",
  "docs/termux-ripgrep-fix.md",
  "install.sh",
  "prebuilt/install.js",
  "scripts/build-prebuilt.sh",
  "scripts/fix-dsh-glob-rg.sh",
];
check("all patch filenames referenced in docs and scripts exist", () => {
  const missing = [];
  for (const relative of referenceFiles) {
    if (!exists(relative)) continue;
    const refs = read(relative).match(/\b\d{2}-[A-Za-z0-9-]+\.patch\b/g) || [];
    for (const ref of new Set(refs)) {
      if (!fs.existsSync(path.join(patchesDir, ref))) missing.push(relative + ": " + ref);
    }
  }
  assert(missing.length === 0, "missing: " + missing.join(", "));
});

const staleTokens = [
  "0.1.0-rc.6",
  "dsh-web-mobile",
  "02-session-persistence-link-rename.patch",
  "04-host-apiproxy-termux-open-index.patch",
  "04-host-apiproxy-termux-open-opener.patch",
  "05-host-directory-picker-native-android.patch",
  "06-workspace-archive-skip-session-known-check.patch",
  "07-sandbox-local-proot-runner.patch",
  "08-dsh-tool-fs-search-android-rg.patch",
  "koffi-statx.patch",
];
const staleScanFiles = [
  "README.md",
  "README.zh-CN.md",
  "prebuilt/README.md",
  "prebuilt/README.zh-CN.md",
  "docs/termux-ripgrep-fix.md",
  "install.sh",
  "prebuilt/install.js",
  "prebuilt/package.json",
  "scripts/build-prebuilt.sh",
  "scripts/fix-dsh-glob-rg.sh",
];
const historicalMarkers = /not compatible|incompatible|no longer|not installed|removed|deprecated|obsolete|不兼容|已移除|不再|未安装/i;
check("no stale DSH version, plugin, or old patch names in active instructions", () => {
  const hits = [];
  for (const relative of staleScanFiles) {
    if (!exists(relative)) continue;
    const lines = read(relative).split("\n");
    for (let index = 0; index < lines.length; index += 1) {
      const line = lines[index];
      for (const token of staleTokens) {
        if (!line.includes(token)) continue;
        if (!token.endsWith(".patch") && historicalMarkers.test(line)) continue;
        hits.push(relative + ":" + (index + 1) + ": " + token);
      }
    }
  }
  assert(hits.length === 0, hits.join(", "));
});

const executableFiles = [
  "install.sh",
  "prebuilt/install.js",
  ...fs.readdirSync(path.join(repo, "scripts")).filter((name) => name.endsWith(".sh")).map((name) => "scripts/" + name),
];
check("no koffi or cmake build steps remain in installer scripts", () => {
  const hits = [];
  for (const relative of executableFiles) {
    if (/koffi|cmake/i.test(read(relative))) hits.push(relative);
  }
  assert(hits.length === 0, "mentioned in " + hits.join(", "));
});

const linkFiles = [
  "README.md",
  "README.zh-CN.md",
  "prebuilt/README.md",
  "prebuilt/README.zh-CN.md",
  "docs/termux-ripgrep-fix.md",
];
check("relative Markdown links in README files resolve", () => {
  const missing = [];
  for (const relative of linkFiles) {
    if (!exists(relative)) continue;
    const text = read(relative).replace(/```[\s\S]*?```/g, "");
    const pattern = /\]\(([^)\s]+)(?:\s+"[^"]*")?\)/g;
    let match;
    while ((match = pattern.exec(text)) !== null) {
      let target = match[1];
      if (!target || target.startsWith("#")) continue;
      if (target.startsWith("/") || /^[A-Za-z][A-Za-z0-9+.-]*:/.test(target)) continue;
      target = target.split("#")[0].split("?")[0];
      if (!target) continue;
      try { target = decodeURIComponent(target); } catch { continue; }
      const resolved = path.resolve(path.dirname(path.join(repo, relative)), target);
      if (!fs.existsSync(resolved)) missing.push(relative + ": " + match[1]);
    }
  }
  assert(missing.length === 0, "broken links: " + missing.join(", "));
});

const pinFromInstallSh = (installSh.match(/^DSH_VERSION="\$\{DSH_VERSION:-([^}]+)\}"$/m) || [])[1] || null;
const pinFromInstallJs = (installJs.match(/const DSH_VERSION = process\.env\.DSH_VERSION \|\| "([^"]+)";/) || [])[1] || null;
check("pinned DSH version is consistent across install.sh, prebuilt/install.js, and prebuilt/package.json", () => {
  assert(pinFromInstallSh, "could not parse DSH_VERSION default from install.sh");
  assert(pinFromInstallJs, "could not parse DSH_VERSION default from prebuilt/install.js");
  assert(pinFromInstallSh === pinFromInstallJs, pinFromInstallSh + " vs " + pinFromInstallJs);
  const pkg = JSON.parse(read("prebuilt/package.json"));
  assert(typeof pkg.version === "string" && pkg.version.startsWith(pinFromInstallSh + "-"), "prebuilt/package.json version " + pkg.version + " does not start with " + pinFromInstallSh + "-");
});

const nodePredicateMatch = installSh.match(/node -e '([^']*process\.versions\.node[^']*)'/);
const supportedNodeMatch = installJs.match(/function supportedNode\(version\) \{[\s\S]*?\n\}/);
function evaluateInstallNodePredicate(code, version) {
  let exitCode = 1;
  runInNewContext(code, {
    process: {
      versions: { node: version },
      exit(value) { exitCode = value; },
    },
  }, { timeout: 1000 });
  return exitCode === 0;
}
const nodeCases = [
  ["20.19.0", false],
  ["24.22.2", false],
  ["24.22.3", true],
  ["24.24.0", true],
  ["25.0.0", false],
  ["26.13.0", false],
  ["26.13.1", true],
  ["26.14.0", true],
  ["27.0.0", true],
];
check("install.sh Node engine check accepts and rejects the expected versions", () => {
  assert(nodePredicateMatch, "Node engine predicate not found in install.sh");
  for (const [version, expected] of nodeCases) {
    assert(evaluateInstallNodePredicate(nodePredicateMatch[1], version) === expected, version + " expected " + expected);
  }
});
check("prebuilt/install.js supportedNode matches the same engine range", () => {
  assert(supportedNodeMatch, "supportedNode function not found in prebuilt/install.js");
  const supportedNode = Function(supportedNodeMatch[0] + "\nreturn supportedNode;")();
  for (const [version, expected] of nodeCases) {
    assert(supportedNode(version) === expected, version + " expected " + expected);
  }
});
check("prebuilt/package.json engines.node matches the tested engine range", () => {
  const pkg = JSON.parse(read("prebuilt/package.json"));
  assert(pkg.engines && pkg.engines.node === "^24.22.3 || >=26.13.1", "engines.node is " + (pkg.engines && pkg.engines.node));
});
check("current Node version satisfies the DSH engine requirement", () => {
  assert(nodePredicateMatch, "Node engine predicate not found in install.sh");
  assert(supportedNodeMatch, "supportedNode function not found in prebuilt/install.js");
  const currentNode = process.versions.node;
  assert(evaluateInstallNodePredicate(nodePredicateMatch[1], currentNode) === true, "install.sh predicate rejects " + currentNode);
  const supportedNode = Function(supportedNodeMatch[0] + "\nreturn supportedNode;")();
  assert(supportedNode(currentNode) === true, "prebuilt/install.js predicate rejects " + currentNode);
});

function gitIgnored(relative) {
  try {
    execFileSync("git", ["-C", repo, "check-ignore", "-q", "--no-index", relative], { stdio: "ignore" });
    return true;
  } catch (error) {
    if (error && error.status === 1) return false;
    throw error;
  }
}
check(".gitignore ignores release tarballs and native .node artifacts", () => {
  const ignoredPaths = [
    "dsh-termux.tgz",
    "dsh-termux-full.tgz",
    "prebuilt/example.tgz",
    "prebuilt/android-arm64/pty.node",
    "prebuilt/android-arm64/system.node",
    "prebuilt/android-arm64/spawn-helper",
  ];
  for (const relative of ignoredPaths) {
    assert(gitIgnored(relative), relative + " is not ignored");
  }
});

console.log("");
console.log("checks.mjs summary: " + passed + " passed, " + failed + " failed");
process.exit(failed === 0 ? 0 : 1);
