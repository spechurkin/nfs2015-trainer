"""Check drift multiplier guards and native CE 7.6 trampoline assembly without touching the game."""

import ctypes
import json
from pathlib import Path
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
CE = Path("C:/Program Files/Cheat Engine/cheatengine-x86_64.exe")
LUA_DLL = Path("C:/Program Files/Cheat Engine/lua53-64.dll")


def run_lua_guards(snapshot):
    lua = ctypes.CDLL(str(LUA_DLL))
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lua.luaL_loadbufferx.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t,
                                   ctypes.c_char_p, ctypes.c_char_p]
    lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                              ctypes.c_ssize_t, ctypes.c_void_p]
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_close.argtypes = [ctypes.c_void_p]
    state = lua.luaL_newstate()
    lua.luaL_openlibs(state)

    def run(text, name):
        data = text.encode("utf-8")
        if lua.luaL_loadbufferx(state, data, len(data), name.encode(), None) or lua.lua_pcallk(state, 0, 0, 0, 0, None):
            raise RuntimeError(lua.lua_tolstring(state, -1, None).decode())

    code_map = {}
    for rva_key, bytes_key in [
        ("prefix_rva", "prefix_bytes"),
        ("signature_rva", "signature_bytes"),
        ("hook_rva", "hook_bytes"),
        ("suffix_rva", "suffix_bytes"),
    ]:
        rva = int(snapshot[rva_key], 16)
        for off, b in enumerate(bytes.fromhex(snapshot[bytes_key])):
            code_map[rva + off] = b
    fixture_lua = ",".join(f"[0x{k:X}]={v}" for k, v in sorted(code_map.items()))
    hook_rva = int(snapshot["hook_rva"], 16)
    hook_len = len(bytes.fromhex(snapshot["hook_bytes"]))

    try:
        run(f"""
          test = {{
            pid = 5000, handle = 77, base = 0x140000000, size = 0x8900000,
            memory = {{}}, floats = {{}}, symbols = {{}}, nextSymbol = 0x147000000,
            patched = false, foreign = false, mismatch = false,
            allocs = 0, patches = 0, restores = 0, unregs = 0, events = {{}},
          }}
          local codeBytes = {{{fixture_lua}}}
          local hookRva, hookLen = 0x{hook_rva:X}, {hook_len}
          function print() end
          function getTickCount() return 12345 end
          function getProcessIDFromProcessName() return test.pid end
          function getOpenedProcessID() return test.openedPid or test.pid end
          function getOpenedProcessHandle() return test.handle end
          function openProcess(pid) test.openedPid = pid end
          function getAddressSafe(name) return name == 'NFS16.exe' and test.base or nil end
          function getModuleSize(name) return name == 'NFS16.exe' and test.size or nil end
          function AOBScan() error('Whole-process AOBScan is forbidden') end
          function AOBScanModuleUnique() return nil end
          function readBytes(address, count)
            local rel = address - test.base
            local out = {{}}
            for i = 0, count - 1 do
              local b = codeBytes[rel + i]
              if b == nil then return nil end
              if test.mismatch and rel + i == hookRva then b = 0xCC end
              if test.patched and rel + i >= hookRva and rel + i < hookRva + hookLen then
                if test.foreign then b = 0xCC
                elseif rel + i == hookRva then b = 0xE9
                else b = 0x90 end
              end
              out[i + 1] = b
            end
            return out
          end
          function readInteger(addr) return test.memory[addr] or 0 end
          function writeInteger(addr, val) test.memory[addr] = val; return true end
          function readFloat(addr) return test.floats[addr] or 0.0 end
          function writeFloat(addr, val) test.floats[addr] = val; return true end
          function getAddress(name)
            if not test.symbols[name] then
              test.symbols[name] = test.nextSymbol
              test.nextSymbol = test.nextSymbol + 0x100
            end
            return test.symbols[name]
          end
          function unregisterSymbol(name) test.unregs = test.unregs + 1 end
          function autoAssembleCheck() return true end
          function autoAssemble(script, disableInfo)
            assert(not script:find('dealloc%(', 1, true), 'Must never dealloc trampoline while game runs')
            if disableInfo then
              test.restores = test.restores + 1
              test.patched = false
              return true
            end
            if script:find('alloc(nfsDriftHook', 1, true) then
              local sz = assert(tonumber(script:match('alloc%(nfsDriftHook,(%d+),')), 'missing alloc size')
              assert(sz >= 4096, 'alloc too small')
              assert(script:find('pushfq', 1, true) and script:find('popfq', 1, true))
              assert(script:find('movups [rsp],xmm0', 1, true))
              test.allocs = test.allocs + 1
              local cookie = script:match('dd 4E465344\\ndd (%x+)')
              assert(cookie, 'missing magic/cookie header')
              local ctrl = getAddress('nfsDriftControl')
              test.memory[ctrl] = 0x4E465344
              test.memory[ctrl + 4] = tonumber(cookie, 16)
              return true, {{}}
            end
            test.patches = test.patches + 1
            test.patched = true
            return true, {{}}
          end
          nfsTrainerRuntime = {{
            modules = {{}},
            onEvent = function(kind, st, ev, ...) table.insert(test.events, {{kind, ev, ...}}) end,
            module = function(name)
              if name == 'nfs_session' then
                return dofile([[{(ROOT / 'src/lua/nfs_session.lua').as_posix()}]])
              end
              error('Unexpected module: ' .. tostring(name))
            end
          }}
          dofile([[{(ROOT / 'src/lua/drift_multiplier.lua').as_posix()}]])
        """, "drift-setup")

        run(r"""
          local dm = nfsDriftMultiplier
          assert(not dm.status().active)
          -- Reject invalid multipliers
          for _, bad in ipairs({0, -2, 0.5, 100.1, 'abc', '', '1,000,000'}) do
            local ok = pcall(dm.start, bad)
            assert(not ok, 'Expected rejection for ' .. tostring(bad))
          end
          assert(test.allocs == 0 and test.patches == 0)

          -- Reject missing process
          test.pid = nil
          local ok, err = pcall(dm.start, 3)
          assert(not ok and tostring(err):find('NFS16.exe is not running', 1, true))
          test.pid = 5000

          -- Reject mismatched code bytes
          test.mismatch = true
          ok, err = pcall(dm.start, 3)
          assert(not ok and tostring(err):find('Vehicle network code is missing', 1, true), tostring(err))
          assert(test.allocs == 0 and test.patches == 0)
          test.mismatch = false

          -- Enable with Russian comma decimal '2,5'
          local mult = dm.start('2,5')
          assert(math.abs(mult - 2.5) < 1e-6)
          assert(test.allocs == 1 and test.patches == 1 and dm.state.installed)
          local ctrl = dm.state.control
          assert(math.abs(test.floats[ctrl + 0x0C] - 2.5) < 1e-6)
          assert(test.memory[ctrl + 0x08] == 1)

          -- Live multiplier update must NOT re-allocate or re-patch
          mult = dm.start('5')
          assert(mult == 5 and test.allocs == 1 and test.patches == 1)
          assert(math.abs(test.floats[ctrl + 0x0C] - 5.0) < 1e-6)

          -- Telemetry reads control block accurately
          test.memory[ctrl + 0x18] = 200
          test.memory[ctrl + 0x1C] = 45
          test.floats[ctrl + 0x20] = 0.5
          test.floats[ctrl + 0x24] = 400.0 -- 20 m/s = 72 km/h
          test.memory[ctrl + 0x28] = 1
          local st = dm.status()
          assert(st.active and st.drifting and st.ticksTotal == 200 and st.ticksScaled == 45)
          assert(math.abs(st.angleDeg - 28.647889) < 0.01)
          assert(math.abs(st.speedKmh - 72.0) < 0.01)

          -- Refuse to restore if foreign patch overwrote hook bytes
          test.foreign = true
          ok, err = pcall(dm.stop)
          assert(not ok and tostring(err):find('refusing to overwrite', 1, true))
          assert(test.restores == 0)
          test.foreign = false

          -- Clean disable restores bytes and clears enabled flag
          assert(dm.stop())
          assert(test.restores == 1 and not dm.state.installed and test.memory[ctrl + 0x08] == 0)
          assert(not dm.status().active)

          -- Re-enabling reuses allocation (no leak) and handles handle reopen via cookie
          test.handle = 88
          dm.start(4)
          assert(test.allocs == 1 and test.patches == 2 and dm.state.handle == 88)

          -- PID change clears state without writing to the new process
          test.pid = 6000
          local st2 = dm.status()
          assert(not st2.active and st2.processChanged and dm.state == nil and test.unregs >= 3)
        """, "drift-guards")
    finally:
        lua.lua_close(state)
    print("drift_multiplier.lua: Lua guard checks passed")


