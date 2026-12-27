# AGENTS.md — deepseek-harness-termux

Public Termux/Android compatibility port of `@deepseek-ai/dsh`. Keep every tracked file generic for contributors: no private machine paths, usernames, hostnames, credentials, tokens or deployment-specific workflow.

## Writing rule

In prompts, instructions, comments and current documentation, state the active rule, inputs, conditions, actions, limits and outputs. Replace obsolete wording in place. Never append change narratives, incident stories, commentary on edits or lists of discarded alternatives. Preserve actionable prohibitions, safety constraints and necessary rationale. Keep history in the commit message or change description.

## Current-state rule

Write only what exists and is active now. Delete entries for removed, absent, retired, disabled or backup-only things; never describe their absence, removal or history. Every path, file, service, plugin and command named must exist and work; verify with `test -e`/`command -v` before saving. Before finishing any edit, grep the edited sections for `removed|usuni|no longer|formerly|previously|not installed|absent|retired|disabled|backup|restore|migrated|history` and delete or rewrite every hit that is not an active prohibition. A statement that cannot be verified against the current host is not written.

## Repository rules

- Patches in `patches/` are pinned to the DSH version in `install.sh`, `prebuilt/install.js` and `prebuilt/package.json`; revalidate the patch set before changing the version.
- Keep the `dsh` shebang and alias in sync across `install.sh`, `prebuilt/install.js` and `scripts/build-prebuilt.sh`.
- Run `node tests/checks.mjs` and `bash tests/run.sh` before committing.
- Release steps live in `docs/release.md`; update `README.md`, `README.zh-CN.md` and the prebuilt READMEs with the same change.
