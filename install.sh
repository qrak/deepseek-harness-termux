#!/usr/bin/env bash
# install.sh — install the pinned @deepseek-ai/dsh on Android/Termux and apply
# the Termux compatibility patches under patches/.
# Usage: bash install.sh
# Environment override: DSH_VERSION (default 0.4.0-rc.1).

set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
DSH_VERSION="${DSH_VERSION:-0.4.0-rc.1}"
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
NODE_INCLUDE="$PREFIX/include/node"

if [ "$(uname -o 2>/dev/null)" != "Android" ]; then
    echo "  [WARN] This script targets Termux (Android); continuing anyway."
fi

echo "==> [1/7] Checking & installing system dependencies..."

pkg_installed() {
    dpkg -s "$1" > /dev/null 2>&1
}

if command -v pkg >/dev/null 2>&1; then
    if pkg update -y; then
        echo "  [OK] package lists refreshed."
    else
        echo "  [WARN] pkg update failed — continuing with existing lists"
    fi

    SYSTEM_PKGS=(
        nodejs
        npm
        clang
        binutils
        make
        python
        patch
        git
        proot
        ripgrep
        termux-tools
        ndk-sysroot
    )
    PKGS_TO_INSTALL=()
    for pkg in "${SYSTEM_PKGS[@]}"; do
        if pkg_installed "$pkg"; then
            echo "  [OK] $pkg"
        else
            echo "  [MISS] $pkg"
            PKGS_TO_INSTALL+=("$pkg")
        fi
    done
    if [ ${#PKGS_TO_INSTALL[@]} -gt 0 ]; then
        echo "  -> Installing: ${PKGS_TO_INSTALL[*]}"
        if ! pkg install -y "${PKGS_TO_INSTALL[@]}"; then
            echo "  [ERROR] pkg install failed. Run 'pkg upgrade -y' and retry, or check your mirrors."
            exit 1
        fi
    fi
else
    echo "  [WARN] pkg not found — skipping Termux package installation."
fi

if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
    echo "  [ERROR] node and npm are required; install them with: pkg install nodejs npm"
    exit 1
fi

NPM_ROOT="$(npm root -g)"
DSH_DIR="$NPM_ROOT/@deepseek-ai/dsh"
DSH_PKGS="$DSH_DIR/node_modules/@deepseek-ai"

for tool in node npm clang make python3 patch proot rg; do
    if command -v "$tool" >/dev/null 2>&1; then
        echo "  [OK] $tool ($(command -v "$tool"))"
    else
        echo "  [WARN] $tool not found on PATH"
    fi
done

# DSH 0.4.0-rc.1 requires Node ^24.22.3 or >=26.13.1.
if ! node -e 'const [M,m,p] = process.versions.node.split(".").map(Number); const ok = (M === 24 && (m > 22 || (m === 22 && p >= 3))) || (M === 26 && (m > 13 || (m === 13 && p >= 1))) || M > 26; process.exit(ok ? 0 : 1);'; then
    echo "  [ERROR] Node.js ^24.22.3 or >=26.13.1 is required (found $(node -v))."
    echo "  [ERROR] Install the current Termux Node.js package: pkg install nodejs"
    exit 1
fi
echo "  [OK] node $(node -v) satisfies the DSH engine requirement."

echo "==> [2/7] Installing @deepseek-ai/dsh@$DSH_VERSION..."
INSTALLED_VERSION=""
if [ -f "$DSH_DIR/package.json" ]; then
    INSTALLED_VERSION="$(node -p "require('$DSH_DIR/package.json').version" 2>/dev/null || true)"
fi
if [ "$INSTALLED_VERSION" = "$DSH_VERSION" ]; then
    echo "  [SKIP] @deepseek-ai/dsh@$DSH_VERSION already installed."
else
    INSTALLED_OK=false
    for _registry in "" "https://registry.npmjs.org" "https://registry.npmmirror.com"; do
        _npm_args=(install -g --ignore-scripts --omit=dev --no-audit --no-fund --loglevel=error "@deepseek-ai/dsh@$DSH_VERSION")
        _label="default registry"
        if [ -n "$_registry" ]; then
            _npm_args+=(--registry="$_registry")
            _label="$_registry"
        fi
        echo "  -> npm install via $_label"
        if npm "${_npm_args[@]}"; then
            INSTALLED_OK=true
            break
        fi
        echo "  [WARN] install via $_label failed — trying next source"
    done
    if ! $INSTALLED_OK; then
        echo "  [ERROR] Could not install @deepseek-ai/dsh@$DSH_VERSION from any registry."
        echo "  [ERROR] Check network access, or run: npm install -g @deepseek-ai/dsh@$DSH_VERSION"
        exit 1
    fi
fi

INSTALLED_VERSION="$(node -p "require('$DSH_DIR/package.json').version" 2>/dev/null || true)"
if [ "$INSTALLED_VERSION" != "$DSH_VERSION" ]; then
    echo "  [ERROR] Installed version is '${INSTALLED_VERSION:-missing}', expected '$DSH_VERSION'."
    echo "  [ERROR] Update the patch set and this script together before changing DSH_VERSION."
    exit 1
fi
DSH_PKGS="$DSH_DIR/node_modules/@deepseek-ai"
echo "  [OK] @deepseek-ai/dsh@$INSTALLED_VERSION at $DSH_DIR"

echo "==> [3/7] Installing sharp WebAssembly fallback..."
SHARP_VERSION="$(node -p "require('$DSH_DIR/node_modules/sharp/package.json').version" 2>/dev/null || true)"
WASM_DIR="$DSH_DIR/node_modules/@img/sharp-wasm32"
WASM_VERSION=""
if [ -f "$WASM_DIR/package.json" ]; then
    WASM_VERSION="$(node -p "require('$WASM_DIR/package.json').version" 2>/dev/null || true)"
fi
if [ -z "$SHARP_VERSION" ]; then
    echo "  [WARN] sharp not found in the DSH tree — skipping the WebAssembly fallback."
elif [ "$WASM_VERSION" = "$SHARP_VERSION" ]; then
    echo "  [SKIP] @img/sharp-wasm32@$SHARP_VERSION already present."
else
    SHARP_OK=false
    for _registry in "" "https://registry.npmjs.org" "https://registry.npmmirror.com"; do
        _npm_args=(install --no-save --ignore-scripts --no-package-lock --omit=dev --no-audit --no-fund --loglevel=error "@img/sharp-wasm32@$SHARP_VERSION")
        _label="default registry"
        if [ -n "$_registry" ]; then
            _npm_args+=(--registry="$_registry")
            _label="$_registry"
        fi
        if (cd "$DSH_DIR" && npm "${_npm_args[@]}"); then
            SHARP_OK=true
            break
        fi
        echo "  [WARN] sharp wasm install via $_label failed — trying next source"
    done
    if ! $SHARP_OK; then
        echo "  [ERROR] Could not install @img/sharp-wasm32@$SHARP_VERSION."
        echo "  [ERROR] Image attachments need this fallback on Android. Fix network/registry access and re-run."
        exit 1
    fi
    echo "  [OK] @img/sharp-wasm32@$SHARP_VERSION installed."
fi

echo "==> [4/7] Applying Termux patches..."
PATCH_TARGETS=(
    "01-terminal-bash-android-shell.patch|$DSH_PKGS/dsh-terminal-bash"
    "02-session-persistence-jsonl-link-rename.patch|$DSH_PKGS/dsh-session-persistence-jsonl"
    "03-subprocess-local-android.patch|$DSH_PKGS/dsh-subprocess-local"
    "04-native-command-termux-open.patch|$DSH_PKGS/dsh-native-command"
    "05-sandbox-local-proot-runner.patch|$DSH_PKGS/dsh-sandbox-local"
    "06-util-ripgrep-android.patch|$DSH_PKGS/dsh-util-ripgrep"
    "07-node-addon-system-flock-android.patch|$DSH_PKGS/node-addon-system"
    "08-node-addon-require-builtin-expose-internals.patch|$DSH_DIR/node_modules/node-addon-require-builtin"
    "09-session-persistence-sqlite-link-rename.patch|$DSH_PKGS/dsh-session-persistence-sqlite"
    "10-attachment-local-android-fsync-link.patch|$DSH_PKGS/dsh-attachment-local"
)
PATCH_FAILED=false
for _entry in "${PATCH_TARGETS[@]}"; do
    _file="${_entry%%|*}"
    _dir="${_entry#*|}"
    _patch="$REPO_DIR/patches/$_file"
    if [ ! -f "$_patch" ]; then
        echo "  [ERROR] patch file missing: $_patch"
        PATCH_FAILED=true
        continue
    fi
    if [ ! -d "$_dir" ]; then
        echo "  [ERROR] patch target package missing: $_dir"
        PATCH_FAILED=true
        continue
    fi
    if (cd "$_dir" && patch -p1 --dry-run --forward --batch < "$_patch" >/dev/null 2>&1); then
        if (cd "$_dir" && patch -p1 --forward --batch < "$_patch" >/dev/null 2>&1); then
            echo "  [OK] $_file"
        else
            echo "  [ERROR] $_file failed to apply"
            PATCH_FAILED=true
        fi
    elif (cd "$_dir" && patch -p1 --dry-run --reverse --batch < "$_patch" >/dev/null 2>&1); then
        echo "  [SKIP] $_file (already applied)"
    else
        echo "  [ERROR] $_file does not apply to $(basename "$_dir") — the DSH package sources changed"
        PATCH_FAILED=true
    fi
done
if $PATCH_FAILED; then
    echo "  [ERROR] One or more patches failed; the installation is incomplete."
    echo "  [ERROR] Verify the patch set against DSH $DSH_VERSION before installing."
    exit 1
fi

echo "==> [5/7] Building native modules..."
PTY_DIR="$DSH_DIR/node_modules/node-pty"
PTY_NODE="$PTY_DIR/build/Release/pty.node"
NODE_GYP_JS=""
for _candidate in "$NPM_ROOT/npm/node_modules/node-gyp/bin/node-gyp.js" "$PREFIX/lib/node_modules/npm/node_modules/node-gyp/bin/node-gyp.js"; do
    if [ -f "$_candidate" ]; then
        NODE_GYP_JS="$_candidate"
        break
    fi
done
if [ -f "$PTY_NODE" ]; then
    echo "  [SKIP] node-pty build already present."
else
    echo "  -> Building node-pty for Termux..."
    if (cd "$PTY_DIR" && env -u CFLAGS -u CXXFLAGS -u CPPFLAGS node scripts/prebuild.js); then
        echo "  [OK] node-pty prebuilt binary available."
    elif [ -n "$NODE_GYP_JS" ] && [ -f "$NODE_INCLUDE/node_api.h" ]; then
        if (cd "$PTY_DIR" && env -u CFLAGS -u CXXFLAGS -u CPPFLAGS node "$NODE_GYP_JS" rebuild --nodedir="$PREFIX"); then
            echo "  [OK] node-pty compiled."
        fi
    fi
    if [ ! -f "$PTY_NODE" ]; then
        echo "  [ERROR] node-pty build failed."
        echo "  [ERROR] Check that clang, make, python3, npm and node headers under $NODE_INCLUDE are installed."
        exit 1
    fi
fi
SUB_DIR="$DSH_PKGS/dsh-subprocess-local"
if [ -f "$SUB_DIR/scripts/ensure-spawn-helper.mjs" ]; then
    (cd "$SUB_DIR" && node scripts/ensure-spawn-helper.mjs) && echo "  [OK] subprocess spawn-helper permissions checked."
fi

echo "  -> Building node-addon-system flock binding for Android..."
ADDON_DIR="$DSH_PKGS/node-addon-system"
ADDON_SHIM="$DSH_PKGS/node-addon-system-android-arm64"
ADDON_NODE="$ADDON_SHIM/bin/system.node"
if [ -f "$ADDON_DIR/src/flock.c" ]; then
    ADDON_VERSION="$(node -p "require('$ADDON_DIR/package.json').version" 2>/dev/null || echo 0.0.0)"
    mkdir -p "$ADDON_SHIM/bin"
    if [ ! -f "$ADDON_NODE" ] || [ "$ADDON_DIR/src/flock.c" -nt "$ADDON_NODE" ]; then
        if [ ! -f "$NODE_INCLUDE/node_api.h" ]; then
            echo "  [ERROR] Node headers not found at $NODE_INCLUDE."
            exit 1
        fi
        if ! clang -shared -fPIC -I"$NODE_INCLUDE" -o "$ADDON_NODE" "$ADDON_DIR/src/flock.c"; then
            echo "  [ERROR] flock native addon build failed."
            exit 1
        fi
        chmod 755 "$ADDON_NODE"
        echo "  [OK] flock addon compiled."
    else
        echo "  [SKIP] flock addon already built."
    fi
    cat > "$ADDON_SHIM/package.json" <<EOF
{
  "name": "@deepseek-ai/node-addon-system-android-arm64",
  "version": "$ADDON_VERSION",
  "description": "Termux Android-arm64 system addon: compiled flock binding for @deepseek-ai/node-addon-system.",
  "license": "BSD-3-Clause",
  "os": ["android"],
  "cpu": ["arm64"],
  "files": ["bin/"]
}
EOF
else
    echo "  [ERROR] node-addon-system source (src/flock.c) not found; session locking will not work."
    exit 1
fi

echo "==> [6/7] Verifying installation..."
if (cd "$DSH_DIR" && node -e "require('node-pty'); require('sharp'); require('$ADDON_NODE'); console.log('ok')" >/dev/null 2>&1); then
    echo "  [OK] node-pty, sharp and flock addon load."
else
    echo "  [ERROR] A native module or sharp failed to load."
    (cd "$DSH_DIR" && node -e "require('node-pty'); require('sharp'); require('$ADDON_NODE')") || true
    exit 1
fi

if (cd "$DSH_DIR" && node --input-type=module -e "import { open } from 'node:fs/promises'; import { join } from 'node:path'; import { tryLockExclusive } from '@deepseek-ai/node-addon-system/flock'; const f = await open(join(process.cwd(), '.dsh-flock-check'), 'w'); await tryLockExclusive(f.fd); await f.close();" >/dev/null 2>&1); then
    rm -f "$DSH_DIR/.dsh-flock-check"
    echo "  [OK] session flock works."
else
    echo "  [ERROR] session flock check failed."
    exit 1
fi

RG_PATH="$(cd "$DSH_DIR" && node --input-type=module -e "import { resolveRgPath } from '@deepseek-ai/dsh-util-ripgrep'; console.log(await resolveRgPath());" 2>/dev/null || true)"
if [ -n "$RG_PATH" ] && [ -x "$RG_PATH" ]; then
    echo "  [OK] ripgrep resolves to $RG_PATH"
else
    echo "  [ERROR] ripgrep resolution failed; install the Termux ripgrep package (pkg install ripgrep)."
    exit 1
fi

if command -v proot >/dev/null 2>&1 && proot -b /:/ -b /dev:/dev -b /proc:/proc true >/dev/null 2>&1; then
    echo "  [OK] proot sandbox runner usable."
else
    echo "  [WARN] proot not usable; DSH's bash sandbox degrades to SandboxUnavailableError."
fi

if command -v termux-open >/dev/null 2>&1; then
    echo "  [OK] termux-open available (native file open/reveal)."
else
    echo "  [WARN] termux-open not found; native file open/reveal is unavailable (pkg install termux-tools)."
fi

echo "  dsh: $(node --expose-internals "$DSH_DIR/lib/bin.js" --version 2>/dev/null || echo 'version check failed')"

echo "==> [7/7] Making the dsh command launch with --expose-internals and a larger heap..."
DSH_BIN_JS="$DSH_DIR/lib/bin.js"
NODE_BIN="$(command -v node)"
DSH_SHEBANG="#!$(command -v env) -S $NODE_BIN --expose-internals --max-old-space-size=3072"
if [ -f "$DSH_BIN_JS" ]; then
    if [ "$(head -1 "$DSH_BIN_JS")" = "$DSH_SHEBANG" ]; then
        echo "  [SKIP] bin.js shebang already includes --expose-internals and --max-old-space-size=3072."
    else
        { printf '%s\n' "$DSH_SHEBANG"; tail -n +2 "$DSH_BIN_JS"; } > "$DSH_BIN_JS.new"
        mv "$DSH_BIN_JS.new" "$DSH_BIN_JS"
        chmod +x "$DSH_BIN_JS"
        echo "  [OK] patched $DSH_BIN_JS shebang."
    fi
fi

_DSH_ALIAS="alias dsh='node --expose-internals --max-old-space-size=3072 \$(npm root -g)/@deepseek-ai/dsh/lib/bin.js'"
_RC_FILE=""
if [ -f "$HOME/.bashrc" ]; then
    _RC_FILE="$HOME/.bashrc"
elif [ -n "${SHELL:-}" ] && [ "${SHELL##*/}" = "zsh" ] && [ -f "$HOME/.zshrc" ]; then
    _RC_FILE="$HOME/.zshrc"
else
    _RC_FILE="$HOME/.bashrc"
    touch "$_RC_FILE"
fi
if grep -qF "$_DSH_ALIAS" "$_RC_FILE" 2>/dev/null; then
    echo "  [SKIP] dsh alias already present in $_RC_FILE"
elif grep -q "alias dsh=" "$_RC_FILE" 2>/dev/null; then
    echo "  [WARN] existing dsh alias in $_RC_FILE lacks --max-old-space-size=3072; update it to: $_DSH_ALIAS"
else
    echo "$_DSH_ALIAS" >> "$_RC_FILE"
    echo "  [OK] Appended dsh alias to $_RC_FILE"
fi

echo ""
echo "==> Installation complete."
echo "Run:  dsh web"
