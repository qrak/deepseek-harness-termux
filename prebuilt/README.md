# dsh-termux — precompiled Termux deployment (Plan B)

English | [简体中文](README.zh-CN.md)

---

Installs the patched [`@deepseek-ai/dsh`](https://github.com/deepseek-ai/deepseek-harness)
0.4.0-rc.1 globally on Termux **without compiling anything**: the native modules
(`node-pty`, plus the `node-addon-system` flock binding) ship prebuilt for
**android-arm64** (N-API — ABI stable across Node versions), so no `clang`, `make`,
or multi-minute builds are needed.

> [!IMPORTANT]
> The old upstream release `v0.1.0-termux.1` (DSH `0.1.0-rc.6`) is **obsolete** and **not compatible** with DSH `0.4.0-rc.1`; this tree publishes `v0.4.0-rc.1-termux.1`. If `releases/latest` still points to the old release, use Plan A (`bash install.sh`); after it, build and install the local tarball (`MODES=layered bash scripts/build-prebuilt.sh`, then `npm i -g --allow-scripts="file:$PWD/dsh-termux.tgz" ./dsh-termux.tgz`).
>
> The **layered** variant is tested end-to-end. The **vendored** `dsh-termux-full.tgz` is experimental/unverified: its `npm i -g` install stalled in testing. Prefer Plan A or the layered variant.

On npm 12 (Termux npm 12.2.3), remote tarballs and lifecycle scripts are blocked by default; the install commands below pass the required flags. Older npm versions can omit the flags.

## Install — two variants

### Vendored (experimental/unverified, large)

```bash
npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz
dsh web
```

Bundles the **entire patched dsh + node_modules** (natives and sharp's wasm
included) — one self-contained artifact, plain `npm i -g`, no postinstall.
The vendored install is currently **experimental/unverified**: the npm install
of this large bundle stalled in testing; prefer Plan A or the layered variant.

### Layered (small, tested) — recommended

```bash
npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz
dsh web
```

A postinstall fetches `@deepseek-ai/dsh@0.4.0-rc.1` from the npm registry (with
npmjs→npmmirror fallback), installs the matching sharp WebAssembly fallback,
applies the bundled patches, and drops in the prebuilt natives. Small artifact;
needs the registry at install time. **Recommended Plan B variant** (tested
end-to-end).

## What the postinstall does (layered variant)

1. `npm install -g --ignore-scripts --omit=dev @deepseek-ai/dsh@0.4.0-rc.1` (nothing compiles)
2. Installs `@img/sharp-wasm32` at the installed sharp version (image attachments)
3. Applies the Termux source patches bundled in `patches/`
4. Drops in the prebuilt natives:
   - `node-pty/build/Release/pty.node`
   - `@deepseek-ai/node-addon-system-android-arm64/bin/system.node` (flock binding)
5. Verifies node-pty, sharp and flock, then patches `dsh/lib/bin.js`'s shebang so
   the `dsh` bin always runs with `--expose-internals`

Everything is idempotent — re-running the install re-applies patches and
natives (npm re-extracts `dsh` first).

## Requirements

- Termux on **arm64** (aarch64) — this package ships android-arm64 binaries
  only
- Node.js `^24.22.3` or `>=26.13.1` and npm (the same Node requirement as
  `@deepseek-ai/dsh`; Termux: `pkg install nodejs npm`)
- `patch` (`pkg install patch`) — used by the layered variant to apply the
  source patches
- `ripgrep` (`pkg install ripgrep`) — needed by the glob/grep tools
- Optional: `proot` (`pkg install proot`) — enables the partial bash sandbox
  runner on Android

## Rebuilding the prebuilt packages (for maintainers)

Run on an arm64 Termux device:

```bash
# 1. get a working patched install (compiles node-pty/flock once)
bash install.sh
# 2. package the tarballs (both modes by default)
DSH_DIR="$(npm root -g)/@deepseek-ai/dsh" bash scripts/build-prebuilt.sh
#    MODES=layered | MODES=full to build only one
# 3. publish a release built from this tree, then users can install from the
#    releases/latest/download URLs above (until then install the local .tgz)
```

The natives are N-API and stay ABI-compatible across Node versions; rebuild
when the patches, node-pty, or the bundled packages change (and update
`DSH_VERSION` in `install.js` only together with a revalidated patch set).

## Notes

- The `dsh` bin (installed by `@deepseek-ai/dsh` itself, or by the vendored
  package) runs with `--expose-internals` automatically via the patched
  shebang.
- Mobile UI plugins are **not** installed by either variant; DSH 0.4 includes
  its own responsive Web layout.
