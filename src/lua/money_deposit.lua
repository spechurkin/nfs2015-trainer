-- One bounded deposit RPC, on the game's own client thread. Does not write a balance.
nfsMoneyDeposit = nfsMoneyDeposit or {}

local runtime = nfsTrainerRuntime
local sourceDir = (debug.getinfo(1, 'S').source:match('^@(.+[/\\])') or '')
local discovery = runtime and runtime.module('nfs_session') or dofile(sourceDir .. 'nfs_session.lua')
local root = runtime and runtime.logDirectory or (sourceDir .. '../../artifacts/')
local gate, receive, sender, debugVtable

local function emit(state, kind, ...)
  local fields = {kind, tostring(os.time())}
  for _, value in ipairs({...}) do fields[#fields+1] = tostring(value) end
  local line = table.concat(fields, '\t')
  if state.file ~= nil then state.file:write(line .. '\n') end
  print(line)
  if runtime and runtime.onEvent then pcall(runtime.onEvent,'money',state,kind,...) end
end

local function balanceNodes(object)
  local sentinel = object + 0x1B8
  local pending = {readQword(object + 0x1C8)}
  local seen, rows = {}, {}
  while #pending > 0 do
    local address = table.remove(pending)
    if address ~= nil and address ~= 0 and address ~= sentinel and not seen[address] then
      seen[address] = true
      if #rows >= 64 then error('Unexpectedly large debug balance map') end
      local key, balance = readQword(address + 0x20), readInteger(address + 0x28)
      if key == nil or balance == nil then error('Debug balance map became unreadable') end
      rows[#rows+1] = {key=key, balance=balance}
      local left, right = readQword(address), readQword(address + 8)
      if left ~= nil and left ~= 0 then pending[#pending+1] = left end
      if right ~= nil and right ~= 0 then pending[#pending+1] = right end
    end
  end
  return rows
end

local function checkBytes(address, expected)
  local bytes = readBytes(address, #expected, true)
  if bytes == nil then error(string.format('Unreadable code at %X', address)) end
  for index, value in ipairs(expected) do
    if bytes[index] ~= value then error(string.format('Code signature differs at %X', address)) end
  end
end

local function resolveProfile()
  local base = getAddressSafe('NFS16.exe')
  local size = getModuleSize('NFS16.exe')
  if base == nil or size == nil then error('Cannot resolve the game module') end
  local profile = {base=base, size=size, contextGetter=base+0x3759E40,
    depositName=base+0x21DA208, withdrawName=base+0x21DA240,
    participantVtable=base+0x2144FA0, participantReferenceVtable=base+0x2144FC8}
  gate, receive, sender, debugVtable = base+0x42C9FE0, base+0x4450780, base+0x46A5B10, base+0x21DA0B8
  checkBytes(gate, {0x48,0x89,0xE0,0x44,0x89,0x48,0x20,0x44,0x89,0x40,0x18})
  checkBytes(receive, {0x89,0x54,0x24,0x10,0x48,0x83,0xEC,0x28})
  checkBytes(sender, {0x56,0x57,0x41,0x56,0x48,0x81,0xEC,0x60,0x03,0x00,0x00})
  checkBytes(base+0x383CDB0, {0x48,0x8B,0x81,0xA0,0x02,0x00,0x00,0x4C,0x8B,0x81,0xA8,0x02,0x00,0x00})
  checkBytes(base+0x4013780, {0x4C,0x8B,0x40,0x20,0x49,0x8B,0x88,0xD8,0x01,0x00,0x00})
  local instruction = base+0x40136C5
  checkBytes(instruction, {0x48,0x8B,0x05})
  local displacement = readInteger(instruction+3, true)
  if displacement == nil then error('Cannot resolve the client context slot') end
  profile.contextSlot = instruction+7+displacement
  if profile.contextSlot < base or profile.contextSlot+8 > base+size then error('Client context slot is outside the module') end
  if readString(profile.depositName, 80) ~= 'ClientBankBalanceDebugMenuEntity::depositInvoker' then error('Unexpected invoker metadata') end
  return profile
end

local function localPlayer(profile)
  local context = readQword(profile.contextSlot)
  local manager = context and context ~= 0 and readQword(context+0x68)
  if not manager or manager == 0 then error('Local player manager is unavailable; enter the world first') end
  local first, last = readQword(manager+0x2A0), readQword(manager+0x2A8)
  if not first or not last or first == 0 or last < first or (last-first)%8 ~= 0 or last-first > 64 then
    error('Local player list is invalid')
  end
  local found, count = nil, 0
  for address=first,last-8,8 do
    local player = readQword(address)
    if player and player ~= 0 and readInteger(player+0x98) == 0 then found=player; count=count+1 end
  end
  if count ~= 1 then error('Local player index 0 is not uniquely available') end
  return found
end

local function participantOwner(participant)
  local holder = readQword(participant+0x1D8)
  local reference = holder and holder ~= 0 and readQword(holder)
  return reference and reference ~= 0 and reference-8 or nil
end

local function pointerPattern(address)
  local bytes = {}
  for index=0,7 do bytes[#bytes+1] = string.format('%02X', (address >> (index*8)) & 0xFF) end
  return table.concat(bytes, ' ')
end

local function ownParticipant(profile, player)
  local seed=discovery.seed(nfsMoneyDeposit,'participant') or discovery.seed(nfsRepAward,'participant')
  local matches=discovery.objectsFor('participant:' .. tostring(player),profile.participantVtable,function(participant)
    return readQword(participant+0x120)==profile.participantReferenceVtable and participantOwner(participant)==player
  end,seed)
  if #matches~=1 then error('Local participant is not uniquely available; enter the world and retry') end
  return matches[1]
end

local function participantBalance(object, participant)
  local token = readQword(participant+0x190)
  if token == nil or token == 0 then return nil end
  local key, balance, count = token & ~1, nil, 0
  for _, row in ipairs(balanceNodes(object)) do
    if row.key == key then balance=row.balance; count=count+1 end
  end
  if count == 0 then return nil end
  if count ~= 1 or balance < 0 or balance > 0x7FFFFFFF then error('Local participant balance is invalid') end
  return balance, key
end

function nfsMoneyDeposit.stop()
  local state = nfsMoneyDeposit.state
  if state == nil or state.stopped then return end
  local openedHere = getOpenedProcessID() == state.pid
  local sameTarget = openedHere and tonumber((getProcessIDFromProcessName('NFS16.exe'))) == state.pid
    and (state.handle == nil or getOpenedProcessHandle() == state.handle)
  if state.phase == 'calling' and sameTarget then
    print('Deposit call is in progress; its allocation and debugger must remain until return.')
    return
  end
  state.stopped = true
  if openedHere then for _, address in ipairs(state.breakpoints) do pcall(debug_removeBreakpoint, address) end end
  if state.timer ~= nil then state.timer.Enabled=false; state.timer.destroy(); state.timer=nil end
  emit(state, 'END', state.phase, state.incoming)
  if state.file ~= nil then state.file:close(); state.file=nil end
  if state.disableInfo ~= nil then
    if sameTarget then
      local freed = autoAssemble(state.assembly, state.disableInfo)
      if not freed then print('Could not free deposit scratch allocation') end
    else
      -- The old allocation belongs to the old process; never free its address in a new target.
      unregisterSymbol('nfsMoneyDepositControl')
      unregisterSymbol('nfsMoneyDepositThunk')
    end
  end
  if state.attachedHere and openedHere then pcall(detachIfPossible) end
end

local function begin(amount)
  if amount ~= nil and (type(amount) ~= 'number' or amount % 1 ~= 0 or amount < 1 or amount > 1000000) then
    error('Deposit must be an integer between 1 and 1000000')
  end
  local pid = tonumber((getProcessIDFromProcessName('NFS16.exe')))
  if pid == nil or pid == 0 then error('NFS16.exe is not running') end
  if nfsMoneyDeposit.state ~= nil and not nfsMoneyDeposit.state.stopped then
    if nfsMoneyDeposit.state.pid ~= pid or nfsMoneyDeposit.state.phase == 'returned'
      or nfsMoneyDeposit.state.phase == 'inspected' then nfsMoneyDeposit.stop()
    else error('Deposit experiment already active') end
  end
  if getOpenedProcessID() ~= pid then openProcess(pid) end
  if getOpenedProcessID() ~= pid then error('CE could not open NFS16.exe PID ' .. tostring(pid)) end
  nfsMoneyDeposit.attempted = nfsMoneyDeposit.attempted or {}
  local profile = resolveProfile()
  discovery.attach(profile.base,readQword(profile.contextSlot))
  local player = localPlayer(profile)
  if amount ~= nil then
    if nfsMoneyTrace ~= nil then nfsMoneyTrace.stop() end
    if nfsMoneyFlow ~= nil then nfsMoneyFlow.stop() end
    if debug_isDebugging() and debug_getCurrentDebuggerInterface() ~= 2 then error('Another debugger is active') end
    if #(debug_getBreakpointList() or {}) ~= 0 then error('Remove existing breakpoints first') end
  end

  print('Locating the live debug bank object...')
  local candidates=discovery.objectsFor('moneyDebug',debugVtable,function(address)
    return readQword(address + 0x180) == address + 0x48
      and readQword(address + 0x190) == profile.depositName
      and readQword(address + 0x1A8) == profile.withdrawName
  end,discovery.seed(nfsMoneyDeposit,'object'))
  if #candidates ~= 1 then error('Expected exactly one live debug bank object') end
  local object = candidates[1]
  print('Locating your local participant...')
  local participant = ownParticipant(profile, player)
  local baseline, key = participantBalance(object, participant)
  if baseline == nil then error('Your bank balance has not arrived yet; enter the world and retry') end
  local path = root .. string.format('money-deposit-auto-%d-%d-%d.tsv', pid, os.time(), getTickCount())
  local existing = io.open(path, 'r')
  if existing ~= nil then existing:close(); error('Trial log already exists for this PID; inspect it before any repeat') end
  local file, message = io.open(path, 'w')
  if file == nil then error(message) end
  local state = {pid=pid, handle=getOpenedProcessHandle(), object=object, localPlayer=player, profile=profile, file=file,
    baseline=baseline, selfKey=key, participant=participant,
    phase='arming', incoming=0, breakpoints={}, stopped=false, attachedHere=amount ~= nil and not debug_isDebugging(),
    deadline=getTickCount()+180000}
  nfsMoneyDeposit.state = state
  emit(state, 'START', pid, 'AUTO_BALANCE', string.format('%X', object), amount and '+' .. tostring(amount) or 'READ_ONLY')
  emit(state, 'BALANCE_FOUND', baseline, string.format('%X', participant))
  if amount == nil then
    state.phase='inspected'; nfsMoneyDeposit.stop(); return baseline
  end

  local lines = {
    '[ENABLE]', string.format('alloc(nfsMoneyDepositThunk,2048,%X)', gate),
    'label(nfsMoneyDepositControl)', 'label(depositMissingContext)', 'label(depositWrongRealm)', 'label(depositRestore)',
    'registersymbol(nfsMoneyDepositThunk)', 'registersymbol(nfsMoneyDepositControl)',
    'nfsMoneyDepositThunk:', 'pushfq',
  }
  local registers = {'rax','rcx','rdx','rbx','rbp','rsi','rdi','r8','r9','r10','r11','r12','r13','r14','r15'}
  for _, name in ipairs(registers) do lines[#lines+1] = 'push ' .. name end
  lines[#lines+1] = 'sub rsp,428'
  -- FXSAVE64 [rsp+20], with a 16-byte-aligned buffer beyond Win64 shadow space.
  lines[#lines+1] = 'db 48 0F AE 44 24 20'
  for index=0,15 do lines[#lines+1] = string.format('vmovdqu [rsp+%X],ymm%d', 0x220+index*32, index) end
  local body = {
    'mov dword ptr [nfsMoneyDepositControl],1', string.format('call %X', profile.contextGetter), 'test rax,rax', 'jz depositMissingContext',
    'mov eax,[rax]', 'mov [nfsMoneyDepositControl+4],eax', 'cmp eax,0', 'jne depositWrongRealm',
    'mov rcx,[nfsMoneyDepositControl+10]', 'mov rdx,[nfsMoneyDepositControl+8]', string.format('mov r8d,%X', amount or 0),
    string.format('call %X', sender), 'mov dword ptr [nfsMoneyDepositControl],2', 'jmp depositRestore',
    'depositMissingContext:', 'mov dword ptr [nfsMoneyDepositControl],3', 'jmp depositRestore',
    'depositWrongRealm:', 'mov dword ptr [nfsMoneyDepositControl],4', 'depositRestore:',
    'db 48 0F AE 4C 24 20',
  }
  for _, line in ipairs(body) do lines[#lines+1] = line end
  for index=0,15 do lines[#lines+1] = string.format('vmovdqu ymm%d,[rsp+%X]', index, 0x220+index*32) end
  lines[#lines+1] = 'add rsp,428'
  for index=#registers,1,-1 do lines[#lines+1] = 'pop ' .. registers[index] end
  for _, line in ipairs({'popfq',string.format('jmp %X', gate),'align 10 CC','nfsMoneyDepositControl:',
    'dd 0','dd 0','dq 0',string.format('dq %X', object+0x180),
    '[DISABLE]','unregistersymbol(nfsMoneyDepositControl)','unregistersymbol(nfsMoneyDepositThunk)',
    'dealloc(nfsMoneyDepositThunk)'}) do lines[#lines+1]=line end
  if amount ~= nil then state.assembly = table.concat(lines, '\n') end
  local ok, failure = pcall(function()
    if amount ~= nil then
      local assembled, info = autoAssemble(state.assembly)
      if not assembled then error('Could not assemble deposit trampoline: ' .. tostring(info)) end
      state.disableInfo = info
      state.thunk = getAddress('nfsMoneyDepositThunk')
      state.control = getAddress('nfsMoneyDepositControl')
    end
    if state.attachedHere then debugProcess(2) end
    if not debug_isDebugging() or debug_getCurrentDebuggerInterface() ~= 2 then error('VEH did not attach') end
    state.phase='armed'
    debug_setBreakpoint(gate, 1, bptExecute, bpmDebugRegister, function()
      local handled, problem = pcall(function()
        if state.phase == 'calling' then
          if RSP == state.savedRsp and RCX == state.savedRcx and RDX == state.participant then
            local status = readInteger(state.control)
            state.phase='returned'
            emit(state, 'RETURN', status or -1, readInteger(state.control+4) or -1)
            pcall(debug_removeBreakpoint, gate)
            state.deadline=getTickCount()+90000
          end
          return
        end
        if state.phase ~= 'armed' then return end
        if getOpenedProcessID() ~= pid or getOpenedProcessHandle() ~= state.handle
          or readQword(object) ~= debugVtable then error('Process/object changed') end
        local participant = RDX
        local currentPlayer = localPlayer(profile)
        if currentPlayer ~= state.localPlayer then error('Local player changed; start again after entering the world') end
        if participantOwner(participant) ~= currentPlayer then return end
        local referenceVtable = readQword(participant+0x120)
        if referenceVtable == nil or referenceVtable < profile.base or referenceVtable >= profile.base+profile.size then
          error('Participant reference interface is not valid')
        end
        if RSP % 16 ~= 8 then error('Unexpected Win64 stack alignment') end
        local baseline, selfKey = participantBalance(object, participant)
        if baseline == nil then return end
        state.baseline, state.selfKey = baseline, selfKey
        emit(state, 'BALANCE_FOUND', baseline, string.format('%X', participant))
        if amount == nil then
          state.phase='inspected'
          pcall(debug_removeBreakpoint, gate)
          state.finishRequested=true
          return
        end
        if baseline+amount > 0x7FFFFFFF then error('Deposit would overflow a signed balance') end
        local trialKey = string.format('%d-%d-%d', pid, baseline, amount)
        if nfsMoneyDeposit.attempted[trialKey] then error('This deposit was already attempted; wait for the balance to update') end
        if not writeQword(state.control+8, participant) then error('Cannot set scratch participant argument') end
        state.savedRsp, state.savedRcx, state.participant = RSP, RCX, participant
        state.phase='calling'
        nfsMoneyDeposit.sentPid = pid
        nfsMoneyDeposit.attempted[trialKey] = true
        emit(state, 'SEND_INTENT', string.format('%X', participant), amount, baseline)
        RIP=state.thunk
        debug_setContext(false)
      end)
      if not handled then
        emit(state, 'ERROR', problem)
        if state.phase ~= 'calling' then pcall(debug_removeBreakpoint, gate); state.finishRequested=true end
      end
      local resumed = pcall(debug_continueFromBreakpoint, co_run)
      if not resumed then return 0 end
      return 1
    end)
    state.breakpoints[#state.breakpoints+1]=gate
    if amount ~= nil then debug_setBreakpoint(receive, 1, bptExecute, bpmDebugRegister, function()
      local handled, problem = pcall(function()
        state.incoming=state.incoming+1
        emit(state, 'INCOMING_BALANCE', RDX & 0xFFFFFFFF, state.phase)
      end)
      if not handled then emit(state, 'ERROR', problem); state.finishRequested=true end
      local resumed = pcall(debug_continueFromBreakpoint, co_run)
      if not resumed then return 0 end
      return 1
    end)
    state.breakpoints[#state.breakpoints+1]=receive end
    if #(debug_getBreakpointList() or {}) ~= #state.breakpoints then error('Execution breakpoints were not all installed') end
    state.timer=createTimer(nil,false)
    state.timer.Interval=1000
    state.timer.OnTimer=function()
      if state.file then state.file:flush() end
      if tonumber((getProcessIDFromProcessName('NFS16.exe'))) ~= pid or getOpenedProcessID() ~= pid
        or getOpenedProcessHandle() ~= state.handle then
        state.phase='process_changed'; nfsMoneyDeposit.stop(); return
      end
      if state.phase == 'calling' then return end
      if state.finishRequested or getTickCount() >= state.deadline then nfsMoneyDeposit.stop() end
    end
    state.timer.Enabled=true
    emit(state,'ARMED',amount and string.format('Earn a little REP; current balance will be found and +%d sent once.', amount)
      or 'Earn a little REP; your current balance will be read without sending a deposit.')
  end)
  if not ok then nfsMoneyDeposit.stop(); error(failure) end
end

function nfsMoneyDeposit.start(amount, unexpected)
  if unexpected ~= nil then error('Use start(amount); the current balance is detected automatically') end
  begin(amount or 100)
end

function nfsMoneyDeposit.inspect()
  return begin(nil)
end
