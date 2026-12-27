# Release guide (Termux arm64)

This document covers building, verifying, and publishing the prebuilt
Termux artifacts for `dsh-termux`. The tracked test/CI workflow is separate;
this guide is about GitHub releases.

> The previous upstream release `v0.1.0-termux.1` targets DSH `0.1.0-rc.6`.
> It is obsolete for the current tree, which targets DSH `0.4.0-rc.1`.
> Do not reuse that tag or its assets.

## Release identity

- **Tag:** `v` + the version in `prebuilt/package.json`.
  For the current tree: `0.4.0-rc.1-termux.1` -> `v0.4.0-rc.1-termux.1`.
  Allowed shape: `v<dsh-version>-termux.<n>`.
- **Assets:**
  - `dsh-termux.tgz` - layered, small; the postinstall fetches
    `@deepseek-ai/dsh@0.4.0-rc.1` from npm and applies the bundled patches.
  - `dsh-termux-full.tgz` - vendored, about 100 MB; bundles the patched DSH
    and its `node_modules`. Currently experimental/unverified.
  - `SHA256SUMS` - checksums of both tarballs.
- **Pinned DSH version:** `prebuilt/install.js` (`DSH_VERSION`). Bump it
  together with `prebuilt/package.json`, the tag, and a revalidated patch set.

## What `.github/workflows/release.yml` does

Triggers:

- pushing a tag matching `v*`;
- `workflow_dispatch` with an existing `tag` input.

The job runs on `ubuntu-24.04` and:

1. validates the tag shape and checks that the tag exists and equals
   `v<prebuilt/package.json version>` at that tag;
2. creates a **draft** GitHub Release with release notes and install links;
3. leaves an existing release untouched (idempotent retry).

It never builds, uploads assets, or publishes a release. Its permissions are
`contents: write`; it uses the repository's `github.token`, the preinstalled
`gh` and `jq`, and no `actions/checkout` or third-party action.

### Why the workflow does not build the tarballs

The artifacts contain Android/Bionic arm64 native modules (`node-pty` and the
`@deepseek-ai/node-addon-system` flock binding).

- GitHub-hosted Ubuntu runners are glibc/x86_64 and cannot produce or execute
  those Bionic binaries; an Ubuntu arm64 runner still is not Termux.
- `termux/termux-docker` can emulate Termux in a container, but its
  maintainers state it is not compatible with GitHub Actions (root package
  manager restrictions, `/__e/node20` for JavaScript actions, and DNS/proot
  workarounds). A workflow based on it would be fragile, not a reliable
  release gate.
- An Android NDK cross-compile on a hosted runner can emit an ELF file, but
  it cannot run `require('node-pty')`, `sharp`, or the flock binding under
  Android. Shipping a binary that was never executed on the target platform
  is not acceptable for this package.
- A self-hosted Termux runner is possible with extra glibc/proot setup, but
  is not assumed here: a job targeting a missing runner would stay queued.

Build and runtime verification therefore happen on a real Termux arm64
device, and the upload is deliberate and manual.

## Building on Termux arm64

Prerequisites on the device:

```bash
pkg install nodejs npm clang binutils make python patch git proot ripgrep termux-tools ndk-sysroot
```

`install.sh` checks and installs the same set. Use a clean checkout of the
release tag and a working patched DSH install:

```bash
git fetch --tags
git checkout v0.4.0-rc.1-termux.1
bash install.sh
DSH_DIR="$(npm root -g)/@deepseek-ai/dsh" bash scripts/build-prebuilt.sh
```

`MODES=layered` or `MODES=full` builds only one variant. The script writes
`dsh-termux.tgz` and `dsh-termux-full.tgz` into the repository root; both are
gitignored. Use Termux's own `node`, `npm`, and `tar` (the default on Termux).

The vendored tarball keeps the `lib/bin.js` shebang from `DSH_DIR` when it
already contains `--expose-internals --max-old-space-size=3072`. Build from an install whose shebang
points to the Termux node binary, not an isolated test wrapper:

```bash
tar -xOzf dsh-termux-full.tgz package/lib/bin.js | head -1
# expected prefix:
# #!/data/data/com.termux/files/usr/bin/env -S /data/data/com.termux/files/usr/bin/node --expose-internals --max-old-space-size=3072
```

Stage the results outside the repository and checksum them:

```bash
VERSION="$(node -p "require('./prebuilt/package.json').version")"
STAGE="../release-assets-v$VERSION"
mkdir -p "$STAGE"
cp dsh-termux.tgz dsh-termux-full.tgz "$STAGE/"
(cd "$STAGE" && sha256sum dsh-termux.tgz dsh-termux-full.tgz > SHA256SUMS)
rm -f dsh-termux.tgz dsh-termux-full.tgz   # only the tarballs built above
```

