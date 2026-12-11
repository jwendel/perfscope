# PerfScope Repository Guide

## Structure & Metadata

- Addon source lives in `PerfScope/`, packaged for **World of Warcraft: Forever** (`## Interface: 16001`, mapped to `1.60.1` on CurseForge).
- Metadata lives in `PerfScope/PerfScope.toc` (`## Version`, `## Interface`, `## X-Curse-Project-ID: 1866931`).
- `PerfScope/Core.lua` sets a fallback `ns.version` and reads `## Version` from `PerfScope.toc` at runtime via `GetAddOnMetadata`.
- Packaging rules live in `.pkgmeta` (`package-as: PerfScope`, `move-folders` relocating `PerfScope/PerfScope` to `PerfScope`, and `ignore` excluding non-addon files).
- This repository uses colocated Jujutsu (`jj`) and `git` (`main` tracks `origin/main`).

## CurseForge Releases & Automatic Packaging

CurseForge project **PerfScope** (Project ID `1866931`, Authors Console: `https://authors.curseforge.com/#/projects/1866931/files`) is configured for automatic packaging from `https://github.com/jwendel/perfscope`:

- CurseForge **Source** is set to **GitHub** with **Automatic Packaging** enabled for **tagged commits**.
- GitHub has a `push` webhook configured on `jwendel/perfscope` that notifies CurseForge's packager endpoint (`/api/projects/1866931/package`).

### How to Publish a New Release

1. Update `## Version:` in `PerfScope/PerfScope.toc` (and fallback `ns.version` in `PerfScope/Core.lua`).
2. If you added any new non-addon files or folders at the repository root, add them to `ignore:` in `.pkgmeta`.
3. Commit and push to `main` on `origin`.
4. Create an annotated tag on `main` and push the tag to `origin`:
   ```bash
   git tag -a v0.2.0 main -m "PerfScope v0.2.0"
   git push origin v0.2.0
   ```
   - Tags containing `alpha` (e.g. `v0.2.0-alpha.1`) are marked **Alpha** on CurseForge.
   - Tags containing `beta` (e.g. `v0.2.0-beta.1`) are marked **Beta** on CurseForge.
   - All other tags (e.g. `v0.2.0`) are marked **Release**.
5. Confirm the packaged zip appears on the CurseForge **Files** tab (`https://authors.curseforge.com/#/projects/1866931/files`).
