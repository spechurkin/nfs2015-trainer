# Contributing

## Prerequisites

- **Python 3.10+** (standard library only; no `pip` install required).
- **Cheat Engine 7.6** at `C:/Program Files/Cheat Engine/` to run the Lua 5.3 guard checks and native assembly tests.
- Optional: **Ruff** for Python linting (`pyproject.toml` configures rules and exclusions).

## Project conventions

- Keep all documentation, comments, commit messages, and trainer UI text in **English**.
- Edit runtime Lua sources under `src/lua/`; never edit generated files (`NFS2015Trainer.CT` or `dist/NFS2015Trainer.lua`) directly.
- Rebuild generated artifacts after any `src/lua/` change:

  ```powershell
  python scripts/build_trainer.py
  ```

- Line endings are normalized to LF via `.gitattributes` and `.editorconfig`. `scripts/build_trainer.py` hashes LF-normalized sources so `packageVersion` stays deterministic across platforms.
- Never reintroduce whole-process `AOBScan(...)` calls into `src/lua/`. Use verified module-relative locations with `AOBScanModuleUnique` restricted to `NFS16.exe` as a fallback.

## Running checks

```powershell
# Verify generated bundle matches src/lua/ + run Lua guard tests (when CE DLL is present)
python tests/run_all.py

# Include native CE 7.6 assembly checks (never opens or modifies the game)
python tests/run_all.py --native-ce
```

Individual checks can also be run directly:

```powershell
python scripts/build_trainer.py --check
python tests/check_trainer.py
python tests/check_deposit_guards.py
python tests/check_rep_award_guards.py
python tests/check_discovery.py
python tests/check_drift_multiplier.py
python tests/check_capture_native.py
```

`tests/check_rep_bit_writer.py` requires a local capture artifact at `artifacts/rep-bit-writer-4680.json` and is excluded from the default runner.

## Pull requests

1. Keep changes focused and atomic.
2. Rebuild `NFS2015Trainer.CT` and `dist/NFS2015Trainer.lua` when changing `src/lua/`.
3. Run `python tests/run_all.py --native-ce` on Windows (or `python tests/run_all.py` on non-Windows) and report what passed or was skipped.
4. Do not commit runtime artifacts from `artifacts/`.
