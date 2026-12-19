-- Drift event score multiplier: scales only the outgoing authoritative linear velocity
-- while drifting, leaving local car physics untouched. No constructor capture required.
nfsDriftMultiplier = nfsDriftMultiplier or {}

local runtime = nfsTrainerRuntime
local sourceDir = (debug.getinfo(1, 'S').source:match('^@(.+[/\\])') or '')
local discovery = runtime and runtime.module('nfs_session') or dofile(sourceDir .. 'nfs_session.lua')
local engine = nfsDriftMultiplier

local MAGIC = 0x4E465344 -- 'NFSD'
local MIN_MULTIPLIER = 1.0
local MAX_MULTIPLIER = 100.0
-- Server DriftScoreCoreLogicPrefab AngleFactor curve begins above ~0.17 rad (~9.7 deg).
local DEFAULT_MIN_ANGLE_RAD = 0.16
-- Require >= 4 m/s (~14.4 km/h) so stationary spins are never scaled.
local DEFAULT_MIN_SPEED_SQ = 16.0

local PROFILE = {
  signatureRva = 0x41AED84,
  hookOffset = 5,
  hookRva = 0x41AED89,
  prefixOffset = -7,
  prefixBytes = {0x48,0x8D,0x55,0xA0,0x48,0x89,0xD9},
  signature = 'E8 ?? ?? ?? ?? 48 89 C2 41 B9 0F 05 4E C3 4C 8D 44 24 30 48 89 F1',
  hookBytes = {0x48,0x89,0xC2,0x41,0xB9,0x0F,0x05,0x4E,0xC3},
  suffixOffset = 22,
  suffixBytes = {0x45,0x8D,0x89,0xF6,0xFA,0xB1,0x3C,0xE8},
}

local function emit(state, event, ...)
  if runtime and runtime.onEvent then pcall(runtime.onEvent, 'drift', state, event, ...) end
end

