# Termux ripgrep fallback for glob / grep

## Symptom

On Termux (Android arm64), DSH's glob and grep tools fail with:

```
ripgrep launch failed
```

## Root cause

`@vscode/ripgrep` resolves its platform binary as
`@vscode/ripgrep-${process.platform}-${process.arch}`. On Termux that is
`@vscode/ripgrep-android-arm64`, which does not exist. DSH 0.4 resolves the
binary in `@deepseek-ai/dsh-util-ripgrep` (`resolveRgPath()`), which imports
`@vscode/ripgrep`.

## Fix

`patches/06-util-ripgrep-android.patch` wraps that import in a try/catch. When
the package cannot be resolved, `resolveRgPath()` returns the first existing
path among:

- `RIPGREP_BIN`, when set
- `${PREFIX}/bin/rg`
- `/data/data/com.termux/files/usr/bin/rg`
- `/usr/bin/rg`
- `/usr/local/bin/rg`
- every directory on `PATH`

`resolveRgPath()` resolves once per process and caches the successful result.

Install the system binary with:

```bash
pkg install ripgrep
```

No `@vscode/ripgrep-android-arm64` platform-package shim is created.

## Repository integration

- `install.sh` adds `ripgrep` to the Termux system packages and applies
  `patches/06-util-ripgrep-android.patch`. The installation fails if a patch
  cannot be applied.
- `prebuilt/install.js` applies the same patch and warns when system `rg` is
  missing.
- To re-apply the patch after reinstalling or upgrading DSH:

```bash
bash scripts/fix-dsh-glob-rg.sh
```

  The script locates DSH with `npm root -g` (override with `DSH_ROOT`) and is
  idempotent.

## Verification

```bash
ls -l "${PREFIX}/bin/rg"
cd "$(npm root -g)/@deepseek-ai/dsh"
node --input-type=module -e "import { resolveRgPath } from '@deepseek-ai/dsh-util-ripgrep'; console.log(await resolveRgPath())"
grep -n RIPGREP_BIN node_modules/@deepseek-ai/dsh-util-ripgrep/lib/index.js
```

Restart `dsh web` (or reload `dsh-util-ripgrep`) after patching a running
installation.
