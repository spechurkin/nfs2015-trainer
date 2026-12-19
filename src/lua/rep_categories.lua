-- Resolve debug RPC indices through named keeper bindings and the award switch.
local categories = {}
local names = {'Speed','Style','Build','Crew','Outlaw'}
local runtime=nfsTrainerRuntime
local sourceDir=(debug.getinfo(1,'S').source:match('^@(.+[/\\])') or '')
local discovery=runtime and runtime.module('nfs_session') or dofile(sourceDir..'nfs_session.lua')

function categories.normalize(value)
  if value==nil then return 'All' end
  if type(value)=='string' then
    local key=value:match('^%s*(.-)%s*$'):lower()
    if key=='all' then return 'All' end
    for _,name in ipairs(names) do if key==name:lower() then return name end end
  end
  error('Category must be All, Speed, Style, Build, Crew, or Outlaw')
end

function categories.discover(base,size)
  -- Module identity is independent of world/context identity; code is rechecked on reuse.
  if not discovery.codeKey then discovery.attach(base) end
  local function inside(address,length)
    return type(address)=='number' and address>=base and address+length<=base+size
  end
  local function unique(signature,hint)
    return discovery.uniqueCode(signature,base,size,hint)
  end
  local function bytes(address,length)
    if not inside(address,length) then error('REP code points outside the current module') end
    local result=readBytes(address,length,true)
    if not result or #result~=length then error('REP keeper code is unreadable') end
    local chars={}
    for index,value in ipairs(result) do chars[index]=string.char(value) end
    return table.concat(chars)
  end
  local function hash(name)
    local value=5381
    for index=1,#name do value=((value*33)~name:byte(index))&0xFFFFFFFF end
    return value
  end
  local offsets,first,last={}
  local bindingHints={Style=0x46CFB98,Speed=0x46CFC14,Build=0x46CFC90,Crew=0x46CFD0C,Outlaw=0x46CFD88}
  for _,name in ipairs(names) do
    local value=hash(name .. 'ScoreKeeper')
    local hashBytes=string.format('%02X %02X %02X %02X',value&255,(value>>8)&255,(value>>16)&255,(value>>24)&255)
    local address=unique('C7 45 EF ' .. hashBytes ..
      ' 0F 28 45 E7 66 0F 7F 45 E7 4C 8D 45 E7 48 8D 55 67 48 89 D9 E8 ?? ?? ?? ?? 48 89 C6 48 8B 08 48 39 8B ?? ?? ?? ??',bindingHints[name])
    local offset=readInteger(address+41)
    if not offset or offset<0x100 or offset>0x1000 or offset%8~=0 or offsets[offset] then
      error('REP keeper binding offsets are invalid')
    end
    offsets[offset]=name
    first=math.min(first or address,address);last=math.max(last or address,address)
  end
  if last-first>0x1000 then error('REP keeper bindings do not belong to one code block') end

  local handler=unique('48 89 6C 24 18 48 89 74 24 20 41 56 48 83 EC 20 48 8B 81 ?? ?? 00 00 44 89 C5 41 89 D6 48 89 CE',0x46CB950)
  local code=bytes(handler,0x140)
  local position=code:find(string.char(0x41,0x83,0xFE,0x05,0x0F,0x87),1,true)
  if not position then error('REP award switch is unavailable') end
  local switch=handler+position-1
  if bytes(switch+10,6)~=string.char(0x4C,0x89,0xF0,0x4C,0x8D,0x35)
    or bytes(switch+20,4)~=string.char(0x41,0x8B,0x8C,0x86)
    or bytes(switch+28,5)~=string.char(0x4C,0x01,0xF1,0xFF,0xE1) then
    error('REP award switch has an unsupported layout')
  end
  local displacement=readInteger(switch+16,true)
  if not displacement or switch+20+displacement~=base then error('REP switch base differs from the current module') end
  local tableRva=readInteger(switch+24)
  if not tableRva or not inside(base+tableRva,24) then error('REP switch table is invalid') end

  local registers={
    {load={0x4C,0x8B,0x81},test={0x4D,0x85,0xC0}},
    {load={0x48,0x8B,0x91},test={0x48,0x85,0xD2}},
    {load={0x4C,0x8B,0x89},test={0x4D,0x85,0xC9}},
    {load={0x4C,0x8B,0x91},test={0x4D,0x85,0xD2}},
    {load={0x4C,0x8B,0x99},test={0x4D,0x85,0xDB}},
  }
  local byTest={}
  for _,register in ipairs(registers) do
    local prefix=string.char(table.unpack(register.load))
    local start=code:find(prefix,1,true)
    if not start or start>=position or code:find(prefix,start+1,true) then error('REP keeper register assignment is ambiguous') end
    local offset=readInteger(handler+start-1+3)
    local name=offset and offsets[offset]
    if not name then error('REP keeper register is not bound to a named category') end
    byTest[string.char(table.unpack(register.test))]=name
  end
  local indices={}
  for index=0,4 do
    local targetRva=readInteger(base+tableRva+index*4)
    if not targetRva then error('REP switch target is unreadable') end
    local name=byTest[bytes(base+targetRva,3)]
    if not name or indices[name]~=nil then error('REP switch category mapping is invalid') end
    indices[name]=index
  end
  return indices
end

function categories.plan(amount,selection,indices)
  local shares={0,0,0,0,0}
  if selection=='All' then
    for position,name in ipairs(names) do
      shares[indices[name]+1]=math.floor(amount/5)+(position<=amount%5 and 1 or 0)
    end
  else
    shares[indices[selection]+1]=amount
  end
  return shares
end

function categories.names() return {'Speed','Style','Build','Crew','Outlaw'} end
return categories