def run_native_ce_assembly(snapshot):
    code_map = {}
    for rva_key, bytes_key in [
        ("prefix_rva", "prefix_bytes"),
        ("signature_rva", "signature_bytes"),
        ("hook_rva", "hook_bytes"),
        ("suffix_rva", "suffix_bytes"),
    ]:
        rva = int(snapshot[rva_key], 16)
        for off, b in enumerate(bytes.fromhex(snapshot[bytes_key])):
            code_map[rva + off] = b
    fixture_lua = ",".join(f"[0x{k:X}]={v}" for k, v in sorted(code_map.items()))
    with tempfile.TemporaryDirectory(prefix="nfs2015-drift-") as tmp:
        folder = Path(tmp)
        report = folder / "drift-native-check.txt"
        table_path = folder / "drift-native-check.CETRAINER"
        script = r"""
local output = assert(io.open([[REPORT]], 'w'))
local nativeAssemble = autoAssemble
local nativeCheck = autoAssembleCheck
local codeBytes = {FIXTURE}
getProcessIDFromProcessName = function() return 1 end
getOpenedProcessID = function() return 1 end
getOpenedProcessHandle = function() return 77 end
getAddressSafe = function() return 0x140000000 end
getModuleSize = function() return 0x8900000 end
readBytes = function(address, count)
  local rel = address - 0x140000000
  local out = {}
  for i = 0, count - 1 do
    local b = codeBytes[rel + i]
    if b == nil then return nil end
    out[i + 1] = b
  end
  return out
end
autoAssemble = function(code)
  assert(code:find('alloc(nfsDriftHook', 1, true), 'Unexpected attempt to patch original code')
  -- Strip the preferred-near address for targetself=true (local CE process has a different base)
  local localCode = code:gsub('alloc%(nfsDriftHook,4096,[^%)]+%)', 'alloc(nfsDriftHook,4096)')
  local valid, problem = nativeCheck(localCode, true, true)
  assert(valid, 'Syntax/check failed: ' .. tostring(problem))
  local ok, info = nativeAssemble(localCode, true)
  assert(ok, 'Native drift trampoline assembly failed: ' .. tostring(info))
  local alloc = assert(info.allocs.nfsDriftHook)
  assert(alloc.size >= 4096, 'Drift allocation too small')
  output:write('Allocation bytes: ', tostring(alloc.size), '\n')
  error('__DRIFT_TRAMPOLINE_VERIFIED__')
end
nfsTrainerRuntime = {
  module = function(name)
    if name == 'nfs_session' then return dofile([[SESSION]]) end
    error(name)
  end
}
local ok, problem = pcall(function()
  dofile([[SOURCE]])
  nfsDriftMultiplier.start(3.0)
end)
if not ok and tostring(problem):find('__DRIFT_TRAMPOLINE_VERIFIED__', 1, true) then
  output:write('PASS: native CE 7.6 drift trampoline assembly; no game process opened\n')
else
  output:write('FAIL: ', tostring(problem), '\n')
end
output:close()
closeCE()
""".replace("REPORT", str(report)).replace("FIXTURE", fixture_lua).replace(
            "SESSION", str(ROOT / "src/lua/nfs_session.lua")).replace(
            "SOURCE", str(ROOT / "src/lua/drift_multiplier.lua"))

        table = ET.Element("CheatTable", CheatEngineTableVersion="45")
        ET.SubElement(table, "CheatEntries")
        ET.SubElement(table, "LuaScript").text = script
        ET.ElementTree(table).write(table_path, encoding="utf-8", xml_declaration=True)
        startup = subprocess.STARTUPINFO()
        startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
        process = subprocess.Popen([str(CE), str(table_path)], startupinfo=startup)
        try:
            process.wait(timeout=25)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait(timeout=5)
            raise RuntimeError("Native drift trampoline check timed out")
        result = report.read_text(encoding="utf-8")
        print(result, end="")
        assert "PASS: native CE 7.6 drift trampoline" in result, result


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--no-native-ce", action="store_true", help="Skip Cheat Engine native assembly check")
    args = parser.parse_args()
    snapshot = json.loads((ROOT / "tests/fixtures/drift_multiplier.json").read_text(encoding="utf-8"))
    run_lua_guards(snapshot)
    if not args.no_native_ce:
        run_native_ce_assembly(snapshot)


if __name__ == "__main__":
    main()