Check `git status` before continuing; no tarball, binary, or local path
belongs in a tracked file or commit.

## Verifying the artifacts

### Tarball contents and manifest

```bash
tar -tzf "$STAGE/dsh-termux.tgz" | sort
tar -xOzf "$STAGE/dsh-termux.tgz" package/package.json
tar -xOzf "$STAGE/dsh-termux-full.tgz" package/package.json
```

Expected: the layered archive contains `install.js`, `bin/dsh`, all
`patches/*.patch`, and both `prebuilt/android-arm64/*.node`; the full archive
contains `package/lib/bin.js`, the bundled `node_modules`, the node-pty
prebuild, `@img/sharp-wasm32`, and the Android system addon. Both package
manifests report the tag's version.

### Layered install in a fresh isolated prefix

Use a new HOME and prefix so a live profile is never touched:

```bash
ISO="$HOME/tmp/release-iso"
mkdir -p "$ISO/home" "$ISO/prefix"
cp "$STAGE/dsh-termux.tgz" "$ISO/dsh-termux.tgz"
HOME="$ISO/home" npm i -g --prefix "$ISO/prefix" --no-audit --no-fund \
  --allow-scripts="file:$ISO/dsh-termux.tgz" "$ISO/dsh-termux.tgz"
"$ISO/prefix/bin/dsh" --version
```

> **npm 12 policy (verified with Termux npm 12.2.3):** npm 12 blocks remote
> tarball fetches (`EALLOWREMOTE`) and lifecycle scripts unless allowed. A
> plain `npm i -g <tarball>` installs only the wrapper and skips `postinstall`,
> so `bin/dsh` is missing. The release URLs require both flags with the exact
> URL as the script allow entry:

```bash
URL=https://github.com/OWNER/REPO/releases/latest/download
npm i -g --allow-remote=all --allow-scripts="$URL/dsh-termux.tgz" "$URL/dsh-termux.tgz"
npm i -g --allow-remote=all --allow-scripts="$URL/dsh-termux-full.tgz" "$URL/dsh-termux-full.tgz"
```

> `--allow-scripts` must match the exact tarball source: the URL for a remote
> install, or the exact `file:` spec for a local tarball. The isolated-prefix
> command above uses the verified local form. A download-and-install fallback
> for the layered tarball is:

```bash
curl -fLO "$URL/dsh-termux.tgz"
npm i -g --allow-scripts="file:$PWD/dsh-termux.tgz" "$PWD/dsh-termux.tgz"
```

> On npm releases without these policies, omit the flags. If `bin/dsh` is
> missing after a layered install, look for a blocked-script warning and rerun
> with the matching allow entry.

The install must finish with `bin/dsh` present and `dsh --version` printing
`0.4.0-rc.1`. Confirm all patches are present in the installed tree (reverse
dry-run succeeds):

```bash
DSH_INSTALL="$ISO/prefix/lib/node_modules/@deepseek-ai/dsh"
PATCH_DIR="$PWD/patches"
while read -r patch target; do
  (cd "$DSH_INSTALL/node_modules/$target" && \
    patch -p1 --dry-run --reverse --batch --silent < "$PATCH_DIR/$patch") || exit 1
  echo "[OK] $patch"
done <<'PATCHES'
01-terminal-bash-android-shell.patch @deepseek-ai/dsh-terminal-bash
02-session-persistence-jsonl-link-rename.patch @deepseek-ai/dsh-session-persistence-jsonl
03-subprocess-local-android.patch @deepseek-ai/dsh-subprocess-local
04-native-command-termux-open.patch @deepseek-ai/dsh-native-command
05-sandbox-local-proot-runner.patch @deepseek-ai/dsh-sandbox-local
06-util-ripgrep-android.patch @deepseek-ai/dsh-util-ripgrep
07-node-addon-system-flock-android.patch @deepseek-ai/node-addon-system
08-node-addon-require-builtin-expose-internals.patch node-addon-require-builtin
09-session-persistence-sqlite-link-rename.patch @deepseek-ai/dsh-session-persistence-sqlite
PATCHES
```

### Full (vendored) install in a fresh isolated prefix

The vendored variant is experimental. Bound the install and record the actual
result honestly:

```bash
ISO_FULL="$HOME/tmp/release-iso-full"
mkdir -p "$ISO_FULL/home" "$ISO_FULL/prefix"
timeout -k 10s 300s env HOME="$ISO_FULL/home" \
  npm i -g --prefix "$ISO_FULL/prefix" --ignore-scripts --no-audit --no-fund \
  "$STAGE/dsh-termux-full.tgz"
"$ISO_FULL/prefix/bin/dsh" --version
```

