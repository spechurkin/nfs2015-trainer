-- Cache discovery addresses, never values. Every object is validated before reuse.
nfsProgressSession = nfsProgressSession or {}
local session=nfsProgressSession
local captureProfiles={
  moneyDebug={hook=0x42F2110,vtable=0x21DA0B8,bytes={0x48,0x89,0xD8,0x88,0x93,0xA1,0x01,0,0},capacity=64},
  repDebug={hook=0x42F2498,vtable=0x21DACB0,bytes={0x48,0x89,0xD8,0x88,0x8B,0x99,0x01,0,0},capacity=64},
  repKeepers={hook=0x42C2006,vtable=0x21CFCA8,bytes={0x48,0x89,0xD8,0x88,0x8B,0xD8,0x01,0,0},capacity=2048},
  participantManagers={hook=0x40111BB,vtable=0x2145040,bytes={0x48,0x89,0xD8,0x48,0x89,0x93,0xC0,0x01,0,0},capacity=64},
}

local function hex(bytes)
  local values={}
  for _,byte in ipairs(bytes) do values[#values+1]=string.format('%02X',byte) end
  return table.concat(values,' ')
end
local function matches(address,expected)
  local bytes=readBytes(address,#expected,true)
  if not bytes or #bytes~=#expected then return false end
  for index,value in ipairs(expected) do if bytes[index]~=value then return false end end
  return true
end

local function assembleCapture(script,message)
  local ok,info=autoAssemble(script)
  if not ok then
    if not info and type(autoAssembleCheck)=='function' then
      local valid,problem=autoAssembleCheck(script,true,false)
      info=problem or (valid and 'Syntax checks passed, but memory allocation or writes failed.' or 'Syntax check failed.')
    end
    error(message .. ': ' .. tostring(info or 'Memory allocation or writes failed.'))
  end
  return info
end

function session.startCapture()
  if type(inMainThread)=='function' and not inMainThread() then
    synchronize(function() session.startCapture() end)
    return
  end
  local pid=tonumber((getProcessIDFromProcessName('NFS16.exe')))
  if not pid or pid==0 then error('NFS16.exe is not running') end
  if getOpenedProcessID()~=pid then openProcess(pid) end
  local base=getAddressSafe('NFS16.exe')
  if not base then error('Game module is not ready') end
  local capture=session.capture
  if capture and capture.pid==pid and capture.handle~=getOpenedProcessHandle()
    and capture.memory and readInteger(capture.memory)==0x4E465331 and readInteger(capture.memory+4)==capture.cookie then
    capture.handle=getOpenedProcessHandle()
  end
  if capture and (capture.pid~=pid or capture.handle~=getOpenedProcessHandle()) then
    for _,symbol in ipairs(capture.symbols) do pcall(unregisterSymbol,symbol) end
    session.capture=nil;capture=nil
  end
  if capture and capture.installed then return end
  for _,profile in pairs(captureProfiles) do
    if not matches(base+profile.hook,profile.bytes) then error('Unsupported constructor code. No discovery hook installed.') end
  end
  if not capture then
    capture={pid=pid,handle=getOpenedProcessHandle(),base=base,symbols={'nfsObjectCapture'},profiles={},cookie=(os.time()~getTickCount())&0x7FFFFFFF}
    -- CE alloc sizes are decimal: reserve 64 KiB for code and all pointer buffers.
    local lines={'[ENABLE]',string.format('alloc(nfsObjectCapture,65536,%X)',base+0x42F2110),'registersymbol(nfsObjectCapture)'}
    for name,profile in pairs(captureProfiles) do
      for _,suffix in ipairs({'Hook','Count','Data','Skip'}) do
        lines[#lines+1]='label(nfsCap' .. name .. suffix .. ')'
      end
      for _,suffix in ipairs({'Hook','Count','Data'}) do
        local symbol='nfsCap' .. name .. suffix
        lines[#lines+1]='registersymbol(' .. symbol .. ')';capture.symbols[#capture.symbols+1]=symbol
      end
    end
    lines[#lines+1]='nfsObjectCapture:'
    lines[#lines+1]='dd 4E465331'
    lines[#lines+1]=string.format('dd %X',capture.cookie)
    for name,profile in pairs(captureProfiles) do
      local prefix='nfsCap' .. name
      for _,line in ipairs({prefix .. 'Hook:','pushfq','push rax','push rcx','push rdx','mov rax,rbx',
        'mov edx,1','lock xadd [' .. prefix .. 'Count],edx',string.format('cmp edx,%X',profile.capacity),
        'jae ' .. prefix .. 'Skip','mov rcx,' .. prefix .. 'Data','mov [rcx+rdx*8],rax',
        prefix .. 'Skip:','pop rdx','pop rcx','pop rax','popfq','db ' .. hex(profile.bytes),
        string.format('jmp %X',base+profile.hook+#profile.bytes)}) do lines[#lines+1]=line end
    end
    for name,profile in pairs(captureProfiles) do
      local prefix='nfsCap' .. name
      for _,line in ipairs({'align 10 CC',prefix .. 'Count:','dd 0','align 10 CC',prefix .. 'Data:',
        'db ' .. string.rep('00 ',profile.capacity*8)}) do lines[#lines+1]=line end
    end
    lines[#lines+1]='[DISABLE]'
    assembleCapture(table.concat(lines,'\n'),'Could not allocate pointer capture')
    capture.memory=getAddress('nfsObjectCapture')
    for name,profile in pairs(captureProfiles) do
      capture.profiles[name]={count=getAddress('nfsCap' .. name .. 'Count'),data=getAddress('nfsCap' .. name .. 'Data')}
    end
    session.capture=capture
  end
  for _,record in pairs(capture.profiles) do
    if not writeInteger(record.count,0) then error('Could not reset pointer capture') end
  end
  local enable,disable={'[ENABLE]'}, {'[DISABLE]'}
  for name,profile in pairs(captureProfiles) do
    enable[#enable+1]=string.format('%X:',base+profile.hook)
    enable[#enable+1]='jmp nfsCap' .. name .. 'Hook'
    enable[#enable+1]='db ' .. string.rep('90 ',#profile.bytes-5)
    disable[#disable+1]=string.format('%X:',base+profile.hook)
    disable[#disable+1]='db ' .. hex(profile.bytes)
  end
  capture.script=table.concat(enable,'\n') .. '\n' .. table.concat(disable,'\n')
  capture.disableInfo=assembleCapture(capture.script,'Could not install pointer capture')
  capture.installed=true;capture.patchBytes={}
  for name,profile in pairs(captureProfiles) do capture.patchBytes[name]=readBytes(base+profile.hook,#profile.bytes,true) end
end

function session.stopCapture()
  local capture=session.capture
  if not capture or not capture.installed then return end
  if tonumber((getProcessIDFromProcessName('NFS16.exe')))~=capture.pid then
    for _,symbol in ipairs(capture.symbols) do pcall(unregisterSymbol,symbol) end
    capture.installed=false;session.capture=nil;return
  end
  if capture.pid~=getOpenedProcessID() or capture.handle~=getOpenedProcessHandle() then return end
  for name,profile in pairs(captureProfiles) do
    if not matches(capture.base+profile.hook,capture.patchBytes[name]) then error('Discovery hook changed; refusing to overwrite another patch.') end
  end
  local ok=autoAssemble(capture.script,capture.disableInfo)
  if not ok then error('Could not restore discovery hooks') end
  capture.installed=false
  -- Keep the small capture allocation until process exit: a game thread may still be returning through it.
end

local function captured(name)
  local capture=session.capture
  if not capture or capture.pid~=getOpenedProcessID() or capture.handle~=getOpenedProcessHandle() then return {} end
  local record=capture.profiles[name]
  if not record then return {} end
  local count=readInteger(record.count) or 0
  if count>captureProfiles[name].capacity then error('Pointer capture buffer is full. Stop capture, then initialize before loading the world again.') end
  local result,seen={},{}
  for index=0,math.min(count,captureProfiles[name].capacity)-1 do
    local address=readQword(record.data+index*8)
    if address and address~=0 and not seen[address] then seen[address]=true;result[#result+1]=address end
  end
  return result
end

function session.attach(base,context)
  local key=string.format('%s:%s:%X:%s',getOpenedProcessID(),getOpenedProcessHandle(),base,tostring(context or 0))
  if session.key~=key then session.key=key;session.objects={} end
  local codeKey=string.format('%s:%s:%X',getOpenedProcessID(),getOpenedProcessHandle(),base)
  if session.codeKey~=codeKey then session.codeKey=codeKey;session.code={} end
end

function session.seed(engine,field)
  local state=engine and engine.state
  if state and state.pid==getOpenedProcessID() and state.handle==getOpenedProcessHandle() then return state[field] end
end

local function checkpoint()
  local runtime=nfsTrainerRuntime
  if runtime and runtime.cancelRequested then error('Discovery cancelled.') end
end

function session.objectsFor(key,vtable,accept,seed)
  checkpoint()
  session.objects=session.objects or {}
  local function valid(address)
    return address and readQword(address)==vtable and accept(address)
  end
  local cached=session.objects[key]
  if cached and #cached>0 then
    local ok=true
    for _,address in ipairs(cached) do if not valid(address) then ok=false;break end end
    if ok then return cached end
  end
  if valid(seed) then session.objects[key]={seed};return session.objects[key] end
  local runtime=nfsTrainerRuntime
  if runtime and runtime.backgroundDiscovery and not runtime.preparing then
    error('Game objects changed. Read current values again to rediscover them.')
  end
  local addresses={}
  local candidates=captured(key)
  if key:match('^participant:') then
    candidates={}
    for _,manager in ipairs(captured('participantManagers')) do
      if readQword(manager)==getAddressSafe('NFS16.exe')+captureProfiles.participantManagers.vtable then
        local sentinel=manager+0x1B0
        local pending={readQword(manager+0x1C0)}
        local seen,count={},0
        while #pending>0 do
          local node=table.remove(pending)
          if node and node~=0 and node~=sentinel and not seen[node] then
            seen[node]=true;count=count+1
            if count>1024 then error('Participant map exceeds the supported limit') end
            candidates[#candidates+1]=readQword(node+0x20)
            for _,offset in ipairs({0,8}) do
              local child=readQword(node+offset)
              if child and child~=0 then pending[#pending+1]=child end
            end
          end
        end
      end
    end
  end
  for _,address in ipairs(candidates) do if valid(address) then addresses[#addresses+1]=address end end
  checkpoint()
  if #addresses>0 then session.objects[key]=addresses end
  if #addresses==0 then
    session.startCapture()
    error('Pointer capture is ready. Load the world, then read values again. For a fresh session, enable capture at the main menu before the first world entry.')
  end
  return addresses
end

function session.uniqueCode(signature,base,size,hint)
  checkpoint()
  local key=string.format('%s:%s:%X',getOpenedProcessID(),getOpenedProcessHandle(),base)
  if session.codeKey~=key then session.codeKey=key;session.code={} end
  session.code=session.code or {}
  local cached=session.code[signature] or (hint and base+hint)
  local expected={}
  for token in signature:gmatch('%S+') do expected[#expected+1]=token=='??' and -1 or tonumber(token,16) end
  if cached and cached>=base and cached+#expected<=base+size then
    local bytes=readBytes(cached,#expected,true)
    local ok=bytes and #bytes==#expected
    if ok then for index,value in ipairs(expected) do if value~=-1 and bytes[index]~=value then ok=false;break end end end
    if ok then return cached end
  end
  if type(AOBScanModuleUnique)~='function' then error('This tool requires Cheat Engine module-scoped scanning.') end
  local address=AOBScanModuleUnique('NFS16.exe',signature,'+X',1,'1')
  checkpoint()
  if not address or address<base or address+#expected>base+size then error('REP keeper code is missing or ambiguous; no award sent') end
  session.code[signature]=address
  return address
end

return session
