#!/usr/bin/env bash
# tests/run.sh — syntax, patch-integrity, and documentation consistency checks.
# Usage:
#   bash tests/run.sh
#   DSH_PRISTINE_DIR=/path/to/pristine-extractions bash tests/run.sh
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR"

PATCHES_DIR="$REPO_DIR/patches"
TARBALL_CACHE="${DSH_TARBALL_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/dsh-termux-tarballs}"

PASS=0
FAIL=0
pass() { printf "PASS: %s\n" "$*"; PASS=$((PASS + 1)); }
fail() { printf "FAIL: %s\n" "$*" >&2; FAIL=$((FAIL + 1)); }

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/dsh-termux-tests.XXXXXX")"
cleanup() {
    case "$TMP_ROOT" in
        */dsh-termux-tests.*) rm -rf -- "$TMP_ROOT" ;;
        *) printf "WARN: not cleaning unexpected temp path: %s\n" "$TMP_ROOT" >&2 ;;
    esac
}
trap cleanup EXIT

PRISTINE_MAP="$TMP_ROOT/pristine.tsv"
: > "$PRISTINE_MAP"

check_bash_syntax() {
    local file="$1" output
    if [ ! -f "$file" ]; then
        fail "missing script $file"
        return
    fi
    if output="$(bash -n "$file" 2>&1)"; then
        pass "bash -n $file"
    else
        fail "bash -n $file: $output"
    fi
}
check_node_syntax() {
    local file="$1" output
    if [ ! -f "$file" ]; then
        fail "missing script $file"
        return
    fi
    if output="$(node --check "$file" 2>&1)"; then
        pass "node --check $file"
    else
        fail "node --check $file: $output"
    fi
}