local function hex(bytes)
  local values = {}
  for _, byte in ipairs(bytes) do values[#values+1] = string.format('%02X', byte) end
  return table.concat(values, ' ')
end

local function matches(address, expected)
  local bytes = readBytes(address, #expected, true)
  if not bytes or #bytes ~= #expected then return false end
  for index, value in ipairs(expected) do
    if bytes[index] ~= value then return false end
  end
  return true
end

local function validateMultiplier(value)
  local text = type(value) == 'string' and value:gsub('^%s+', ''):gsub('%s+$', ''):gsub(',', '.', 1) or value
  local numeric = tonumber(text)
  if not numeric or numeric ~= numeric or numeric == math.huge or numeric == -math.huge then
    error('Enter a number between 1 and 100 (for example 3 or 2.5).')
  end
  if numeric < MIN_MULTIPLIER or numeric > MAX_MULTIPLIER then
    error(string.format('Drift multiplier must be between %.1f and %.0f.', MIN_MULTIPLIER, MAX_MULTIPLIER))
  end
  return numeric
end

local function attachProcess()
  local pid = tonumber((getProcessIDFromProcessName('NFS16.exe')))
  if not pid or pid == 0 then error('NFS16.exe is not running') end
  if getOpenedProcessID() ~= pid then openProcess(pid) end
  local base = getAddressSafe('NFS16.exe')
  local size = getModuleSize('NFS16.exe')
  if not base or not size then error('Game module is not ready') end
  return pid, getOpenedProcessHandle(), base, size
end

local function assemble(script, message)
  local ok, info = autoAssemble(script)
  if not ok then
    if not info and type(autoAssembleCheck) == 'function' then
      local valid, problem = autoAssembleCheck(script, true, false)
      info = problem or (valid and 'Syntax checks passed, but memory allocation or writes failed.' or 'Syntax check failed.')
    end
    error(message .. ': ' .. tostring(info or 'Memory allocation or writes failed.'))
  end
  return info
end

local function clearStale(state)
  if not state then return end
  if state.symbols then
    for _, symbol in ipairs(state.symbols) do pcall(unregisterSymbol, symbol) end
  end
  state.installed = false
  state.stopped = true
  engine.state = nil
end

local function resolveHookAddress(base, size)
  local ok, sigAddress = pcall(discovery.uniqueCode, PROFILE.signature, base, size, PROFILE.signatureRva)
  if not ok then
    error('Vehicle network code is missing or ambiguous; drift multiplier not enabled.')
  end
  local hookAddress = sigAddress + PROFILE.hookOffset
  if not matches(sigAddress + PROFILE.prefixOffset, PROFILE.prefixBytes)
    or not matches(hookAddress, PROFILE.hookBytes)
    or not matches(sigAddress + PROFILE.suffixOffset, PROFILE.suffixBytes) then
    error('Unsupported vehicle network code. Drift multiplier hook was not installed.')
  end
  return hookAddress
end

local function writeFloatChecked(address, value, label)
  if not writeFloat(address, value) then error('Could not write ' .. label) end
end

local function writeIntChecked(address, value, label)
  if not writeInteger(address, value) then error('Could not write ' .. label) end
end

function engine.start(multiplier)
  local mult = validateMultiplier(multiplier == nil and 3.0 or multiplier)
  local pid, handle, base, size = attachProcess()
  local state = engine.state
  if state and state.pid == pid and state.handle ~= handle
    and state.control and readInteger(state.control) == MAGIC and readInteger(state.control + 4) == state.cookie then
    state.handle = handle
  end
  if state and (state.pid ~= pid or state.handle ~= handle or state.base ~= base) then
    clearStale(state)
    state = nil
  end
  if state and state.installed then
    writeFloatChecked(state.control + 0x0C, mult, 'drift multiplier')
    writeIntChecked(state.control + 0x08, 1, 'drift multiplier enable flag')
    state.multiplier = mult
    state.stopped = false
    emit(state, 'UPDATED', string.format('%.2fx', mult))
    return mult
  end
  local hookAddress = state and state.hookAddress or resolveHookAddress(base, size)
  if not matches(hookAddress, PROFILE.hookBytes) then
    error('Vehicle network code changed; refusing to install drift multiplier hook.')
  end
  if not state then
    local cookie = (os.time() ~ getTickCount() ~ 0x44524654) & 0x7FFFFFFF
    local symbols = {'nfsDriftHook', 'nfsDriftControl', 'nfsDriftTrampoline'}
    -- CE alloc sizes are decimal: 4096 bytes for trampoline and control block.
    local allocLines = {
      '[ENABLE]',
      string.format('alloc(nfsDriftHook,4096,%X)', hookAddress),
      'label(nfsDriftControl)',
      'label(nfsDriftTrampoline)',
      'label(nfsDriftSkip)',
      'registersymbol(nfsDriftHook)',
      'registersymbol(nfsDriftControl)',
      'registersymbol(nfsDriftTrampoline)',
      'nfsDriftHook:',
      'nfsDriftControl:',
      string.format('dd %X', MAGIC),
      string.format('dd %X', cookie),
      'dd 0', -- +0x08 enabled
      'dd 3F800000', -- +0x0C multiplier (1.0f)
      'dd 3E23D70A', -- +0x10 minAngleRad (0.16f)
      'dd 41800000', -- +0x14 minSpeedSq (16.0f)
      'dd 0', -- +0x18 ticksTotal
      'dd 0', -- +0x1C ticksScaled
      'dd 0', -- +0x20 lastAngleRad
      'dd 0', -- +0x24 lastSpeedSq
      'dd 0', -- +0x28 lastScaled
      'align 10 CC',
      'nfsDriftTrampoline:',
      'pushfq',
      'push rcx',
      'sub rsp,30',
      'movups [rsp],xmm0',
      'movups [rsp+10],xmm1',
      'movups [rsp+20],xmm2',
      'inc dword ptr [nfsDriftControl+18]',
      'mov dword ptr [nfsDriftControl+28],0',
      'cmp dword ptr [nfsDriftControl+08],0',
      'je nfsDriftSkip',
      'test rdi,rdi',
      'jz nfsDriftSkip',
      'mov rcx,[rdi+908]',
      'test rcx,rcx',
      'jz nfsDriftSkip',
      'mov ecx,[rcx+334]',
      'and ecx,7FFFFFFF',
      'mov [nfsDriftControl+20],ecx',
      'movss xmm0,[nfsDriftControl+20]',
      'movss xmm1,[rax]',
      'mulss xmm1,xmm1',
      'movss xmm2,[rax+4]',
      'mulss xmm2,xmm2',
      'addss xmm1,xmm2',
      'movss xmm2,[rax+8]',
      'mulss xmm2,xmm2',
      'addss xmm1,xmm2',
      'movss [nfsDriftControl+24],xmm1',
      'comiss xmm0,[nfsDriftControl+10]',
      'jb nfsDriftSkip',
      'jp nfsDriftSkip',
      'comiss xmm1,[nfsDriftControl+14]',
      'jb nfsDriftSkip',
      'jp nfsDriftSkip',
      'movss xmm0,[nfsDriftControl+0C]',
      'movss xmm1,[rax]',
      'mulss xmm1,xmm0',
      'movss [rax],xmm1',
      'movss xmm1,[rax+4]',
      'mulss xmm1,xmm0',
      'movss [rax+4],xmm1',
      'movss xmm1,[rax+8]',
      'mulss xmm1,xmm0',
      'movss [rax+8],xmm1',
      'mov dword ptr [nfsDriftControl+28],1',
      'inc dword ptr [nfsDriftControl+1C]',
      'nfsDriftSkip:',
      'movups xmm2,[rsp+20]',
      'movups xmm1,[rsp+10]',
      'movups xmm0,[rsp]',
      'add rsp,30',
      'pop rcx',
      'popfq',
      'db ' .. hex(PROFILE.hookBytes),
      string.format('jmp %X', hookAddress + #PROFILE.hookBytes),
      '[DISABLE]',
    }
    assemble(table.concat(allocLines, '\n'), 'Could not allocate drift multiplier hook')
    state = {
      pid = pid, handle = handle, base = base, hookAddress = hookAddress,
      control = getAddress('nfsDriftControl'), cookie = cookie,
      symbols = symbols, installed = false, stopped = true, multiplier = mult,
    }
    engine.state = state
  end
  writeFloatChecked(state.control + 0x0C, mult, 'drift multiplier')
  writeFloatChecked(state.control + 0x10, DEFAULT_MIN_ANGLE_RAD, 'minimum drift angle')
  writeFloatChecked(state.control + 0x14, DEFAULT_MIN_SPEED_SQ, 'minimum drift speed')
  writeIntChecked(state.control + 0x18, 0, 'total tick counter')
  writeIntChecked(state.control + 0x1C, 0, 'scaled tick counter')
  writeIntChecked(state.control + 0x20, 0, 'last angle')
  writeIntChecked(state.control + 0x24, 0, 'last speed')
  writeIntChecked(state.control + 0x28, 0, 'last scaled flag')
  writeIntChecked(state.control + 0x08, 1, 'drift multiplier enable flag')
  local patchScript = table.concat({
    '[ENABLE]',
    string.format('%X:', hookAddress),
    'jmp nfsDriftTrampoline',
    'db ' .. string.rep('90 ', #PROFILE.hookBytes - 5),
    '[DISABLE]',
    string.format('%X:', hookAddress),
    'db ' .. hex(PROFILE.hookBytes),
  }, '\n')
  state.script = patchScript
  state.disableInfo = assemble(patchScript, 'Could not install drift multiplier hook')
  state.patchBytes = readBytes(hookAddress, #PROFILE.hookBytes, true)
  state.installed = true
  state.stopped = false
  state.multiplier = mult
  emit(state, 'ENABLED', string.format('%.2fx', mult), string.format('%X', hookAddress))
  return mult
end

function engine.stop()
  local state = engine.state
  if not state or not state.installed then
    if state then state.stopped = true end
    return true
  end
  local pid = tonumber((getProcessIDFromProcessName('NFS16.exe')))
  if pid ~= state.pid then
    clearStale(state)
    return true
  end
  if state.pid ~= getOpenedProcessID() or state.handle ~= getOpenedProcessHandle() then
    return true
  end
  pcall(writeInteger, state.control + 0x08, 0)
  if not matches(state.hookAddress, state.patchBytes) then
    error('Drift multiplier hook changed; refusing to overwrite another patch.')
  end
  local ok = autoAssemble(state.script, state.disableInfo)
  if not ok then error('Could not restore vehicle network code.') end
  state.installed = false
  state.stopped = true
  emit(state, 'DISABLED')
  -- Keep the small allocation until process exit: a game thread may still be returning through it.
  return true
end

function engine.status()
  local state = engine.state
  if not state or not state.installed then
    return {active = false}
  end
  local pid = tonumber((getProcessIDFromProcessName('NFS16.exe')))
  if pid ~= state.pid then
    clearStale(state)
    return {active = false, processChanged = true}
  end
  if state.pid ~= getOpenedProcessID() or state.handle ~= getOpenedProcessHandle() then
    return {active = true, multiplier = state.multiplier, ticksTotal = 0, ticksScaled = 0, angleDeg = 0, speedKmh = 0, drifting = false}
  end
  local total = readInteger(state.control + 0x18) or 0
  local scaled = readInteger(state.control + 0x1C) or 0
  local angleRad = readFloat(state.control + 0x20) or 0
  local speedSq = readFloat(state.control + 0x24) or 0
  local lastScaled = (readInteger(state.control + 0x28) or 0) ~= 0
  return {
    active = true,
    multiplier = state.multiplier,
    ticksTotal = total,
    ticksScaled = scaled,
    angleDeg = angleRad * 57.2957795,
    speedKmh = speedSq > 0 and (math.sqrt(speedSq) * 3.6) or 0,
    drifting = lastScaled,
  }
end

engine.profile = PROFILE
return engine
