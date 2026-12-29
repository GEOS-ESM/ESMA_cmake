# ESMA_cmake Agent Guidelines

## Branch Strategy (Dual v4 / v5 Maintenance)

This repository maintains two active release lines until GEOS finishes migrating from FMS 2024 to FMS 2026:

- **`release/v4`** (`v4.x.y` tags): FMS 2024 line. PRs merge directly into `release/v4`, and `v4.*` releases are tagged directly from `release/v4`.
- **`develop` → `main`** (`v5.x.y` tags): FMS 2026 line (GitFlow). Feature/fix PRs merge into `develop`, then a `GitFlow: Merge develop into main` PR merges `develop` into `main`, and `v5.*` releases are tagged from `main` as `Latest`.

Intentional divergences between `release/v4` and `develop`/`main` are limited to `CHANGELOG.md`, CI configs (`.circleci/config.yml`, `.github/workflows/workflow.yml`), `external_libraries/` (FMS/Baselibs configuration), and `python/esma_python.cmake`. Most other changes (e.g., `compiler/`, `esma_support/`, `esma.cmake`, `operating_system/`) are kept in sync across both lines.

## Pull Request Rules

- **Required label** (`.github/workflows/enforce-labels.yml`): Every PR must have at least one diff label (typically `0 diff`, `0 diff trivial`, or `Non 0-diff`) and no blocking labels.
- **Changelog** (`.github/workflows/changelog-enforcer.yml`): Every PR must update `CHANGELOG.md` (Keep a Changelog format) unless labeled `0 diff trivial` or `Skip Changelog`.
- **Merge strategy**: Use standard merge commits (`--merge`), not squash or rebase.
- **Shell tooling**: Always set `GH_PAGER=cat PAGER=cat` when running `gh` or `git` commands in non-interactive shells.

## Workflows & Skills

- **Dual v4/v5 porting and releasing**: When asked to port a PR between `release/v4` and `develop` or cut paired `v4`/`v5` releases, read and follow `.agents/skills/dual-release/SKILL.md`.