for file in install.sh prebuilt/bin/dsh scripts/*.sh; do
    check_bash_syntax "$file"
done
check_node_syntax prebuilt/install.js

while IFS= read -r file; do
    if output="$(node -e 'try { JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); } catch (error) { console.error(error.message); process.exit(1); }' "$file" 2>&1)"; then
        pass "JSON $file"
    else
        fail "JSON $file: $output"
    fi
done < <(find . -path "./.git" -prune -o -path "./node_modules" -prune -o -type f -name "package.json" -print | LC_ALL=C sort)

if [ -n "${DSH_PRISTINE_DIR:-}" ]; then
    if [ ! -d "$DSH_PRISTINE_DIR" ]; then
        fail "DSH_PRISTINE_DIR is not a directory: $DSH_PRISTINE_DIR"
    else
        if node -e 'const fs = require("fs"); const path = require("path"); const root = process.argv[1]; function emit(dir) { try { const json = JSON.parse(fs.readFileSync(path.join(dir, "package.json"), "utf8")); if (json.name && json.version) process.stdout.write(json.name + "|" + json.version + "|" + dir + "\n"); } catch {} } emit(root); for (const entry of fs.readdirSync(root, { withFileTypes: true })) { if (!entry.isDirectory()) continue; const dir = path.join(root, entry.name); emit(dir); emit(path.join(dir, "package")); }' "$DSH_PRISTINE_DIR" > "$PRISTINE_MAP"; then
            pass "indexed local pristine packages from DSH_PRISTINE_DIR"
        else
            fail "failed to index DSH_PRISTINE_DIR"
        fi
    fi
fi

lookup_pristine() {
    local want_name="$1" want_version="$2" name version dir
    while IFS="|" read -r name version dir; do
        if [ "$name" = "$want_name" ] && [ "$version" = "$want_version" ]; then
            printf "%s\n" "$dir"
            return 0
        fi
    done < "$PRISTINE_MAP"
    return 1
}

PATCH_SPECS=(
    "01-terminal-bash-android-shell.patch|@deepseek-ai/dsh-terminal-bash|0.4.0-rc.1"
    "02-session-persistence-jsonl-link-rename.patch|@deepseek-ai/dsh-session-persistence-jsonl|0.4.0-rc.1"
    "03-subprocess-local-android.patch|@deepseek-ai/dsh-subprocess-local|0.4.0-rc.1"
    "04-native-command-termux-open.patch|@deepseek-ai/dsh-native-command|0.4.0-rc.1"
    "05-sandbox-local-proot-runner.patch|@deepseek-ai/dsh-sandbox-local|0.4.0-rc.1"
    "06-util-ripgrep-android.patch|@deepseek-ai/dsh-util-ripgrep|0.4.0-rc.1"
    "07-node-addon-system-flock-android.patch|@deepseek-ai/node-addon-system|0.1.2"
    "08-node-addon-require-builtin-expose-internals.patch|node-addon-require-builtin|0.1.10"
    "09-session-persistence-sqlite-link-rename.patch|@deepseek-ai/dsh-session-persistence-sqlite|0.4.0-rc.1"
    "10-attachment-local-android-fsync-link.patch|@deepseek-ai/dsh-attachment-local|0.4.0-rc.1"
)

patch_count="$(find "$PATCHES_DIR" -type f -name "*.patch" | wc -l | tr -d " ")"
if [ "$patch_count" -eq "${#PATCH_SPECS[@]}" ]; then
    pass "patches/*.patch count matches pinned list ($patch_count)"
else
    fail "patches/*.patch count is $patch_count, expected ${#PATCH_SPECS[@]}"
fi

idx=0
for entry in "${PATCH_SPECS[@]}"; do
    idx=$((idx + 1))
    file="${entry%%|*}"
    rest="${entry#*|}"
    name="${rest%%|*}"
    version="${rest#*|}"
    spec="${name}@${version}"
    patch_file="$PATCHES_DIR/$file"
    if [ ! -f "$patch_file" ]; then
        fail "missing patch file patches/$file"
        continue
    fi
    source_label=""
    pkgdir=""
    if [ -n "${DSH_PRISTINE_DIR:-}" ]; then
        if local_src="$(lookup_pristine "$name" "$version")"; then
            pkgdir="$TMP_ROOT/pkg-$idx/package"
            mkdir -p "$pkgdir"
            if ! cp -a "$local_src/." "$pkgdir/"; then
                fail "copy $name@$version from DSH_PRISTINE_DIR"
                continue
            fi
            source_label="local pristine"
        else
            if [ -d "$DSH_PRISTINE_DIR" ]; then
                fail "$name@$version not found in DSH_PRISTINE_DIR"
            else
                fail "$name@$version skipped: DSH_PRISTINE_DIR is not a directory"
            fi
            continue
        fi
    else
        flat="$(printf "%s" "${name#@}" | tr "/" "-")"
        tarball="$TARBALL_CACHE/$flat-$version.tgz"
        if [ ! -f "$tarball" ]; then
            mkdir -p "$TARBALL_CACHE"
            pack_out=""
            pack_ok=false
            for attempt in 1 2; do
                if pack_out="$(npm pack --silent --ignore-scripts --pack-destination "$TARBALL_CACHE" "$spec" 2>"$TMP_ROOT/npm-pack-$idx.err")"; then
                    pack_ok=true
                    break
                fi
                if [ "$attempt" -eq 1 ]; then sleep 2; fi
            done
            if [ "$pack_ok" != true ] && [ ! -f "$tarball" ]; then
                fail "npm pack failed for $spec: $(tail -n 3 "$TMP_ROOT/npm-pack-$idx.err" 2>/dev/null || true)"
                continue
            fi
            if [ ! -f "$tarball" ]; then
                last_line="$(printf "%s\n" "$pack_out" | tail -n 1 | tr -d "\r")"
                if [ -n "$last_line" ] && [ -f "$TARBALL_CACHE/$last_line" ]; then
                    tarball="$TARBALL_CACHE/$last_line"
                fi
            fi
        fi
        if [ ! -f "$tarball" ]; then
            fail "tarball not found for $spec"
            continue
        fi
        work="$TMP_ROOT/pkg-$idx"
        mkdir -p "$work"
        if ! tar -xzf "$tarball" -C "$work" 2>"$TMP_ROOT/tar-$idx.err"; then
            fail "extract $tarball: $(cat "$TMP_ROOT/tar-$idx.err")"
            continue
        fi
        if [ ! -d "$work/package" ]; then
            fail "tarball $tarball did not extract package/"
            continue
        fi
        pkgdir="$work/package"
        source_label="npm pack"
    fi
    if ! node -e 'const fs = require("fs"); try { const p = JSON.parse(fs.readFileSync(process.argv[1], "utf8")); process.exit(p.name === process.argv[2] && p.version === process.argv[3] ? 0 : 1); } catch { process.exit(1); }' "$pkgdir/package.json" "$name" "$version"; then
        fail "package identity mismatch for $name@$version ($source_label)"
        continue
    fi
    if (cd "$pkgdir" && patch -p1 --dry-run --forward --batch < "$patch_file" > "$TMP_ROOT/patch-$idx.log" 2>&1); then
        pass "patch $file applies cleanly to $name@$version ($source_label)"
    else
        fail "patch $file does not apply cleanly to $name@$version ($source_label)"
        sed "s/^/    /" "$TMP_ROOT/patch-$idx.log" >&2
    fi
done

if [ -f "$REPO_DIR/tests/checks.mjs" ]; then
    checks_log="$TMP_ROOT/checks.log"
    set +e
    node "$REPO_DIR/tests/checks.mjs" "$REPO_DIR" > "$checks_log" 2>&1
    checks_status=$?
    set -e
    cat "$checks_log"
    checks_pass="$(grep -c "^PASS: " "$checks_log" || true)"
    checks_fail="$(grep -c "^FAIL: " "$checks_log" || true)"
    PASS=$((PASS + checks_pass))
    FAIL=$((FAIL + checks_fail))
    if [ "$checks_status" -ne 0 ] && [ "$checks_fail" -eq 0 ]; then
        fail "tests/checks.mjs exited with status $checks_status"
    fi
else
    fail "missing tests/checks.mjs"
fi

printf "\n"
if [ "$FAIL" -ne 0 ]; then
    printf "FAILED: %d failed, %d passed\n" "$FAIL" "$PASS"
    exit 1
fi
printf "OK: %d passed, 0 failed\n" "$PASS"
