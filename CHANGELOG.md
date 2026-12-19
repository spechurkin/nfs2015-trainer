# Changelog

All notable changes to this project are documented in this file.

## [1.0.0]

### Changed
- Reorganized repository into standard layout: `src/lua/`, `scripts/` and `tests/`.
- Replaced hardcoded absolute `dofile` paths in runtime Lua modules with paths resolved relative to the current script.
- Added deterministic LF-normalized source hashing and a `--check` flag to `scripts/build_trainer.py`.
- Added `tests/run_all.py`, `.editorconfig`, `.gitattributes`, `pyproject.toml`, `CONTRIBUTING.md`, `LICENSE` (MIT), and GitHub Actions CI.
- Isolated test outputs using temporary directories instead of writing into `artifacts/`.
- Updated documentation paths in `README.md`, `docs/trainer.md`, and `docs/research/rep-debug-award.md`.

## [0.2.0] - 2026-12-16

### Added
- **Drift Multiplier (Mode 2)** engine and UI switcher tab in `NFS2015Trainer.CT`.
- Drift multiplier guard checks and native CE 7.6 trampoline assembly test.

## [0.1.0] - 2026-12-16

### Added
- Standalone Cheat Engine 7.6 trainer (`NFS2015Trainer.CT` and `dist/NFS2015Trainer.lua`).
- Money deposit RPC engine and category-aware REP debug award engine.
- Bounded constructor pointer capture (`nfs_session.lua`) with no full-process scans.
- Initial reverse-engineering tools, fixtures, and research notes.
