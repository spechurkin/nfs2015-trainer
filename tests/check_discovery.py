"""Check bounded pointer capture and original hook bytes without running the game."""

import json
from pathlib import Path
import re

from check_deposit_guards import main as check_lua

ROOT = Path(__file__).resolve().parents[1]


def main():
    source = ROOT.joinpath('src/lua/nfs_session.lua').read_text(encoding='utf-8')
    profiles = {}
    for name, rva, values, capacity in re.findall(r'(\w+)=\{hook=0x([\dA-F]+),vtable=0x[\dA-F]+,bytes=\{([^}]+)\},capacity=(\d+)\}', source):
        profiles[int(rva, 16)] = [int(value.strip(), 0) for value in values.split(',')]
    assert len(profiles) == 4
    snapshot = json.loads(ROOT.joinpath('tests/fixtures/discovery_constructors.json').read_text(encoding='utf-8'))
    recorded={}
    for hook in snapshot['hooks']:
        for offset,value in enumerate(bytes.fromhex(hook['bytes'])):
            recorded[int(hook['rva'],16)+offset]=value
    for rva,expected in profiles.items():
        assert [recorded.get(rva+offset) for offset in range(len(expected))]==expected, hex(rva)
    fixture=','.join(f'[0x{rva:X}]={{{",".join(map(str,values))}}}' for rva,values in profiles.items())
    setup='local original={' + fixture + '}\n' + r"""
      test.selected=test.pid;test.handle=77;test.memory={};test.symbols={};test.nextSymbol=test.base+0x7000000
      nfsProgressSession=nil
      function getOpenedProcessHandle() return test.handle end
      function getProcessIDFromProcessName()
        if test.processMissing then return end
        return test.pid
      end
      function getOpenedProcessID() return test.pid end
      function readBytes(address,count)
        local values=original[address-test.base]
        if values then
          local result={table.unpack(values)}
          if test.patched then
            result[1]=test.foreign and 0xCC or 0xE9
            for index=2,#result do result[index]=0x90 end
          end
          return result
        end
        return nil
      end
      function readInteger(address) return test.memory[address] or 0 end
      function readQword(address) return test.memory[address] or 0 end
      function writeInteger(address,value) test.memory[address]=value;return true end
      function getAddress(name)
        if not test.symbols[name] then test.symbols[name]=test.nextSymbol;test.nextSymbol=test.nextSymbol+0x100 end
        return test.symbols[name]
      end
      function autoAssembleCheck(code,enable,targetself)
        assert(enable and not targetself)
        return not test.badSyntax,test.badSyntax and 'Invalid capture instruction' or nil
      end
      function autoAssemble(code,disable)
        if test.failAssembly then return false,test.assemblyProblem end
        if disable then test.restored=(test.restored or 0)+1;test.patched=false;return true end
        if code:find('alloc(nfsObjectCapture',1,true) then
          local size=assert(tonumber(code:match('alloc%(nfsObjectCapture,(%d+),')))
          local storage=0
          for bytes in code:gmatch('\ndb ([^\n]+)') do
            for byte in bytes:gmatch('%x%x') do storage=storage+1 end
          end
          assert(size>=storage+4096,'Capture storage exceeds decimal allocation size')
          test.captureAllocations=(test.captureAllocations or 0)+1
          assert(code:find('lock xadd',1,true) and code:find('pushfq',1,true) and code:find('popfq',1,true))
          local cookie=code:match('dd 4E465331\ndd (%x+)')
          test.memory[getAddress('nfsObjectCapture')]=0x4E465331
          test.memory[getAddress('nfsObjectCapture')+4]=tonumber(cookie,16)
        else test.patched=true;test.patchWrites=(test.patchWrites or 0)+1 end
        assert(not code:find('dealloc(',1,true))
        return true,{}
      end
      function AOBScan() error('Full-process scanning is forbidden') end
      function unregisterSymbol() test.unregistered=(test.unregistered or 0)+1 end
    """
    checks=r"""
      local discovery=nfsProgressSession
      discovery.attach(test.base,0x10000)
      test.failAssembly=true
      local ok,problem=pcall(discovery.startCapture)
      assert(not ok and tostring(problem):find('memory allocation or writes failed',1,true))
      assert(not discovery.capture and not test.captureAllocations and not test.patchWrites)
      test.badSyntax=true
      ok,problem=pcall(discovery.startCapture)
      assert(not ok and tostring(problem):find('Invalid capture instruction',1,true))
      test.badSyntax=false;test.assemblyProblem='Allocation denied'
      ok,problem=pcall(discovery.startCapture)
      assert(not ok and tostring(problem):find('Allocation denied',1,true))
      test.failAssembly=false;test.assemblyProblem=nil
      discovery.startCapture()
      assert(test.captureAllocations==1 and test.patchWrites==1 and discovery.capture.installed)
      discovery.startCapture();assert(test.captureAllocations==1 and test.patchWrites==1)
      local record=discovery.capture.profiles.moneyDebug
      test.memory[record.count]=1;test.memory[record.data]=0x5000;test.memory[0x5000]=test.base+0x21DA0B8
      local candidates=discovery.objectsFor('moneyDebug',test.base+0x21DA0B8,function() return true end)
      assert(#candidates==1 and candidates[1]==0x5000)
      test.memory[0x5000]=0
      assert(not pcall(discovery.objectsFor,'moneyDebug',test.base+0x21DA0B8,function() return true end))
      test.memory[0x5000]=test.base+0x21DA0B8
      local managers=discovery.capture.profiles.participantManagers
      test.memory[managers.count]=1;test.memory[managers.data]=0x6000;test.memory[0x6000]=test.base+0x2145040
      test.memory[0x61C0]=0x7000;test.memory[0x7020]=0x8000;test.memory[0x8000]=test.base+0x2144FA0
      candidates=discovery.objectsFor('participant:local',test.base+0x2144FA0,function() return true end)
      assert(#candidates==1 and candidates[1]==0x8000)
      test.foreign=true
      assert(not pcall(discovery.stopCapture) and not test.restored)
      test.foreign=false;discovery.stopCapture()
      assert(test.restored==1 and not discovery.capture.installed)
      discovery.startCapture();assert(test.captureAllocations==1 and test.patchWrites==2)
      test.handle=88;discovery.startCapture()
      assert(discovery.capture.handle==88 and test.captureAllocations==1)
      discovery.stopCapture();assert(test.restored==2)
      discovery.startCapture();test.pid=test.pid+1
      discovery.stopCapture();assert(test.restored==2 and discovery.capture==nil)
      assert(test.unregistered>0)
      test.patched=false;discovery.startCapture()
      local restored=test.restored
      test.processMissing=true
      discovery.stopCapture()
      assert(test.restored==restored and discovery.capture==nil)
      test.processMissing=false
    """
    check_lua('nfs_session.lua',setup,checks)
    print('Capture guards passed; constructor restore bytes match recorded native disassembly')


if __name__=='__main__':
    main()
