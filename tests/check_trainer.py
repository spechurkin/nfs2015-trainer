"""Check standalone packaging and form actions without sending game requests."""

import ctypes
import re
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from build_trainer import bundle


def main():
    script = bundle()
    assert not re.search(r'\bAOBScan\s*\(',script), 'Whole-process scans must not return to the package'
    assert 'createThread(function()' in script
    table = ET.parse(ROOT / "NFS2015Trainer.CT").getroot()
    assert table.findtext("LuaScript") == script
    assert (ROOT / "dist/NFS2015Trainer.lua").read_text(encoding="utf-8") == script
    lua = ctypes.CDLL("C:/Program Files/Cheat Engine/lua53-64.dll")
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lua.luaL_loadbufferx.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t,
                                   ctypes.c_char_p, ctypes.c_char_p]
    lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                              ctypes.c_ssize_t, ctypes.c_void_p]
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_close.argtypes = [ctypes.c_void_p]
    lua.lua_close.argtypes = [ctypes.c_void_p]
    state = lua.luaL_newstate()
    lua.luaL_openlibs(state)

    def run(text, name):
        data = text.encode("utf-8")
        if lua.luaL_loadbufferx(state, data, len(data), name.encode(), None) or lua.lua_pcallk(state, 0, 0, 0, 0, None):
            raise RuntimeError(lua.lua_tolstring(state, -1, None).decode())

    try:
        run(r"""
          test={forms=0,reads=0,starts=0,pid=5000,timers={},threads={},now=0}
          function print() end
          function dofile() error('External Lua dependency attempted') end
          function getTempFolder() return [[Z:\PortableLogs\]] end
          function getProcessIDFromProcessName()
            if test.explicitNil then return nil end
            if test.pid~=nil then return test.pid end
          end
          function getOpenedProcessID() return test.pid end
          function getOpenedProcessHandle() return 77 end
          function getTickCount() return test.now end
          function createThread(fn) table.insert(test.threads,fn) end
          function writeToClipboard(text) test.clipboard=text end
          caHide=1;caNone=0
          local function control(owner)
            local object={Font={},Constraints={},Lines={},Items={},Enabled=true,Visible=false,Parent=owner}
            object.Items.add=function(text) table.insert(object.Items,text) end
            object.show=function() object.Visible=true end
            object.hide=function() object.Visible=false end
            object.close=function()
              local result=object.OnClose and object.OnClose() or caHide
              if result==caHide then object.Visible=false end
            end
            object.bringToFront=function() end
            object.destroy=function() object.destroyed=true end
            return object
          end
          function createForm() test.forms=test.forms+1;return control() end
          createLabel=control;createButton=control;createEdit=control;createGroupBox=control
          createComboBox=control;createMemo=control
          function createTimer(owner,enabled)
            local timer={Enabled=enabled,destroy=function() end}
            table.insert(test.timers,timer);return timer
          end
        """, "fake-native-controls")
        run(script, "portable-trainer")
        run(r"""
          -- CE may return zero values, explicit nil, or zero when the game is absent.
          for _,mode in ipairs({'empty','nil','zero'}) do
            test.pid=mode=='zero' and 0 or nil;test.explicitNil=mode=='nil'
            for tick=1,12 do
              test.now=test.now+250;nfsTrainer.timer.OnTimer()
              assert(nfsTrainer.process.Caption=='Game: not running')
            end
            for _,action in ipairs({nfsProgressSession.startCapture,nfsMoneyDeposit.inspect,
                                    nfsRepAward.inspect,nfsRepAward.categories}) do
              local ok,problem=pcall(action)
              assert(not ok and tostring(problem):find('NFS16.exe is not running',1,true),tostring(problem))
            end
            nfsTrainer.read.OnClick();nfsTrainer.jobs.OnTimer();nfsTrainer.jobs.OnTimer()
            assert(not nfsTrainer.executing and #test.threads==0)
            assert(nfsTrainer.status.Caption:find('NFS16.exe is not running',1,true))
          end
          test.explicitNil=false;test.pid=5000;test.now=test.now+1000
          nfsTrainer.timer.OnTimer()
          assert(nfsTrainer.process.Caption=='Game: NFS16.exe (PID 5000)')
        """, "missing-process-checks")
        run(r"""
          assert(test.forms==1 and test.starts==0 and nfsTrainer.form.Visible)
          assert(nfsTrainer.moneyValue.Caption=='Money: not read')
          assert(nfsTrainer.repValue.Caption=='REP: not read')
          assert(nfsTrainer.category.ItemIndex==0 and #nfsTrainer.category.Items==6)
          assert(nfsTrainerRuntime.modules.rep_categories and nfsTrainerRuntime.modules.rep_award_sender)
          for _,engine in ipairs({nfsMoneyDeposit,nfsRepAward}) do
            engine.state={pid=test.pid,handle=77,stopped=true}
            engine.stop=function()
              if engine.state and engine.state.phase~='calling' then engine.state.stopped=true end
            end
          end
          nfsMoneyDeposit.inspect=function() test.reads=test.reads+1;return 57710 end
          nfsRepAward.inspect=function() test.reads=test.reads+1;return 7666812 end
          nfsMoneyDeposit.start=function(amount)
            test.starts=test.starts+1;test.lastAmount=amount;test.lastKind='money'
            nfsMoneyDeposit.state={phase='armed',stopped=false,baseline=57710,pid=test.pid,handle=77}
            nfsTrainerRuntime.onEvent('money',nfsMoneyDeposit.state,'ARMED','Drive')
          end
          nfsRepAward.start=function(amount,category)
            test.starts=test.starts+1;test.lastAmount=amount;test.lastCategory=category;test.lastKind='rep'
            nfsRepAward.state={phase='armed',stopped=false,baseline=7666812,pid=test.pid,handle=77}
            nfsTrainerRuntime.onEvent('rep',nfsRepAward.state,'ARMED','Drive')
          end
          function flush()
            nfsTrainer.jobs.OnTimer()
            for _,fn in ipairs(test.threads) do fn() end
            test.threads={}
            nfsTrainer.jobs.OnTimer();nfsTrainer.timer.OnTimer()
          end
          nfsTrainer.read.OnClick();assert(not nfsTrainer.addRep.Enabled);flush()
          assert(test.reads==2 and test.starts==0)
          assert(nfsTrainer.moneyValue.Caption=='Money: 57,710' and nfsTrainer.repValue.Caption=='REP: 7,666,812')
          for _,text in ipairs({'0','-100','1.5','1e5','abc','1000001'}) do
            nfsTrainer.moneyAmount.Text=text;nfsTrainer.addMoney.OnClick();flush()
            assert(test.starts==0 and not nfsTrainer.operation and nfsTrainer.addMoney.Enabled)
            assert(nfsTrainer.status.Caption:find('Error:',1,true))
          end
          nfsTrainer.moneyAmount.Text='100,000';nfsTrainer.addMoney.OnClick();flush()
          assert(test.starts==1 and test.lastKind=='money' and test.lastAmount==100000)
          assert(not nfsTrainer.addMoney.Enabled and not nfsTrainer.read.Enabled)
          nfsTrainer.addRep.OnClick();assert(test.starts==1 and not nfsTrainer.executing)
          assert(nfsTrainer.stop());assert(nfsMoneyDeposit.state.stopped and nfsTrainer.addRep.Enabled)
          nfsTrainer.repAmount.Text='1000';nfsTrainer.category.ItemIndex=2;nfsTrainer.category.OnChange()
          assert(nfsTrainer.categoryHelp.Caption:find('Style',1,true))
          nfsTrainer.addRep.OnClick();flush()
          assert(test.starts==2 and test.lastCategory=='Style' and test.lastAmount==1000)
          local state=nfsRepAward.state
          state.phase='calling'
          assert(not nfsTrainer.hide() and nfsTrainer.form.Visible and not state.stopped)
          assert(not nfsTrainer.stop() and not state.stopped)
          state.phase='returned'
          nfsTrainerRuntime.onEvent('rep',state,'SEND_INTENT','participant',1000,7666812)
          nfsTrainerRuntime.onEvent('rep',state,'RETURN',2,0)
          nfsTrainerRuntime.onEvent('rep',state,'INCOMING_REP',7666812,600,'returned')
          nfsTrainer.timer.OnTimer();assert(nfsTrainer.operation and not state.stopped)
          nfsTrainerRuntime.onEvent('rep',state,'INCOMING_REP',7667812,1000,'returned')
          nfsTrainer.timer.OnTimer()
          assert(not nfsTrainer.operation and state.stopped and nfsTrainer.addRep.Enabled)
          assert(nfsTrainer.repValue.Caption=='REP: 7,667,812')
          assert(nfsTrainer.status.Caption=='REP update received for Style.')
          nfsTrainer.repAmount.Text='100';nfsTrainer.category.ItemIndex=4
          nfsTrainer.addRep.OnClick();flush()
          assert(test.lastCategory=='Crew')
          state=nfsRepAward.state;state.phase='returned'
          nfsTrainerRuntime.onEvent('rep',state,'RETURN',5,0)
          nfsTrainer.timer.OnTimer();assert(not nfsTrainer.operation and state.stopped)
          assert(nfsTrainer.status.Caption:find('did not complete',1,true))
          nfsTrainer.copy.OnClick();assert(test.clipboard:find('REP',1,true))
          local starts=test.starts
          nfsTrainer.read.OnClick();nfsTrainer.jobs.OnTimer()
          assert(nfsTrainer.executing and #test.threads==1)
          nfsTrainer.stop();assert(nfsTrainerRuntime.cancelRequested)
          flush();assert(not nfsTrainer.executing and test.starts==starts)
          assert(nfsTrainer.status.Caption:find('cancelled',1,true))
          -- The process can exit while the discovery worker is finishing.
          nfsTrainer.read.OnClick();nfsTrainer.jobs.OnTimer()
          for _,fn in ipairs(test.threads) do fn() end
          test.threads={};test.pid=nil
          nfsTrainer.jobs.OnTimer()
          assert(not nfsTrainer.executing and not nfsTrainer.operation)
          assert(nfsTrainer.status.Caption:find('Game process changed during discovery',1,true))
          for tick=1,12 do test.now=test.now+250;nfsTrainer.timer.OnTimer() end
          assert(nfsTrainer.process.Caption=='Game: not running')
          assert(nfsTrainer.moneyValue.Caption=='Money: not read' and nfsTrainer.repValue.Caption=='REP: not read')
          test.pid=6000;test.now=test.now+2000;nfsTrainer.timer.OnTimer()
          assert(nfsTrainer.process.Caption=='Game: NFS16.exe (PID 6000)')
          assert(nfsTrainer.repValue.Caption=='REP: not read')
          nfsTrainer.close.OnClick();assert(not nfsTrainer.form.Visible and not nfsTrainer.timer.Enabled)
          nfsTrainer.show();assert(nfsTrainer.form.Visible and nfsTrainer.timer.Enabled)
        """, "form-action-checks")
        run(r"""
          -- Mode 2 (Drift Multiplier) UI checks
          assert(nfsTrainer.mode=='money_rep' and not nfsTrainer.driftGroup.Visible)
          nfsTrainer.modeDrift.OnClick()
          assert(nfsTrainer.mode=='drift' and nfsTrainer.driftGroup.Visible and not nfsTrainer.read.Visible)
          local driftStub={active=false,multiplier=nil,stops=0,starts=0}
          nfsDriftMultiplier.state=nil
          nfsDriftMultiplier.start=function(raw)
            local val=tonumber((tostring(raw):gsub(',','.',1)))
            if not val or val<1 or val>100 then error('Drift multiplier must be between 1.0 and 100.') end
            driftStub.starts=driftStub.starts+1;driftStub.active=true;driftStub.multiplier=val
            nfsDriftMultiplier.state={installed=true,stopped=false,multiplier=val}
            return val
          end
          nfsDriftMultiplier.stop=function()
            driftStub.stops=driftStub.stops+1;driftStub.active=false
            nfsDriftMultiplier.state={installed=false,stopped=true}
            return true
          end
          nfsDriftMultiplier.status=function()
            if not driftStub.active then return {active=false} end
            return {active=true,multiplier=driftStub.multiplier,drifting=true,angleDeg=25.0,speedKmh=90.0,ticksScaled=12,ticksTotal=100}
          end
          nfsTrainer.driftMultiplier.Text='0'
          nfsTrainer.driftEnable.OnClick()
          assert(driftStub.starts==0 and nfsTrainer.status.Caption:find('Error:',1,true))
          nfsTrainer.driftPreset5.OnClick()
          assert(nfsTrainer.driftMultiplier.Text=='5' and driftStub.starts==0)
          nfsTrainer.driftEnable.OnClick()
          assert(driftStub.starts==1 and driftStub.multiplier==5 and nfsTrainer.driftDisable.Enabled)
          assert(nfsTrainer.modeDrift.Caption:find('(ON)',1,true))
          nfsTrainer.driftPreset10.OnClick()
          assert(driftStub.starts==2 and driftStub.multiplier==10)
          nfsTrainer.timer.OnTimer()
          assert(nfsTrainer.driftTelemetry.Caption:find('DRIFTING',1,true))
          assert(nfsTrainer.driftTelemetry.Caption:find('scaled 12 / 100',1,true))
          -- Switching back to Mode 1 keeps Drift Multiplier active in background
          nfsTrainer.modeMoneyRep.OnClick()
          assert(nfsTrainer.mode=='money_rep' and driftStub.active and nfsTrainer.modeDrift.Caption:find('(ON)',1,true))
          -- Stop / cancel disables Drift Multiplier too
          assert(nfsTrainer.stop())
          assert(not driftStub.active and driftStub.stops==1)
          -- Re-enable and verify Close disables it
          nfsTrainer.modeDrift.OnClick()
          nfsTrainer.driftMultiplier.Text='2,5'
          nfsTrainer.driftEnable.OnClick()
          assert(driftStub.active and math.abs(driftStub.multiplier-2.5)<1e-6)
          nfsTrainer.close.OnClick()
          assert(not driftStub.active and not nfsTrainer.form.Visible)
          nfsTrainer.show()
        """, "drift-mode-ui-checks")
        run(script, "reopen-same-table")
        run("assert(test.forms==1)", "single-window-check")
    finally:
        lua.lua_close(state)
    print("Portable CT/Lua and form action checks passed (mock native controls; no game requests)")


if __name__ == "__main__":
    main()
