"""Assemble capture code in a temporary CE process, without opening the game."""

import json
from pathlib import Path
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
CE = Path('C:/Program Files/Cheat Engine/cheatengine-x86_64.exe')


def main():
    snapshot = json.loads(ROOT.joinpath('tests/fixtures/discovery_constructors.json').read_text(encoding='utf-8'))
    fixture = ','.join(
        '[%d]={%s}' % (int(row['rva'], 16), ','.join(map(str, bytes.fromhex(row['bytes']))))
        for row in snapshot['hooks']
    )
    with tempfile.TemporaryDirectory(prefix='nfs2015-capture-') as tmp:
        folder = Path(tmp)
        report = folder / 'capture-native-check.txt'
        table_path = folder / 'capture-native-check.CETRAINER'
        script = r"""
local output=assert(io.open([[REPORT]],'w'))
local nativeAssemble=autoAssemble
local nativeCheck=autoAssembleCheck
local fixture={FIXTURE}
getProcessIDFromProcessName=function() return 1 end
getOpenedProcessID=function() return 1 end
getOpenedProcessHandle=function() return 77 end
getAddressSafe=function() return 0x140000000 end
readBytes=function(address) return fixture[address-0x140000000] end
autoAssemble=function(code)
  assert(code:find('alloc(nfsObjectCapture',1,true),'Unexpected attempt to patch original code')
  local valid,problem=nativeCheck(code,true,true)
  assert(valid,tostring(problem))
  local ok,info=nativeAssemble(code,true)
  assert(ok,'Native capture assembly failed: '..tostring(info))
  local allocation=assert(info.allocs.nfsObjectCapture)
  assert(allocation.size>=65536,'Capture allocation is too small')
  output:write('Allocation bytes: ',tostring(allocation.size),'\n')
  error('__CAPTURE_ALLOCATION_VERIFIED__')
end
local ok,problem=pcall(function() dofile([[SOURCE]]);nfsProgressSession.startCapture() end)
if not ok and tostring(problem):find('__CAPTURE_ALLOCATION_VERIFIED__',1,true) then
  output:write('PASS: native capture allocation and assembly; no game process opened\n')
else
  output:write('FAIL: ',tostring(problem),'\n')
end
output:close()
closeCE()
""".replace('REPORT', str(report)).replace('FIXTURE', fixture).replace(
            'SOURCE', str(ROOT / 'src/lua/nfs_session.lua'))
        table = ET.Element('CheatTable', CheatEngineTableVersion='45')
        ET.SubElement(table, 'CheatEntries')
        ET.SubElement(table, 'LuaScript').text = script
        ET.ElementTree(table).write(table_path, encoding='utf-8', xml_declaration=True)
        startup = subprocess.STARTUPINFO()
        startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
        process = subprocess.Popen([str(CE), str(table_path)], startupinfo=startup)
        try:
            process.wait(timeout=20)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait(timeout=5)
            raise RuntimeError('Native capture check timed out')
        result = report.read_text(encoding='utf-8')
        print(result, end='')
        assert 'PASS: native capture allocation and assembly' in result, result


if __name__ == '__main__':
    main()
