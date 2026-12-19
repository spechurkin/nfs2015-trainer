"""Run repository build verification and automated checks."""

import argparse
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
LUA_DLL = Path("C:/Program Files/Cheat Engine/lua53-64.dll")
CE_EXE = Path("C:/Program Files/Cheat Engine/cheatengine-x86_64.exe")


def run_step(label, command):
    print(f"=== {label} ===", flush=True)
    result = subprocess.run(command, cwd=ROOT)
    if result.returncode != 0:
        raise SystemExit(result.returncode)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--native-ce",
        action="store_true",
        help="Also launch temporary hidden Cheat Engine processes for native assembly checks",
    )
    args = parser.parse_args()

    py = sys.executable
    run_step("Bundle freshness", [py, "scripts/build_trainer.py", "--check"])

    if not LUA_DLL.exists():
        print(f"SKIP: Lua 5.3 DLL checks ({LUA_DLL} not found)")
        return

    run_step("Trainer packaging & form checks", [py, "tests/check_trainer.py"])
    run_step("Money deposit guard checks", [py, "tests/check_deposit_guards.py"])
    run_step("REP award guard checks", [py, "tests/check_rep_award_guards.py"])
    run_step("Discovery capture guard checks", [py, "tests/check_discovery.py"])

    drift_cmd = [py, "tests/check_drift_multiplier.py"]
    if not (args.native_ce and CE_EXE.exists()):
        drift_cmd.append("--no-native-ce")
    run_step("Drift multiplier checks", drift_cmd)

    if args.native_ce:
        if not CE_EXE.exists():
            print(f"SKIP: Native capture assembly check ({CE_EXE} not found)")
        else:
            run_step("Native capture assembly check", [py, "tests/check_capture_native.py"])


if __name__ == "__main__":
    main()
