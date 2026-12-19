"""Check REP targeting and method-1 serialization without accessing the game."""

from pathlib import Path
import json
import re

from check_deposit_guards import main as check_lua

ROOT = Path(__file__).resolve().parents[1]


def main():
    template = (ROOT / "src/lua/rep_award_sender.lua").read_text(encoding="utf-8")
    instructions = re.findall(r"\{0x([0-9A-F]+), '([0-9a-f ]+)',", template)
    memory = {}
    for rva, values in instructions:
        for offset, byte in enumerate(values.split()):
            memory[int(rva, 16) + offset] = int(byte, 16)
    fixture = Path(__file__).with_name('fixtures') / 'rep_category_native.json'
    for row in json.loads(fixture.read_text()):
        for offset,byte in enumerate(bytes.fromhex(row['bytes'])):
            memory[int(row['rva'],16)+offset]=byte
    native = ",".join(f"[0x{address:X}]={value}" for address, value in memory.items())
    setup = "local native={" + native + "}\n" + r"""
      local oldQword,oldInteger,oldBytes,oldScan=readQword,readInteger,readBytes,AOBScan
      test.rep=7662495
      test.shares={}
      test.categoryIndices={1,0,2,3,4}
      local categoryNames={'Speed','Style','Build','Crew','Outlaw'}
      local caseTargets={Speed=0x46CBAA6,Style=0x46CBA66,Build=0x46CBAB3,Crew=0x46CBABD,Outlaw=0x46CBAC7}
      function writeInteger(address,value) test.shares[address]=value;return true end
      function readString(address) return 'ClientRepDebugMenuEntity::awardRepInvoker' end
      function readQword(address)
        local s=test.shift; local object=s+0x5000; local keeper=s+0x80000; local node=s+0x81000
        local overrides={
          [object]=test.base+0x21DACB0, [object+0x190]=object+0x48,
          [object+0x1A0]=test.base+0x21DAE30, [object+0x188]=test.base+0x21DAE00,
          [object+0x1A8]=test.wrongTarget and 0x10008 or 0x10000,
          [keeper+0x48]=test.base+0x21CFD80, [keeper+0x190]=node,
          [keeper]=test.base+0x21CFCA8,
          [node]=0, [node+8]=0, [node+0x20]=s+0x20000,
        }
        if overrides[address]~=nil then return overrides[address] end
        return oldQword(address)
      end
      function readInteger(address,signed)
        local rva=address-test.base
        if test.duplicateCase and rva==0x143ED04 then return caseTargets.Speed end
        if rva>=0x143ED04 and rva<0x143ED18 and (rva-0x143ED04)%4==0 then
          local wireIndex=(rva-0x143ED04)//4
          for index,name in ipairs(categoryNames) do
            if test.categoryIndices[index]==wireIndex then return caseTargets[name] end
          end
          return caseTargets.Style
        end
        if test.badBindings and rva==0x46CFBC1 then return 0x1A0 end
        if native[rva]~=nil and native[rva+3]~=nil then
          local value=native[rva]|(native[rva+1]<<8)|(native[rva+2]<<16)|(native[rva+3]<<24)
          return signed and value>=0x80000000 and value-0x100000000 or value
        end
        if address==test.shift+0x80050 then return 58 end
        if address==test.shift+0x81028 then return test.rep end
        return oldInteger(address,signed)
      end
      function readBytes(address,count,asTable)
        local rva=address-test.base
        if rva==0x42C9FE3 then return {0x44,0x89,0x48,0x20} end
        if native[rva]~=nil then
          local bytes={}
          for offset=0,count-1 do bytes[#bytes+1]=native[rva+offset] or 0 end
          if test.badTemplate and rva==0x45FDC5D then bytes[1]=0 end
          if test.skipHints and (rva==0x46CFB98 or rva==0x46CFC14 or rva==0x46CB950) then bytes[1]=0 end
          return bytes
        end
        return oldBytes(address,count,asTable)
      end
      function AOBScan(pattern,...)
        if pattern:sub(1,8)=='C7 45 EF' or pattern:sub(1,14)=='48 89 6C 24 18' then
          local tokens={}
          for token in pattern:gmatch('%S+') do tokens[#tokens+1]=token=='??' and -1 or tonumber(token,16) end
          local result={Count=0,destroy=function() end}
          for rva,byte in pairs(native) do
            if byte==tokens[1] then
              local valid=true
              for offset,expected in ipairs(tokens) do
                if expected~=-1 and native[rva+offset-1]~=expected then valid=false;break end
              end
              if valid then result[result.Count]=string.format('%X',test.base+rva);result.Count=result.Count+1 end
            end
          end
          if test.ambiguousBindings and result.Count==1 then result[1]=result[0];result.Count=2 end
          return result
        end
        local low=(test.base+0x21CFCA8)&0xFFFFFFFF
        local keeperPattern=string.format('%02X %02X %02X %02X 01 00 00 00',low&255,(low>>8)&255,(low>>16)&255,(low>>24)&255)
        if pattern==keeperPattern then
          return {Count=1,[0]=string.format('%X',test.shift+0x80000),destroy=function() end}
        end
        return oldScan(pattern,...)
      end
    """
    checks = r"""
      local detected=nfsRepAward.inspect()
      assert(detected==7662495 and #test.writes==0 and test.allocations==0)
      local categories=nfsRepAward.categories()
      assert(categories.Speed==1 and categories.Style==0 and categories.Crew==3 and categories.Outlaw==4)
      assert((test.moduleScans or 0)==0)
      local scans=test.moduleScans
      nfsRepAward.categories();assert(test.moduleScans==scans)
      test.badBindings=true
      assert(not pcall(nfsRepAward.categories))
      assert(not pcall(nfsRepAward.start,100,'Speed'))
      test.badBindings=false;test.ambiguousBindings=true;test.skipHints=true;nfsProgressSession.code={}
      assert(not pcall(nfsRepAward.categories))
      test.ambiguousBindings=false;test.skipHints=false
      test.duplicateCase=true
      assert(not pcall(nfsRepAward.categories))
      test.duplicateCase=false
      assert(not test.debugging)
      test.wrongTarget=true
      assert(not pcall(nfsRepAward.inspect))
      test.wrongTarget=false
      nfsRepAward.start(100)
      local code=test.assembly
      assert(code:find('repRpcSend_45FDC5D:\ndb BA 01 00 00 00',1,true))
      assert(code:find('repRpcSend_45FDC5F:\ndb 41 B8 20 00 00 00',1,true))
      assert(code:find('repRpcSend_45FDBAB:\ndb 48 c7 44 24 30 fe ff ff ff',1,true))
      assert(not code:find('0xfffffffffffffffe',1,true))
      assert(code:find('cmp edx,1\njne repWireAbort\ncmp r8d,20\njne repWireAbort',1,true))
      assert(code:find('cmp dword ptr [nfsRepAwardControl+1C],0\nje repTransport',1,true))
      for category=0,4 do
        assert(code:find(string.format('mov edx,%X\nmov r8d,[nfsRepAwardControl+%X]\ncall repRpcSend',category,0x40+category*4),1,true))
      end
      assert(not code:find('call 1445FDBA0',1,true))
      assert(code:find('dq 5190',1,true))
      local callback=test.bps[0x1442C9FE0]
      RSP=0x12345008;RCX=0x80000;RDX=0x30000;R8=7662500;R9=5;RIP=0x1442C9FE0
      callback();assert(nfsRepAward.state.phase=='armed' and #test.writes==0)
      RDX=0x20000;RCX=0x80100;callback()
      assert(nfsRepAward.state.phase=='armed' and #test.writes==0)
      RCX=0x80000;callback()
      assert(nfsRepAward.state.phase=='calling' and nfsRepAward.state.baseline==7662500)
      assert(RIP==0x144900000 and #test.writes==1)
      for category=0,4 do assert(test.shares[0x144900640+category*4]==20) end
      test.status=2;RIP=0x1442C9FE0;callback()
      assert(nfsRepAward.state.phase=='returned')
      R8=7662600;R9=100;test.bps[0x1442C9FE3]()
      assert(nfsRepAward.state.incoming==1)
      assert(table.concat(test.logs):find('INCOMING_REP',1,true))
      nfsRepAward.stop();assert(next(test.bps)==nil and not test.debugging)
      nfsRepAward.verify(1000,'Style')
      RSP=0x12345008;RCX=0x80000;RDX=0x20000;R8=7662600;RIP=0x1442C9FE0
      test.bps[0x1442C9FE0]()
      assert(nfsRepAward.state.phase=='calling')
      for category=0,4 do assert(test.shares[0x144900640+category*4]==(category==0 and 1000 or 0)) end
      test.status=2;RIP=0x1442C9FE0;test.bps[0x1442C9FE0]()
      nfsRepAward.stop()
      test.badTemplate=true
      assert(not pcall(nfsRepAward.start,100))
      assert(next(test.bps)==nil)
      test.badTemplate=false;test.base=0x180000000;test.shift=0x100000;test.pid=900010;test.rep=0
      assert(nfsRepAward.inspect()==0)
      nfsRepAward.start(100)
      assert(test.assembly:find('call 183759E40',1,true))
      assert(test.assembly:find('jmp 1842C9FE0',1,true))
      assert(test.assembly:find('mov rax, [182869AD0]',1,true))
      nfsRepAward.stop()
      test.pid=test.pid+1;test.categoryIndices={2,4,0,3,1}
      assert(nfsRepAward.categories().Speed==2)
      nfsRepAward.verify(137,'  sPeEd  ')
      assert(nfsRepAward.state.category=='Speed')
      RSP=0x12345008;RCX=0x180000;RDX=0x120000;R8=250;RIP=0x1842C9FE0
      test.bps[0x1842C9FE0]()
      assert(nfsRepAward.state.phase=='calling')
      for category=0,4 do assert(test.shares[0x184900640+category*4]==(category==2 and 137 or 0)) end
      test.status=2;RIP=0x1842C9FE0;test.bps[0x1842C9FE0]()
      nfsRepAward.stop()
      assert(not pcall(nfsRepAward.start,100,'Speeed'))
      for name,index in pairs({Speed=2,Style=4,Build=0,Crew=3,Outlaw=1}) do
        nfsRepAward.verify(137,name)
        RSP=0x12345008;RCX=0x180000;RDX=0x120000;R8=300;RIP=0x1842C9FE0
        test.bps[0x1842C9FE0]()
        assert(nfsRepAward.state.phase=='calling')
        for category=0,4 do assert(test.shares[0x184900640+category*4]==(category==index and 137 or 0)) end
        test.status=2;RIP=0x1842C9FE0;test.bps[0x1842C9FE0]()
        nfsRepAward.stop()
      end
      test.categoryIndices={1,0,2,3,4}
      assert(not pcall(nfsRepAward.start,0))
      assert(not pcall(nfsRepAward.start,10000001))
      assert(not pcall(nfsRepAward.start,100,100))
      test.pid=test.pid+1
      nfsRepAward.verify(103)
      assert(test.assembly:find('dd 0\ndd 1\ndd 0',1,true))
      RSP=0x12345008;RCX=0x180000;RDX=0x120000;R8=17;RIP=0x1842C9FE0
      test.bps[0x1842C9FE0]()
      assert(nfsRepAward.state.phase=='calling')
      for category=0,4 do assert(test.shares[0x184900640+category*4]==(category<3 and 21 or 20)) end
      test.status=2;RIP=0x1842C9FE0;test.bps[0x1842C9FE0]()
      nfsRepAward.stop()
      test.pid=test.pid+1
      nfsRepAward.restore(7666812)
      RSP=0x12345008;RCX=0x180000;RDX=0x120000;R8=150;RIP=0x1842C9FE0
      test.bps[0x1842C9FE0]()
      assert(nfsRepAward.state.phase=='calling')
      local sum=0;local smallest,largest=math.huge,0
      for category=0,4 do
        local share=test.shares[0x184900640+category*4]
        sum=sum+share;smallest=math.min(smallest,share);largest=math.max(largest,share)
      end
      assert(sum==7666812-150 and largest-smallest==1)
      test.status=2;RIP=0x1842C9FE0;test.bps[0x1842C9FE0]()
      nfsRepAward.stop()
    """
    check_lua("rep_award.lua", setup, checks)


if __name__ == "__main__":
    main()