If it stalls or fails, keep the variant marked experimental/unverified in
README and release notes; do not advertise it as tested. Clean up any test
processes and verify no server port was left listening.

## Publishing the release

Publish in the same repository whose `/releases/latest/download/...` URLs are
used in the README. A release on a different fork does not update those URLs.

1. Push the tag (or wait for the tag push build): `git push origin
   v0.4.0-rc.1-termux.1`, or run **Release draft** via `workflow_dispatch` and
   pass the existing tag.
2. Wait for `.github/workflows/release.yml` to create the draft release.
3. Attach `dsh-termux.tgz`, `dsh-termux-full.tgz`, and `SHA256SUMS` to the
   draft.
4. Verify assets and checksums, then publish the release.

Keep the release **not** marked as a pre-release when the README install
commands use `/releases/latest/download/`: GitHub's `latest` excludes
pre-releases. The tag itself can still contain an `rc` version.

### Upload from the GitHub web UI

Open the draft release, drag in the three files from `$STAGE`, check the names
and sizes, and select **Publish release** when ready. This avoids handling a
token on the device.

### Upload with GitHub CLI (any workstation with `gh` authenticated)

```bash
TAG=v0.4.0-rc.1-termux.1
REPO=OWNER/REPO
STAGE=../release-assets-v0.4.0-rc.1-termux.1
gh release upload "$TAG" "$STAGE/dsh-termux.tgz" "$STAGE/dsh-termux-full.tgz" "$STAGE/SHA256SUMS" --repo "$REPO" --clobber
gh release view "$TAG" --repo "$REPO" --json isDraft,assets
RELEASE_ID="$(gh api "repos/$REPO/releases/tags/$TAG" --jq .id)"
gh api -X PATCH "repos/$REPO/releases/$RELEASE_ID" -F draft=false
```

### Upload with the REST API (for example from Termux with curl + python3)

Put a token with **Contents: write** for the target repository in `GH_TOKEN`
without echoing it, and never pass it on a command line where it could be
logged. The release must already exist as a draft (created by the workflow).

```bash
TAG=v0.4.0-rc.1-termux.1
REPO=OWNER/REPO
STAGE=../release-assets-v0.4.0-rc.1-termux.1
: "${GH_TOKEN:?set GH_TOKEN to a Contents: write token without printing it}"

api() {
  curl -fsS -H "Authorization: Bearer $GH_TOKEN" \
    -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" "$@"
}

RELEASE_ID="$(api "https://api.github.com/repos/$REPO/releases/tags/$TAG" | \
  python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')"

upload_asset() {
  file="$1"; name="$(basename "$file")"
  existing="$(api "https://api.github.com/repos/$REPO/releases/$RELEASE_ID/assets" | \
    python3 -c 'import json,sys; print(next((a["id"] for a in json.load(sys.stdin) if a["name"]==sys.argv[1]), ""))' "$name")"
  if [ -n "$existing" ]; then
    api -X DELETE "https://api.github.com/repos/$REPO/releases/assets/$existing" >/dev/null
  fi
  curl -fsS -X POST -H "Authorization: Bearer $GH_TOKEN" \
    -H "X-GitHub-Api-Version: 2022-11-28" \
    -H "Content-Type: application/octet-stream" --data-binary @"$file" \
    "https://uploads.github.com/repos/$REPO/releases/$RELEASE_ID/assets?name=$name" >/dev/null
}

for name in dsh-termux.tgz dsh-termux-full.tgz SHA256SUMS; do
  upload_asset "$STAGE/$name"
done
api "https://api.github.com/repos/$REPO/releases/$RELEASE_ID" | \
  python3 -c 'import json,sys; r=json.load(sys.stdin); print("draft=",r["draft"],"assets=",[(a["name"],a["size"],a["state"]) for a in r["assets"]])'
api -X PATCH -H "Content-Type: application/json" -d '{"draft":false}' \
  "https://api.github.com/repos/$REPO/releases/$RELEASE_ID" >/dev/null
```

## Post-publish checks

- The release is public, not draft, and not marked pre-release.
- The API asset list shows all three files with expected sizes and
  `state: uploaded`.
- Downloading both tarballs and running `sha256sum -c SHA256SUMS` passes.
- `https://github.com/OWNER/REPO/releases/latest/download/dsh-termux.tgz`
  redirects to the new asset (assuming this is the latest published release).
- Install the published layered tarball once on Termux in a disposable prefix
  and confirm `dsh --version` reports `0.4.0-rc.1`.

Never commit tokens, credentials, device-specific paths, or the generated
tarballs; release binaries belong only in the GitHub Release assets.

