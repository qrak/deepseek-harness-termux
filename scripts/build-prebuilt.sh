#!/usr/bin/env bash
# build-prebuilt.sh — assemble the dsh-termux prebuilt tarballs (Plan B).
#
# Run on an arm64 Termux device that already has a WORKING patched install
# (run install.sh once). Produces two tarballs:
#   dsh-termux.tgz        (layered) — postinstall pulls dsh from the npm
#                          registry and drops in the prebuilt native modules
#   dsh-termux-full.tgz   (vendored) — the entire patched dsh + node_modules
#
# Users install either with:
#   npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz
#   npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz
#
# npm 12 (Termux npm 12.2.3) blocks remote tarballs and lifecycle scripts by default; older npm can omit the flags.
#
# Usage:
#   bash scripts/build-prebuilt.sh                 # uses the global install
#   DSH_DIR=/path/to/dsh bash scripts/build-prebuilt.sh
#   MODES=layered bash scripts/build-prebuilt.sh   # only the layered tarball
#   MODES=full   bash scripts/build-prebuilt.sh    # only the vendored tarball
#
# The natives are N-API (ABI stable), so the tarballs keep working across
# node-pty updates; rebuild when the patches or bundled packages change.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PKG_DIR="$REPO_DIR/prebuilt"
MODES="${MODES:-layered full}"

# -- 1. Locate a working patched install ------------------------------------
if [ -z "${DSH_DIR:-}" ]; then
    DSH_DIR="$(npm root -g)/@deepseek-ai/dsh"
fi
if [ ! -f "$DSH_DIR/package.json" ]; then
    echo "[ERROR] no @deepseek-ai/dsh found at $DSH_DIR"
    echo "        Run install.sh first, or set DSH_DIR=/path/to/dsh"
    exit 1
fi
echo "==> Using patched install at: $DSH_DIR"

DSH_PKGS="$DSH_DIR/node_modules/@deepseek-ai"
PTY_DIR="$DSH_DIR/node_modules/node-pty"
PTY="$PTY_DIR/build/Release/pty.node"
SYSTEM_NODE="$DSH_PKGS/node-addon-system-android-arm64/bin/system.node"
if [ ! -f "$PTY" ]; then
    echo "[ERROR] missing $PTY — run install.sh first"
    exit 1
fi
if [ ! -f "$SYSTEM_NODE" ]; then
    echo "[ERROR] missing $SYSTEM_NODE — run install.sh first"
    exit 1
fi
if [ ! -d "$DSH_DIR/node_modules/@img/sharp-wasm32" ]; then
    echo "[ERROR] missing sharp WebAssembly fallback — run install.sh first"
    exit 1
fi
echo "    pty.node    : $PTY"
echo "    system.node : $SYSTEM_NODE"

# -- 2. Sanity-check the natives load in this node --------------------------
echo "==> Verifying natives load..."
if ! (cd "$DSH_DIR" && node -e "require('node-pty'); require('sharp'); require('$SYSTEM_NODE'); console.log('    natives OK')"); then
    echo "[ERROR] natives failed to load — rebuild them first (bash install.sh)"
    exit 1
fi

