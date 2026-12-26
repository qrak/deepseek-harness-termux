#!/usr/bin/env bash
# Re-apply the Termux system-ripgrep fallback to @deepseek-ai/dsh-util-ripgrep.
# DSH 0.4 resolves the glob/grep ripgrep binary in dsh-util-ripgrep; the patch
# makes that resolver fall back to the system rg when the packaged platform
# package is unavailable (Termux has no @vscode/ripgrep-android-arm64).
# Idempotent. Run after upgrading or reinstalling @deepseek-ai/dsh.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DSH_ROOT="${DSH_ROOT:-$(npm root -g)/@deepseek-ai/dsh}"
TARGET="$DSH_ROOT/node_modules/@deepseek-ai/dsh-util-ripgrep"
PATCH="$REPO_DIR/patches/06-util-ripgrep-android.patch"
RG_SYSTEM="${RG_SYSTEM:-${PREFIX:-/data/data/com.termux/files/usr}/bin/rg}"

if [ ! -x "$RG_SYSTEM" ]; then
    echo "warning: system ripgrep not found at $RG_SYSTEM; install it with: pkg install ripgrep" >&2
fi
if [ ! -d "$TARGET" ]; then
    echo "dsh-util-ripgrep not found: $TARGET" >&2
    exit 1
fi
if [ ! -f "$PATCH" ]; then
    echo "patch not found: $PATCH" >&2
    exit 1
fi

if (cd "$TARGET" && patch -p1 --dry-run --forward --batch < "$PATCH" > /dev/null 2>&1); then
    (cd "$TARGET" && patch -p1 --forward --batch < "$PATCH" > /dev/null)
    echo "patched: $TARGET"
elif (cd "$TARGET" && patch -p1 --dry-run --reverse --batch < "$PATCH" > /dev/null 2>&1); then
    echo "already patched: $TARGET"
else
    echo "patch does not apply to $TARGET — the DSH source changed; revalidate patches/06-util-ripgrep-android.patch" >&2
    exit 1
fi

node --check "$TARGET/lib/index.js"
echo "Checking ripgrep resolution..."
(cd "$DSH_ROOT" && node --input-type=module -e "import { resolveRgPath } from '@deepseek-ai/dsh-util-ripgrep'; console.log(await resolveRgPath());") || true
echo "Restart dsh web (or reload dsh-util-ripgrep) to apply the change to a running instance."
