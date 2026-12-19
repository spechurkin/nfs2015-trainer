# NFS 2015 Trainer

Cheat Engine 7.6 Lua trainer for **Need for Speed (2015)** (`NFS16.exe`) with two modes:

1. **Money & REP** — invokes native game debug award commands and observes incoming updates.
2. **Drift Multiplier** — scales outgoing authoritative linear velocity while drifting so server-side drift event scoring multiplies without changing local car physics or requiring a game restart.

## Repository layout

```text
.
├── NFS2015Trainer.CT       # Standalone Cheat Engine table (generated)
├── dist/
│   └── NFS2015Trainer.lua  # Standalone bundled Lua script (generated)
├── src/lua/                # Runtime Lua modules and CE form
├── scripts/                # Build and verification scripts
├── tests/                  # Automated guard, packaging, and native CE checks
│   └── fixtures/           # Recorded native instruction snapshots
├── docs/                   # User documentation and reverse-engineering notes
│   └── research/
└── research/               # Historical RE scripts, trace Lua, CT tables, asset_probe
```

## Quick start (standalone table)

Open **`NFS2015Trainer.CT`** in Cheat Engine 7.6 and allow its Lua script to run. This single file embeds all Lua engines and the English form and can be moved out of the repository.

- **Mode 1 (Money & REP):** On a fresh game process, click **Read current values** at the main menu before the first world entry to enable bounded constructor pointer capture, enter the world, then read again. If objects were already constructed before capture was enabled, restart the game and initialize at the main menu.
- **Mode 2 (Drift Multiplier):** Can be enabled at any time without constructor capture or a restart.

There are no whole-process `AOBScan` calls. Verified module-relative locations are checked first, with `AOBScanModuleUnique` restricted to `NFS16.exe` only as a fallback.

## Direct Lua Engine usage

Open Cheat Engine 7.6, then **Memory View > Tools > Lua Engine**. Replace `<repo>` with your checkout path.

### Money

```lua
dofile([[<repo>\src\lua\money_deposit.lua]])
nfsMoneyDeposit.start(100000)
```

Requests an additional 100,000 (integer `1` to `1,000,000`, default `100`). After `ARMED`, earn a little normal REP to trigger execution on the game thread. Look for `RETURN 2 0` and `INCOMING_BALANCE`.

- `nfsMoneyDeposit.inspect()` — read the current balance automatically.
- `nfsMoneyDeposit.stop()` — stop observation.

Live validation on November 10, 2026: `+100` survived a game restart; `+100,000` subsequently produced a balance of `157,810`. Automatic lookup also found `64,668` in a later session without a supplied balance.

### REP category selection

```lua
dofile([[<repo>\src\lua\rep_award.lua]])
nfsRepAward.start(100000, "Style")
```

Choose **Speed**, **Style**, **Build**, **Crew**, or **Outlaw** (case-insensitive) to put the entire additional amount into one category, or **All** (default) for an even split:

```lua
nfsRepAward.start(100000, "All") -- 20,000 per category
nfsRepAward.start(100000)        -- All is the default
nfsRepAward.start(103, "All")    -- 21, 21, 21, 20, 20 in displayed name order
```

Total amount must be an integer from `1` to `10,000,000` (default `100`). Category indices are resolved from native named `*ScoreKeeper` bindings and the debug award switch table in the current game module (not `RepType` reflection values).

```lua
nfsRepAward.categories()       -- Read-only name/index lookup
nfsRepAward.inspect()          -- Read overall REP and category keeper values
nfsRepAward.verify(100, "Crew") -- Serialize with network transport disabled
nfsRepAward.restore(7666812)   -- Restore overall REP to a target; split the delta
nfsRepAward.stop()
```

### Drift Multiplier

```lua
dofile([[<repo>\src\lua\drift_multiplier.lua]])
nfsDriftMultiplier.start(3.0)
nfsDriftMultiplier.status()
nfsDriftMultiplier.stop()
```

Accepts multipliers from `1.0` to `100.0` (decimals supported) with `2x`/`3x`/`5x`/`10x` presets in the form. Scales only the outgoing authoritative linear velocity sent to the server while drifting (`|angle| >= 9.2 deg`, speed `>= 14.4 km/h`), affecting `Drift Contest`, `Drift Trial`, `Drift Train`, `Gymkhana`, and `Touge`. Disable outside drift races to restore the original bytes.

## Build and verification

Requires Python 3.10+ (standard library only). Running Lua guard checks requires Cheat Engine 7.6 (`C:/Program Files/Cheat Engine/lua53-64.dll`).

```powershell
# Rebuild NFS2015Trainer.CT and dist/NFS2015Trainer.lua
python scripts/build_trainer.py

# Verify generated artifacts are up to date and run Lua guard checks
python tests/run_all.py

# Include native CE 7.6 assembly checks (uses hidden temp CE processes; never attaches to the game)
python tests/run_all.py --native-ce
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for development workflow and [CHANGELOG.md](CHANGELOG.md) for version history.

## Compatibility

The native sender profile is verified for `NFS16.exe` SHA-256:
`92aa6ff4b5f8d0f033ca7e88cb86cc64b42b1d2412c4294905eb22950616e4df`.

PID changes and relocated module/object addresses are supported. A different executable build still requires validation of the native code profile. The trampoline uses AVX, preserves register state, and does not replace original EXE instructions.

## License

[MIT](LICENSE)
