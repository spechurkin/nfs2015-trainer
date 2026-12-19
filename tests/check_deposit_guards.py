"""Exercise the deposit Lua guards without attaching to or writing to a process."""

import ctypes
from pathlib import Path
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SRC_DIR = ROOT / "src" / "lua"


def main(script_name="money_deposit.lua", extra_setup=None, checks=None):
    lua = ctypes.CDLL("C:/Program Files/Cheat Engine/lua53-64.dll")
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lua.luaL_loadbufferx.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t,
                                   ctypes.c_char_p, ctypes.c_char_p]
    lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                              ctypes.c_ssize_t, ctypes.c_void_p]
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_size_t)]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_close.argtypes = [ctypes.c_void_p]
    state = lua.luaL_newstate()
    lua.luaL_openlibs(state)

    def run(code, name):
        code = code.encode() if isinstance(code, str) else code
        loaded = lua.luaL_loadbufferx(state, code, len(code), name.encode(), None)
        if loaded or lua.lua_pcallk(state, 0, 0, 0, 0, None):
            raise RuntimeError(lua.lua_tolstring(state, -1, None).decode())

    try:
        run(r"""
          test = {pid=900001, base=0x140000000, shift=0, balance=57710,
                  bps={}, writes={}, logs={}, debugging=false, allocations=0}
          function print(...) end
          io.open=function(path, mode)
            if mode == 'r' then return nil end
            return {write=function(_, line) test.logs[#test.logs+1]=line end,
                    flush=function() end, close=function() end}
          end
          function getProcessIDFromProcessName()
            if test.processMissing then return end
            return test.pid
          end
          function getOpenedProcessID() return test.selected or 0 end
          function getOpenedProcessHandle() return (test.selected or 0)+1000000 end
          function openProcess(pid)
            test.selected=pid
            nfsProgressSession=nfsProgressSession or {}
            local s=test.shift
            nfsProgressSession.capture={pid=pid,handle=pid+1000000,base=test.base,installed=false,symbols={},profiles={
              moneyDebug={count=s+0x90000,data=s+0x90008},repDebug={count=s+0x90010,data=s+0x90018},
              repKeepers={count=s+0x90020,data=s+0x90028},participantManagers={count=s+0x90030,data=s+0x90038},
            }}
          end
          function unregisterSymbol() test.unregistered=(test.unregistered or 0)+1 end
          function getAddressSafe() return test.base end
          function getModuleSize() return 0x9000000 end
          function getAddress(name)
            return test.base+0x4900000+(name:find('Thunk',1,true) and 0 or 0x600)
          end
          function readString() return 'ClientBankBalanceDebugMenuEntity::depositInvoker' end
          function readBytes(a)
            local fixtures={
              [0x42C9FE0]={0x48,0x89,0xE0,0x44,0x89,0x48,0x20,0x44,0x89,0x40,0x18},
              [0x4450780]={0x89,0x54,0x24,0x10,0x48,0x83,0xEC,0x28},
              [0x46A5B10]={0x56,0x57,0x41,0x56,0x48,0x81,0xEC,0x60,0x03,0x00,0x00},
              [0x383CDB0]={0x48,0x8B,0x81,0xA0,0x02,0x00,0x00,0x4C,0x8B,0x81,0xA8,0x02,0x00,0x00},
              [0x4013780]={0x4C,0x8B,0x40,0x20,0x49,0x8B,0x88,0xD8,0x01,0x00,0x00},
              [0x40136C5]={0x48,0x8B,0x05},
            }
            return fixtures[a-test.base]
          end
          function readQword(a)
            local s=test.shift
            local object,node,participant,player,context,manager,slots,holder =
              s+0x5000,s+0x6000,s+0x20000,s+0x71000,s+0x72000,s+0x73000,s+0x74000,s+0x75000
            local values={
              [test.base+0x2B52690]=test.noContext and 0 or context,
              [context+0x68]=manager, [manager+0x2A0]=slots, [manager+0x2A8]=slots+8, [slots]=player,
              [object]=test.base+0x21DA0B8, [object+0x180]=object+0x48,
              [object+0x190]=test.base+0x21DA208, [object+0x1A8]=test.base+0x21DA240,
              [object+0x1C8]=node, [node+0x20]=0x10000,
              [node+8]=node+0x100, [node+0x120]=test.duplicateKey and 0x10000 or 0x10008,
              [participant+0x190]=0x10000, [participant+0x120]=test.base+0x2144FC8,
              [participant]=test.base+0x2144FA0, [s+0x30000]=test.base+0x2144FA0,
              [s+0x30000+0x120]=test.base+0x2144FC8,
              [participant+0x1D8]=holder, [holder]=player+8,
              [s+0x30000+0x190]=0x10008, [s+0x30000+0x1D8]=holder+0x100,
              [holder+0x100]=player+0x100+8,
              [s+0x90008]=object,[s+0x90018]=object,[s+0x90028]=s+0x80000,[s+0x90038]=s+0x92000,
              [s+0x92000]=test.base+0x2145040,[s+0x921C0]=s+0x93000,[s+0x93020]=participant,
            }
            return values[a] or 0
          end
          function readInteger(a)
            for _,offset in ipairs({0x90000,0x90010,0x90020,0x90030}) do if a==test.shift+offset then return 1 end end
            if a==test.shift+0x6028 or a==test.shift+0x6128 then return test.balance end
            if a==test.base+0x40136C8 then return -0x14C103C end
            if a==test.base+0x4900600 then return test.status or 0 end
            if a==test.base+0x4900604 or a==test.shift+0x71098 then return 0 end
            return 0
          end
          function writeQword(a,v) test.writes[#test.writes+1]={a,v}; return true end
          function AOBScan(pattern)
            test.patterns=test.patterns or {}; test.patterns[#test.patterns+1]=pattern
            local low=(test.base+0x2144FA0)&0xFFFFFFFF
            local participantPattern=string.format('%02X %02X %02X %02X 01 00 00 00',low&255,(low>>8)&255,(low>>16)&255,(low>>24)&255)
            if pattern==participantPattern then
              return {Count=2,[0]=string.format('%X',test.shift+0x30000),[1]=string.format('%X',test.shift+0x20000),destroy=function() end}
            end
            return {Count=1, [0]=string.format('%X',test.shift+0x5000), destroy=function() end}
          end
          function debug_isDebugging() return test.debugging end
          function AOBScanModuleUnique(module,pattern,protection,...)
            assert(module=='NFS16.exe' and protection=='+X')
            test.moduleScans=(test.moduleScans or 0)+1
            local matches=AOBScan(pattern,...)
            local value=matches and matches.Count==1 and tonumber(matches[0],16) or nil
            if matches then matches.destroy() end
            return value
          end
          function debug_getCurrentDebuggerInterface() return 2 end
          function debug_getBreakpointList()
            local r={}; for a in pairs(test.bps) do r[#r+1]=a end; return r
          end
          function debugProcess() test.debugging=true end
          function detachIfPossible() test.debugging=false end
          function debug_setBreakpoint(a,size,trigger,method,callback) test.bps[a]=callback end
          function debug_removeBreakpoint(a) test.bps[a]=nil end
          function debug_continueFromBreakpoint() test.resumes=(test.resumes or 0)+1 end
          function debug_setContext() test.contextSet=true end
          function getTickCount() return 0 end
          function createTimer() return {destroy=function() end} end
          function autoAssemble(text, disable)
            if not disable then test.assembly=text; test.allocations=test.allocations+1
            else test.freed=(test.freed or 0)+1 end
            return true, {}
          end
        """, "fake-ce")
        if extra_setup:
            run(extra_setup, "extra-fake-ce")
        script_path = SRC_DIR / script_name
        with tempfile.TemporaryDirectory(prefix="nfs2015-guards-") as tmp:
            log_dir = (Path(tmp).as_posix().rstrip("/") + "/")
            run(f"nfsTrainerRuntime={{logDirectory=[[{log_dir}]],modules={{}},module=function(name) "
                f"if name=='nfs_session' then return dofile([[{(SRC_DIR / 'nfs_session.lua').as_posix()}]]) end "
                f"if name=='rep_award_sender' then return dofile([[{(SRC_DIR / 'rep_award_sender.lua').as_posix()}]]) end "
                f"if name=='rep_categories' then return dofile([[{(SRC_DIR / 'rep_categories.lua').as_posix()}]]) end "
                f"error('Unexpected module: '..tostring(name)) end}}", "runtime-setup")
            run(script_path.read_bytes(), f"@{script_path.as_posix()}")
            run(checks or r"""
          nfsMoneyDeposit.start(100)
          assert(nfsMoneyDeposit.state.phase=='armed')
          local callback=test.bps[0x1442C9FE0]
          RSP=0x12345008; RCX=0x70000; RDX=0x30000; RIP=0x1442C9FE0
          callback()
          assert(nfsMoneyDeposit.state.phase=='armed' and #test.writes==0)
          RDX=0x20000; callback()
          assert(nfsMoneyDeposit.state.phase=='calling' and RIP==0x144900000)
          assert(nfsMoneyDeposit.state.baseline==57710)
          assert(#test.writes==1 and test.writes[1][1]==0x144900608)
          assert(test.contextSet and nfsMoneyDeposit.sentPid==test.pid)
          -- Another stack must not be mistaken for the injected call returning.
          RSP=0x11111008; callback(); assert(nfsMoneyDeposit.state.phase=='calling')
          RSP=0x12345008; RIP=0x1442C9FE0; test.status=2; callback()
          assert(nfsMoneyDeposit.state.phase=='returned' and test.bps[0x1442C9FE0]==nil)
          nfsMoneyDeposit.stop()
          assert(next(test.bps)==nil and not test.debugging)
          -- A repeat while the balance has not updated must not send again.
          test.writes={}; test.contextSet=false
          nfsMoneyDeposit.start(100); test.bps[0x1442C9FE0]()
          assert(nfsMoneyDeposit.state.phase=='armed' and #test.writes==0 and not test.contextSet)
          nfsMoneyDeposit.stop()
          -- Automatic mode reads a balance changed since arming, rather than using an old input.
          test.pid=900002; test.writes={}; test.contextSet=false
          nfsMoneyDeposit.start(100); test.balance=57000
          RSP=0x12345008; RCX=0x70000; RDX=0x20000; RIP=0x1442C9FE0
          test.bps[0x1442C9FE0]()
          assert(nfsMoneyDeposit.state.phase=='calling' and nfsMoneyDeposit.state.baseline==57000)
          test.status=2; test.bps[0x1442C9FE0]()
          nfsMoneyDeposit.stop()
          assert(not pcall(nfsMoneyDeposit.start,1000001))
          assert(not pcall(nfsMoneyDeposit.start,0.5))
          assert(not pcall(nfsMoneyDeposit.start,57710,100))
          -- Check the generated save frame and bounded amount.
          local code=test.assembly
          assert(code:find('sub rsp,428',1,true) and code:find('add rsp,428',1,true))
          assert(code:find('mov r8d,64',1,true) and not code:find('mov r8d,100',1,true))
          for index=0,15 do
            assert(code:find(string.format('vmovdqu [rsp+%X],ymm%d',0x220+32*index,index),1,true))
            assert(code:find(string.format('vmovdqu ymm%d,[rsp+%X]',index,0x220+32*index),1,true))
          end
          assert(code:find('popfq\njmp 1442C9FE0',1,true))
          test.pid=900003; test.balance=57810
          nfsMoneyDeposit.start(1000000)
          assert(test.assembly:find('mov r8d,F4240',1,true))
          nfsMoneyDeposit.stop()
          -- ASLR and heap moves change every resolved pointer and code target.
          test.pid=900004; test.base=0x180000000; test.shift=0x100000; test.writes={}; test.contextSet=false
          test.balance=0
          local allocations=test.allocations
          local detected=nfsMoneyDeposit.inspect()
          assert(test.allocations==allocations)
          assert(not test.patterns or #test.patterns==0)
          assert(nfsMoneyDeposit.state.object==test.shift+0x5000 and nfsMoneyDeposit.state.participant==test.shift+0x20000)
          local movedGate=test.base+0x42C9FE0
          assert(detected==0 and nfsMoneyDeposit.state.stopped and nfsMoneyDeposit.state.phase=='inspected')
          assert(nfsMoneyDeposit.state.baseline==0 and next(test.bps)==nil)
          assert(#test.writes==0 and not test.contextSet)
          nfsMoneyDeposit.stop()
          nfsMoneyDeposit.start(100)
          assert(test.assembly:find('call 183759E40',1,true))
          assert(test.assembly:find('call 1846A5B10',1,true))
          assert(test.assembly:find('jmp 1842C9FE0',1,true))
          nfsMoneyDeposit.stop()
          test.noContext=true
          assert(not pcall(nfsMoneyDeposit.inspect))
          test.noContext=false; test.duplicateKey=true; test.writes={}; test.contextSet=false
          assert(not pcall(nfsMoneyDeposit.inspect))
          assert(#test.writes==0 and not test.contextSet)
          -- Reopening another process must not deallocate old scratch addresses in it.
          test.duplicateKey=false; nfsMoneyDeposit.start(100)
          local freed=test.freed or 0
          test.pid=900005; test.selected=test.pid
          nfsMoneyDeposit.stop()
          assert((test.freed or 0)==freed and test.unregistered==2)
        """, "guard-checks")
            if script_name in ('money_deposit.lua', 'rep_award.lua'):
                engine = 'nfsMoneyDeposit' if script_name == 'money_deposit.lua' else 'nfsRepAward'
                run('local engine=' + engine + r"""
                  -- CE can retain the old opened PID after process lookup stops returning values.
                  test.pid=test.pid+1;test.bps={};openProcess(test.pid)
                  local debugging=test.debugging
                  engine.start(100)
                  local state=engine.state
                  local freed=test.freed or 0
                  test.processMissing=true
                  state.timer.OnTimer()
                  assert(state.stopped and state.phase=='process_changed' and not state.timer)
                  assert((test.freed or 0)==freed and next(test.bps)==nil and test.debugging==debugging)
                  engine.stop()
                  test.processMissing=false
                """, "process-exit-guards")
            print(script_name + ": Lua guard checks passed")
    finally:
        lua.lua_close(state)


if __name__ == "__main__":
    main()
