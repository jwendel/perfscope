# PerfScope Repository Guide

## Structure & Metadata

- Addon source lives in `PerfScope/`, packaged for **World of Warcraft Retail** (`120107` / `12.1.7`) and **World of Warcraft: Forever** (`16001` / `1.60.1`) via multi-interface `## Interface: 120107, 16001`.
- Metadata lives in `PerfScope/PerfScope.toc` (`## Version`, `## Interface`, `## X-Curse-Project-ID: 1866931`).
- `PerfScope/Core.lua` sets a fallback `ns.version` and reads `## Version` from `PerfScope.toc` at runtime via `GetAddOnMetadata`.
- Packaging rules live in `.pkgmeta` (`package-as: PerfScope`, `manual-changelog` pointing to `CHANGELOG.md`, `move-folders` relocating `PerfScope/PerfScope` to `PerfScope`, and `ignore` excluding non-addon files).
- This repository uses colocated Jujutsu (`jj`) and `git` (`main` tracks `origin/main`).

## CurseForge Releases & Automatic Packaging

CurseForge project **PerfScope** (Project ID `1866931`, Authors Console: `https://authors.curseforge.com/#/projects/1866931/files`) is configured for automatic packaging from `https://github.com/jwendel/perfscope`:

- CurseForge **Source** is set to **GitHub** with **Automatic Packaging** enabled for **tagged commits**.
- GitHub has a `push` webhook configured on `jwendel/perfscope` that notifies CurseForge's packager endpoint (`/api/projects/1866931/package`).
- `.pkgmeta` sets `manual-changelog` (`filename: CHANGELOG.md`, `markup-type: markdown`) and lists `CHANGELOG.md` under `ignore:` so CurseForge displays our curated Markdown release notes instead of dumping raw `git log` commits (while keeping `CHANGELOG.md` out of the packaged zip).

### Writing End-User Changelogs (`CHANGELOG.md`)

CurseForge's automatic packager uploads the **entire contents** of `CHANGELOG.md` as the changelog for the tagged file. Before tagging a release, update `CHANGELOG.md` with that release's notes following these guidelines:

- **Write for WoW players, not developers**: Focus on what changed in-game (new features, UI/performance improvements, bug fixes). Skip internal details like file names, function names, refactors, commit hashes, or `.toc`/`.pkgmeta` maintenance.
- **Keep it concise and scannable**: Start with a heading (`## PerfScope vX.Y.Z`), optionally a one-line summary, and short bullet points grouped under `### New`, `### Improved`, or `### Fixed` (only include headings that apply).
- **Replace/focus on the current release**: Because CurseForge shows the full `CHANGELOG.md` on the new file's page, replace `CHANGELOG.md` with the notes for the release being tagged (git history preserves previous versions' changelogs).
- **Use standard Markdown**: Avoid leading 4-space indentation (which Markdown renders as code blocks) and keep links/formatting clean.

### How to Publish a New Release

1. Update `## Version:` in `PerfScope/PerfScope.toc` (and fallback `ns.version` in `PerfScope/Core.lua`).
2. Update `CHANGELOG.md` with concise, user-friendly Markdown release notes for this version (reviewing commits since the last tag, e.g. `git log <last-tag>..HEAD --oneline`, and translating them into player-facing changes).
3. If you added any new non-addon files or folders at the repository root, add them to `ignore:` in `.pkgmeta`.
4. Commit and push to `main` on `origin`.
5. Create an annotated tag on `main` and push the tag to `origin`:
   ```bash
   git tag -a v0.2.0 main -m "PerfScope v0.2.0"
   git push origin v0.2.0
   ```
   - Tags containing `alpha` (e.g. `v0.2.0-alpha.1`) are marked **Alpha** on CurseForge.
   - Tags containing `beta` (e.g. `v0.2.0-beta.1`) are marked **Beta** on CurseForge.
   - All other tags (e.g. `v0.2.0`) are marked **Release**.
6. Confirm the packaged zip and rendered Markdown changelog appear on the CurseForge **Files** tab (`https://authors.curseforge.com/#/projects/1866931/files`).