# -- 3a. Layered tarball (small; dsh fetched from the registry at install) --
build_layered() {
    echo "==> Building layered tarball (dsh-termux.tgz)..."
    STAGE="$(mktemp -d)"
    mkdir -p "$STAGE/package/bin" \
             "$STAGE/package/patches" \
             "$STAGE/package/prebuilt/android-arm64"

    cp "$PKG_DIR/package.json" "$STAGE/package/"
    cp "$PKG_DIR/install.js"    "$STAGE/package/"
    cp "$PKG_DIR/README.md"     "$STAGE/package/"
    cp "$PKG_DIR/README.zh-CN.md" "$STAGE/package/"
    cp "$PKG_DIR/bin/dsh"       "$STAGE/package/bin/dsh"
    chmod +x "$STAGE/package/bin/dsh"
    cp "$REPO_DIR"/patches/*.patch "$STAGE/package/patches/"
    cp "$PTY"  "$STAGE/package/prebuilt/android-arm64/pty.node"
    cp "$SYSTEM_NODE" "$STAGE/package/prebuilt/android-arm64/system.node"

    OUT="$REPO_DIR/dsh-termux.tgz"
    tar -czf "$OUT" -C "$STAGE" package
    rm -rf "$STAGE"
    echo "    -> $OUT ($(du -h "$OUT" | cut -f1))"
}

# -- 3b. Vendored tarball (full offline; whole patched dsh + node_modules) --
build_full() {
    echo "==> Building vendored tarball (dsh-termux-full.tgz)..."
    STAGE="$(mktemp -d)"
    FULL_PKG="$STAGE/package"
    mkdir -p "$FULL_PKG"

    cp -a "$DSH_DIR/." "$FULL_PKG/"

    # node-pty's install script (prebuild.js) exits 0 only when
    # prebuilds/<platform>-<arch>/ exists — otherwise npm falls back to
    # node-gyp rebuild and tries to COMPILE. Mirror the binary there so a
    # plain `npm i -g` (no --ignore-scripts) never compiles.
    mkdir -p "$FULL_PKG/node_modules/node-pty/prebuilds/android-arm64"
    cp "$PTY" "$FULL_PKG/node_modules/node-pty/prebuilds/android-arm64/pty.node"
    chmod 755 "$FULL_PKG/node_modules/node-pty/prebuilds/android-arm64/pty.node"
    echo "    -> node-pty prebuild mirrored (prebuilds/android-arm64/pty.node)"

    if [ ! -f "$FULL_PKG/node_modules/@img/sharp-wasm32/package.json" ]; then
        echo "[ERROR] vendored tree lacks @img/sharp-wasm32 — run install.sh first"
        return 1
    fi
    if [ ! -f "$FULL_PKG/node_modules/@deepseek-ai/node-addon-system-android-arm64/bin/system.node" ]; then
        echo "[ERROR] vendored tree lacks the node-addon-system Android shim — run install.sh first"
        return 1
    fi

    # verify the vendored tree is self-sufficient
    if ! (cd "$FULL_PKG" && node -e "require('sharp'); require('node-pty'); require('./node_modules/@deepseek-ai/node-addon-system-android-arm64/bin/system.node'); console.log('    vendored natives OK')"); then
        echo "[ERROR] vendored tree fails to load — aborting full build"
        rm -rf "$STAGE"
        return 1
    fi

    # rename + version suffix + bin + bundledDependencies (npm keeps the
    # bundled node_modules without re-fetching — same as the reference package)
    node -e "
        const fs = require('fs');
        const p = '$FULL_PKG/package.json';
        const j = JSON.parse(fs.readFileSync(p, 'utf8'));
        j.name = 'dsh-termux';
        j.version = j.version + '-termux.1';
        j.bin = { dsh: 'lib/bin.js', 'dsh-termux': 'lib/bin.js' };
        j.bundleDependencies = Object.keys(j.dependencies || {});
        j.description = (j.description || '') + ' (vendored Termux build)';
        fs.writeFileSync(p, JSON.stringify(j, null, 2) + '\n');
    "

    # ensure bin.js runs with --expose-internals and a larger heap (HMR, internal module access, large sessions)
    BIN_JS="$FULL_PKG/lib/bin.js"
    if [ -f "$BIN_JS" ] && { ! head -1 "$BIN_JS" | grep -q -- "--expose-internals" || ! head -1 "$BIN_JS" | grep -q -- "--max-old-space-size=3072"; }; then
        NODE_BIN="$(command -v node)"
        ENV_BIN="$(command -v env)"
        { printf '#!%s -S %s --expose-internals --max-old-space-size=3072\n' "$ENV_BIN" "$NODE_BIN"; tail -n +2 "$BIN_JS"; } > "$BIN_JS.new"
        mv "$BIN_JS.new" "$BIN_JS"
        chmod +x "$BIN_JS"
        echo "    -> bin.js shebang patched (--expose-internals --max-old-space-size=3072)"
    fi

    OUT="$REPO_DIR/dsh-termux-full.tgz"
    tar -czf "$OUT" -C "$STAGE" package
    rm -rf "$STAGE"
    echo "    -> $OUT ($(du -h "$OUT" | cut -f1))"
}

for mode in $MODES; do
    case "$mode" in
        layered) build_layered ;;
        full)    build_full ;;
        *) echo "[WARN] unknown mode: $mode (layered|full)" ;;
    esac
done

echo ""
echo "==> Done. Upload both to a GitHub release, then users install:"
echo '    npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz'
echo '    npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz'
