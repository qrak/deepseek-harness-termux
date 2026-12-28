# deepseek-harness-termux

**Run the full [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) (`@deepseek-ai/dsh`) on Android / Termux.**

English | [简体中文](README.zh-CN.md)

---

`deepseek-harness-termux` is a public fork of the original [Vengisk/deepseek-harness-termux](https://github.com/Vengisk/deepseek-harness-termux) port, maintained by [qrak](https://github.com/qrak). It is a community-maintained compatibility layer that ports the official `@deepseek-ai/dsh` agent harness to Android environments running [Termux](https://termux.com/). The official npm package targets glibc-based Linux distributions and depends on native modules that fail to build or misbehave on Android's Bionic libc. Instead of disabling the affected features, this repository patches their sources for Termux.

Patches are generated with `diff -u` against the pristine npm tarballs for the DSH `0.4.0-rc.1` dependency set (`@deepseek-ai/dsh@0.4.0-rc.1`, `node-addon-require-builtin@0.1.10`, and `@deepseek-ai/node-addon-system@0.1.2`). Revalidate them before changing `DSH_VERSION`.

## Feature Status

| Component | Status | Notes |
|---|---|---|
| `dsh web` | ✅ Working | Boots on Termux Node with the patched stack; verified with an isolated install |
| Terminal (PTY) | ✅ Working | `node-pty` compiles against Termux and the default shell resolves to `${PREFIX}/bin/bash` |
| Subprocess tools | ✅ Working | Android is handled with the Linux process inspector |
| Session persistence | ✅ Working | JSONL is the default provider; optional SQLite is patched too. The `node-addon-system` flock binding is compiled for Android |
| Internal module access | ✅ Fixed | `node-addon-require-builtin` has no Android binary; Node's `--expose-internals` fallback is enabled |
| Large sessions | ✅ Working | `dsh` shebang and alias set `--max-old-space-size=3072` |
| Glob / grep | ✅ Working | Uses system `rg` when `@vscode/ripgrep` has no android-arm64 platform package |
| Bash sandbox | ⚠️ Limited | Uses `proot` as a partial runner on Android; `bwrap` and Landlock are unavailable |
| Image attachments | ✅ Working | Installs `@img/sharp-wasm32` matching the installed sharp version |
| Native file open / reveal | ✅ Working | Routes through `termux-open` (from `termux-tools`) |
| Directory picker | ✅ Working | DSH 0.4 automatically selects the in-app browser picker on Android |
| Mobile UI | ✅ Working | DSH 0.4 includes its own responsive Web layout; no third-party mobile plugin is installed |

## Prerequisites

- **Termux** from [F-Droid](https://f-droid.org/en/packages/com.termux/) (the Play Store version is unsupported)
- **arm64** (aarch64) device — the prebuilt native modules target android-arm64
- **Node.js `^24.22.3` or `>=26.13.1`** (the engine requirement of `@deepseek-ai/dsh@0.4.0-rc.1`); Termux `nodejs` provides 26.x
- **Build toolchain** for the compile-on-device installer:

  ```bash
  pkg update -y && pkg upgrade -y
  pkg install -y nodejs npm clang binutils make python patch git proot ripgrep termux-tools ndk-sysroot
  ```

  `install.sh` installs missing packages automatically; installing them manually is only required when you want to control the package list.
- **Internet connection** for downloading packages

## Installation

### Plan A — compile on device (install.sh)

Builds `node-pty` and a small `flock` N-API addon with Termux clang, installs the pinned DSH and sharp WebAssembly fallback, and applies all patches:

```bash
git clone https://github.com/qrak/deepseek-harness-termux.git
cd deepseek-harness-termux
bash install.sh
```

The installer is idempotent: an installed matching DSH version, existing native builds, and already-applied patches are reused. It also:

- installs the Termux system packages listed above;
- pins `@deepseek-ai/dsh@0.4.0-rc.1` (override with `DSH_VERSION` only together with a revalidated patch set);
- installs `@img/sharp-wasm32` at the installed sharp version;
- compiles `node-pty` with the Termux Node headers and compiles `@deepseek-ai/node-addon-system`'s `flock.c` into an android-arm64 platform package;
- verifies `node-pty`, `sharp`, `flock`, `ripgrep` resolution, and `proot`;
- patches `lib/bin.js` so `dsh` runs with `--expose-internals --max-old-space-size=3072`, and appends a `dsh` alias to `~/.bashrc` or `~/.zshrc` without overwriting existing configuration.

After install, `dsh` is usable directly: the installed `bin.js` shebang carries `--expose-internals --max-old-space-size=3072`, and the alias covers interactive shells.

### Plan B — precompiled native modules (optional, no compilation)

> [!IMPORTANT]
> The old upstream release `v0.1.0-termux.1` (DSH `0.1.0-rc.6`) remains **obsolete** and **not compatible** with DSH `0.4.0-rc.1`; the current release of this tree is `v0.4.0-rc.1-termux.1`. For a local build from a working Plan A install:
>
> ```bash
> MODES=layered bash scripts/build-prebuilt.sh
> npm i -g --allow-scripts="file:$PWD/dsh-termux.tgz" ./dsh-termux.tgz   # layered (tested)
> ```
>
> The **layered** variant is the tested Plan B path. The **vendored** `dsh-termux-full.tgz` is experimental/unverified: its `npm i -g` install stalled in testing. Prefer Plan A or the layered variant.

No compilation: `node-pty` and the `flock` addon ship prebuilt for android-arm64, and the patches are applied by the installer.

```bash
npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz   # layered (tested)
npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz   # vendored (experimental)
dsh web
```

On npm 12 (Termux npm 12.2.3), remote tarballs and lifecycle scripts are blocked by default; the commands above pass the required flags. Older npm versions can omit the flags.

The layered variant fetches DSH from the registry and applies the patches at install time. The vendored variant bundles the full tree but is currently unverified. See [`prebuilt/README.md`](prebuilt/README.md) for both variants, requirements (`patch`, `ripgrep`), and maintainer rebuild steps.

## Usage

Start the Web UI:

```bash
dsh web
```

`--expose-internals` is required because DSH accesses Node.js internal modules (for HMR and profile resolution). Android's default V8 heap limit (~1.1 GiB) is too small for large sessions, so the installed `dsh` bin and the optional shell alias also set `--max-old-space-size=3072`. When invoking the script manually use:

```bash
node --expose-internals --max-old-space-size=3072 "$(npm root -g)/@deepseek-ai/dsh/lib/bin.js" web
```

## Patches

| Patch | Package | What it does |
|---|---|---|
| [`01-terminal-bash-android-shell.patch`](patches/01-terminal-bash-android-shell.patch) | `dsh-terminal-bash` | Resolves a shell binary that exists on Termux (no `/bin/bash` on Android) |
| [`02-session-persistence-jsonl-link-rename.patch`](patches/02-session-persistence-jsonl-link-rename.patch) | `dsh-session-persistence-jsonl` | Falls back to atomic `rename(2)` when `link(2)` is denied with `EACCES`/`EPERM` |
| [`03-subprocess-local-android.patch`](patches/03-subprocess-local-android.patch) | `dsh-subprocess-local` | Treats `android` like `linux` for process inspection, terminal activity, and process-group liveness |
| [`04-native-command-termux-open.patch`](patches/04-native-command-termux-open.patch) | `dsh-native-command` | Opens/reveals paths with `termux-open` on Android and enables native-path actions |
| [`05-sandbox-local-proot-runner.patch`](patches/05-sandbox-local-proot-runner.patch) | `dsh-sandbox-local` | Adds a `proot` runner for Android with partial enforcement |
| [`06-util-ripgrep-android.patch`](patches/06-util-ripgrep-android.patch) | `dsh-util-ripgrep` | Falls back to system `rg` when `@vscode/ripgrep` has no android-arm64 platform package |
| [`07-node-addon-system-flock-android.patch`](patches/07-node-addon-system-flock-android.patch) | `node-addon-system` | Allows the Android platform addon package; `install.sh` compiles its `flock.c` binding |
| [`08-node-addon-require-builtin-expose-internals.patch`](patches/08-node-addon-require-builtin-expose-internals.patch) | `node-addon-require-builtin` | Uses Node's `--expose-internals` fallback when the desktop native binding is unavailable |
| [`09-session-persistence-sqlite-link-rename.patch`](patches/09-session-persistence-sqlite-link-rename.patch) | `dsh-session-persistence-sqlite` | Falls back to atomic `rename(2)` when `link(2)` is denied; applies to the optional SQLite provider |
| [`10-attachment-local-android-fsync-link.patch`](patches/10-attachment-local-android-fsync-link.patch) | `dsh-attachment-local` | Tolerates denied ancestor directory fsync and `link(2)`; publishes images and files through `rename(2)` or copy fallbacks |

See [`docs/termux-ripgrep-fix.md`](docs/termux-ripgrep-fix.md) for the ripgrep failure and recovery procedure.

## Compatibility Notes

- **Platform detection**: `process.platform` is `android` on Termux, so upstream `platform === "linux"` branches are extended to accept `android` where the Linux implementation is the correct one.
- **Bash sandbox**: `bubblewrap` requires user namespaces and mount access that Android denies, and Landlock has no Android package. The patched sandbox provider selects `proot` with `partial` enforcement: workspace/temp binds work, but read-only enforcement is not guaranteed. Without `proot`, the sandbox reports `SandboxUnavailableError` instead of crashing.
- **Native modules**: `node-pty` is compiled against Termux; the `node-addon-system` flock addon is compiled into a local android-arm64 platform package. `koffi` is only loaded by Windows code paths in DSH and is not built on Termux.
- **`--expose-internals`**: `node-addon-require-builtin` ships native bindings for desktop platforms only. The patch falls back to Node's `--expose-internals` access; the installer bakes the flag into the `dsh` shebang and alias, together with `--max-old-space-size=3072`.
- **Large sessions**: Android's Node default heap limit is ~1.1 GiB. The installer adds `--max-old-space-size=3072` to the `dsh` shebang and alias; override it with `NODE_OPTIONS=--max-old-space-size=<MiB>` when a device needs a different ceiling.
- **Worker internals access**: without the native binding, worker threads that clear `execArgv` and load the profile-resolution bootstrap (the experimental inspector package) need `--expose-internals` passed explicitly; the current patch set does not add it to those workers.
- **Termux paths**: `termux-open` launches the Android VIEW intent for files and directories (provided by `termux-tools`).
- **File associations**: Android exposes no desktop-style application list to DSH; open/reveal use the default `termux-open` intent.
- **Responsive UI**: DSH 0.4 has a built-in narrow-screen layout (rail/drawer); the installer does not add third-party mobile UI plugins.

## Project Structure

```
deepseek-harness-termux/
├── README.md
├── README.zh-CN.md
├── LICENSE
├── install.sh
├── docs/
│   └── termux-ripgrep-fix.md
├── scripts/
│   ├── build-prebuilt.sh
│   └── fix-dsh-glob-rg.sh
├── prebuilt/
│   ├── package.json
│   ├── install.js
│   ├── bin/dsh
│   ├── README.md
│   └── README.zh-CN.md
└── patches/
    ├── 01-terminal-bash-android-shell.patch
    ├── 02-session-persistence-jsonl-link-rename.patch
    ├── 03-subprocess-local-android.patch
    ├── 04-native-command-termux-open.patch
    ├── 05-sandbox-local-proot-runner.patch
    ├── 06-util-ripgrep-android.patch
    ├── 07-node-addon-system-flock-android.patch
    ├── 08-node-addon-require-builtin-expose-internals.patch
    ├── 09-session-persistence-sqlite-link-rename.patch
    └── 10-attachment-local-android-fsync-link.patch
```

## Acknowledgements

- **[DeepSeek AI](https://github.com/deepseek-ai)** for the [deepseek-harness](https://github.com/deepseek-ai/deepseek-harness) agent framework.
- **[Vengisk](https://github.com/Vengisk)** for the original [deepseek-harness-termux](https://github.com/Vengisk/deepseek-harness-termux) Termux port.
- **Termux Community** for the Android terminal environment.
- **node-pty**, **koffi**, and **sharp** maintainers.

## License

MIT — same as the original [deepseek-harness](https://github.com/deepseek-ai/deepseek-harness). See [LICENSE](LICENSE).

---

*Public fork of the original [Vengisk/deepseek-harness-termux](https://github.com/Vengisk/deepseek-harness-termux) port, maintained by [qrak](https://github.com/qrak) — not an official DeepSeek product.*
