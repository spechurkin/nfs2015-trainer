-- One bounded REP award to a named category or an even split across all five.
nfsRepAward = nfsRepAward or {}

local runtime = nfsTrainerRuntime
local sourceDir = (debug.getinfo(1, 'S').source:match('^@(.+[/\\])') or '')
local discovery = runtime and runtime.module('nfs_session') or dofile(sourceDir .. 'nfs_session.lua')
local root = runtime and runtime.logDirectory or (sourceDir .. '../../artifacts/')
local gate, receive, sender, debugVtable
local senderBuilder = runtime and runtime.module('rep_award_sender') or dofile(sourceDir .. 'rep_award_sender.lua')
local categoryResolver = runtime and runtime.module('rep_categories') or dofile(sourceDir .. 'rep_categories.lua')

local function emit(state, kind, ...)
  local fields = {kind, tostring(os.time())}
  for _, value in ipairs({...}) do fields[#fields+1] = tostring(value) end
  local line = table.concat(fields, '\t')
  if state.file ~= nil then state.file:write(line .. '\n') end
  print(line)
  if runtime and runtime.onEvent then pcall(runtime.onEvent,'rep',state,kind,...) end
end

local function scoreNodes(object)
  local sentinel = object + 0x180
  local pending = {readQword(object + 0x190)}
  local seen, rows = {}, {}
  while #pending > 0 do
    local address = table.remove(pending)
    if address ~= nil and address ~= 0 and address ~= sentinel and not seen[address] then
      seen[address] = true
      if #rows >= 64 then error('Unexpectedly large score map') end
      local key, balance = readQword(address + 0x20), readInteger(address + 0x28)
      if key == nil or balance == nil then error('Score map became unreadable') end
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
    awardName=base+0x21DAE30, clearName=base+0x21DAE00,
    keeperVtable=base+0x21CFCA8, keeperInterface=base+0x21CFD80,
    participantVtable=base+0x2144FA0, participantReferenceVtable=base+0x2144FC8}
  gate, receive, sender, debugVtable = base+0x42C9FE0, base+0x42C9FE3, base+0x45FDBA0, base+0x21DACB0
  checkBytes(gate, {0x48,0x89,0xE0,0x44,0x89,0x48,0x20,0x44,0x89,0x40,0x18})
  checkBytes(receive, {0x44,0x89,0x48,0x20})
  checkBytes(sender, {0x56,0x57,0x41,0x56,0x48,0x81,0xEC,0x40,0x03,0x00,0x00})
  checkBytes(base+0x383CDB0, {0x48,0x8B,0x81,0xA0,0x02,0x00,0x00,0x4C,0x8B,0x81,0xA8,0x02,0x00,0x00})
  checkBytes(base+0x4013780, {0x4C,0x8B,0x40,0x20,0x49,0x8B,0x88,0xD8,0x01,0x00,0x00})
  local instruction = base+0x40136C5
  checkBytes(instruction, {0x48,0x8B,0x05})
  local displacement = readInteger(instruction+3, true)
  if displacement == nil then error('Cannot resolve the client context slot') end
  profile.contextSlot = instruction+7+displacement
  if profile.contextSlot < base or profile.contextSlot+8 > base+size then error('Client context slot is outside the module') end
  if readString(profile.awardName,80) ~= 'ClientRepDebugMenuEntity::awardRepInvoker' then error('Unexpected REP invoker metadata') end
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
  local seed=discovery.seed(nfsRepAward,'participant') or discovery.seed(nfsMoneyDeposit,'participant')
  local matches=discovery.objectsFor('participant:' .. tostring(player),profile.participantVtable,function(participant)
    return readQword(participant+0x120)==profile.participantReferenceVtable and participantOwner(participant)==player
  end,seed)
  if #matches~=1 then error('Local participant is not uniquely available; enter the world and retry') end
  return matches[1]
end

local function participantRep(object, participant)
  local key, balance, count = participant, nil, 0
  for _, row in ipairs(scoreNodes(object)) do
    if row.key == key then balance=row.balance; count=count+1 end
  end
  if count == 0 then return nil end
  if count ~= 1 or balance < 0 or balance > 0x7FFFFFFF then error('Local participant REP is invalid') end
  return balance, key
end

local function overallKeeper(profile, participant)
  local matches=discovery.objectsFor('repKeepers',profile.keeperVtable,function(object)
    return readQword(object+0x48)==profile.keeperInterface
  end,discovery.seed(nfsRepAward,'keeper'))
  local found, count, categories=nil,0,{}
  for _,object in ipairs(matches) do
    local selector=readInteger(object+0x50)
    if readQword(object+0x48)==profile.keeperInterface and selector~=nil then
      selector=selector & 0x1FF
      if selector==58 or (selector>=63 and selector<=67) then
        local value=participantRep(object,participant)
        if value~=nil then
          if selector==58 then found=object;count=count+1
          else categories[selector]=value end
        end
      end
    end
  end
  if count~=1 then error('Overall REP keeper is not uniquely available') end
  return found,categories
end

local function targetMatches(object, participant)
  local bound, token=readQword(object+0x1A8),readQword(participant+0x190)
  return bound~=nil and bound~=0 and token~=nil and token~=0 and (bound & ~1)==(token & ~1)
end

function nfsRepAward.stop()
  local state = nfsRepAward.state
  if state == nil or state.stopped then return end
  local openedHere = getOpenedProcessID() == state.pid
  local sameTarget = openedHere and tonumber((getProcessIDFromProcessName('NFS16.exe'))) == state.pid
    and (state.handle == nil or getOpenedProcessHandle() == state.handle)
  if state.phase == 'calling' and sameTarget then
    print('REP award is in progress; keep the debugger until return.')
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
      if not freed then print('Could not free REP scratch allocation') end
    else
      -- The old allocation belongs to the old process; never free its address in a new target.
      unregisterSymbol('nfsRepAwardControl')
      unregisterSymbol('nfsRepAwardThunk')
    end
  end
  if state.attachedHere and openedHere then pcall(detachIfPossible) end
end

local function begin(amount, dryRun, target, category)
  local selection=categoryResolver.normalize(category)
  if amount ~= nil and (type(amount) ~= 'number' or amount % 1 ~= 0 or amount < 1 or amount > 10000000) then
    error('REP award must be an integer between 1 and 10000000')
  end
  local pid = tonumber((getProcessIDFromProcessName('NFS16.exe')))
  if pid == nil or pid == 0 then error('NFS16.exe is not running') end
  if nfsRepAward.state ~= nil and not nfsRepAward.state.stopped then
    if nfsRepAward.state.pid ~= pid or nfsRepAward.state.phase == 'returned'
      or nfsRepAward.state.phase == 'inspected' then nfsRepAward.stop()
    else error('REP award is already active') end
  end
  if getOpenedProcessID() ~= pid then openProcess(pid) end
  if getOpenedProcessID() ~= pid then error('CE could not open NFS16.exe PID ' .. tostring(pid)) end
  nfsRepAward.attempted = nfsRepAward.attempted or {}
  if nfsMoneyDeposit ~= nil then
    nfsMoneyDeposit.stop()
    if nfsMoneyDeposit.state and not nfsMoneyDeposit.state.stopped then error('Money call is still active') end
  end
  local profile = resolveProfile()
  discovery.attach(profile.base,readQword(profile.contextSlot))
  local indices=categoryResolver.discover(profile.base,profile.size)
  local player = localPlayer(profile)
  if amount ~= nil then
    if nfsMoneyTrace ~= nil then nfsMoneyTrace.stop() end
    if nfsMoneyFlow ~= nil then nfsMoneyFlow.stop() end
    if debug_isDebugging() and debug_getCurrentDebuggerInterface() ~= 2 then error('Another debugger is active') end
    if #(debug_getBreakpointList() or {}) ~= 0 then error('Remove existing breakpoints first') end
  end

  print('Locating the live REP debug object...')
  local candidates=discovery.objectsFor('repDebug',debugVtable,function(address)
    return readQword(address + 0x190) == address + 0x48
      and readQword(address + 0x1A0) == profile.awardName
      and readQword(address + 0x188) == profile.clearName
  end,discovery.seed(nfsRepAward,'object'))
  if #candidates ~= 1 then error('Expected exactly one live REP debug object') end
  local object = candidates[1]
  print('Locating your local participant...')
  local participant = ownParticipant(profile, player)
  if not targetMatches(object,participant) then
    error('REP debug object is not bound to your participant')
  end
  local keeper,categories=overallKeeper(profile,participant)
  local baseline, key = participantRep(keeper, participant)
  if baseline == nil then error('Your REP has not arrived yet; enter the world and retry') end
  local path = root .. string.format('rep-award-auto-%d-%d-%d.tsv', pid, os.time(), getTickCount())
  local existing = io.open(path, 'r')
  if existing ~= nil then existing:close(); error('Trial log already exists for this PID; inspect it before any repeat') end
  local file, message = io.open(path, 'w')
  if file == nil then error(message) end
  local state = {pid=pid, handle=getOpenedProcessHandle(), object=object, localPlayer=player, profile=profile, file=file,
    baseline=baseline, selfKey=key, participant=participant, keeper=keeper, dryRun=dryRun, target=target,
    category=selection,indices=indices,
    phase='arming', incoming=0, breakpoints={}, stopped=false, attachedHere=amount ~= nil and not debug_isDebugging(),
    deadline=getTickCount()+180000}
  nfsRepAward.state = state
  emit(state, 'START', pid, 'AUTO_REP', string.format('%X', object), dryRun and 'DRY_RUN_NO_SEND' or
    (target and 'RESTORE_TARGET=' .. tostring(target) or (amount and '+' .. tostring(amount) or 'READ_ONLY')))
  emit(state, 'REP_FOUND', baseline, string.format('%X', participant))
  emit(state,'CATEGORY_INDEX_SOURCE','NativeKeeperBindingsAndAwardSwitch')
  for _,name in ipairs(categoryResolver.names()) do emit(state,'CATEGORY_INDEX',name,indices[name]) end
  emit(state,'CATEGORY_SELECTED',selection)
  for selector=63,67 do
    if categories[selector]~=nil then emit(state,'CATEGORY_REP',selector,categories[selector]) end
  end
  if amount == nil then
    state.phase='inspected'; nfsRepAward.stop(); return baseline
  end

  local lines = {
    '[ENABLE]', string.format('alloc(nfsRepAwardThunk,4096,%X)', gate),
    'label(nfsRepAwardControl)', 'label(repMissingContext)', 'label(repWrongRealm)', 'label(repRestore)', 'label(repWireFailed)',
    'registersymbol(nfsRepAwardThunk)', 'registersymbol(nfsRepAwardControl)',
    'nfsRepAwardThunk:', 'pushfq',
  }
  local senderLabels,senderBody=senderBuilder(profile.base)
  for _,line in ipairs(senderLabels) do table.insert(lines,2,line) end
  local registers = {'rax','rcx','rdx','rbx','rbp','rsi','rdi','r8','r9','r10','r11','r12','r13','r14','r15'}
  for _, name in ipairs(registers) do lines[#lines+1] = 'push ' .. name end
  lines[#lines+1] = 'sub rsp,428'
  -- FXSAVE64 [rsp+20], with a 16-byte-aligned buffer beyond Win64 shadow space.
  lines[#lines+1] = 'db 48 0F AE 44 24 20'
  for index=0,15 do lines[#lines+1] = string.format('vmovdqu [rsp+%X],ymm%d', 0x220+index*32, index) end
  local body = {
    'mov dword ptr [nfsRepAwardControl],1', string.format('call %X', profile.contextGetter), 'test rax,rax', 'jz repMissingContext',
    'mov eax,[rax]', 'mov [nfsRepAwardControl+4],eax', 'cmp eax,0', 'jne repWrongRealm',
  }
  for category=0,4 do
    local skip=string.format('repSkipCategory%d',category)
    table.insert(lines,2,'label(' .. skip .. ')')
    for _,line in ipairs({string.format('cmp dword ptr [nfsRepAwardControl+%X],0',0x40+category*4),'je ' .. skip,
      'mov rcx,[nfsRepAwardControl+10]',string.format('mov edx,%X',category),
      string.format('mov r8d,[nfsRepAwardControl+%X]',0x40+category*4),
      'call repRpcSend','cmp dword ptr [nfsRepAwardControl+18],0','jne repWireFailed',skip .. ':'}) do body[#body+1]=line end
  end
  for _,line in ipairs({
    'mov dword ptr [nfsRepAwardControl],2', 'jmp repRestore',
    'repWireFailed:', 'mov dword ptr [nfsRepAwardControl],5', 'jmp repRestore',
    'repMissingContext:', 'mov dword ptr [nfsRepAwardControl],3', 'jmp repRestore',
    'repWrongRealm:', 'mov dword ptr [nfsRepAwardControl],4', 'repRestore:',
    'db 48 0F AE 4C 24 20',
  }) do body[#body+1]=line end
  for _, line in ipairs(body) do lines[#lines+1] = line end
  for index=0,15 do lines[#lines+1] = string.format('vmovdqu ymm%d,[rsp+%X]', index, 0x220+index*32) end
  lines[#lines+1] = 'add rsp,428'
  for index=#registers,1,-1 do lines[#lines+1] = 'pop ' .. registers[index] end
  for _,line in ipairs({'popfq',string.format('jmp %X',gate)}) do lines[#lines+1]=line end
  for _,line in ipairs(senderBody) do lines[#lines+1]=line end
  for _, line in ipairs({'align 10 CC','nfsRepAwardControl:',
    'dd 0','dd 0','dq 0',string.format('dq %X', object+0x190),
    'dd 0',dryRun and 'dd 1' or 'dd 0','dd 0','dd 0','dd 0','dd 0','dq 0','dq 0',
    'dd 0 0 0 0 0','align 10 CC','dq 0 0 0 0 0',
    '[DISABLE]','unregistersymbol(nfsRepAwardControl)','unregistersymbol(nfsRepAwardThunk)',
    'dealloc(nfsRepAwardThunk)'}) do lines[#lines+1]=line end
  if amount ~= nil then state.assembly = table.concat(lines, '\n') end
  local ok, failure = pcall(function()
    if amount ~= nil then
      local assembled, info = autoAssemble(state.assembly)
      if not assembled then error('Could not assemble REP trampoline: ' .. tostring(info)) end
      state.disableInfo = info
      state.thunk = getAddress('nfsRepAwardThunk')
      state.control = getAddress('nfsRepAwardControl')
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
            local count=readInteger(state.control+0x20) or 0
            for index=0,math.min(count,5)-1 do
              local wireIndex=readInteger(state.control+0x60+index*8)
              local wireName='Unknown'
              for _,name in ipairs(categoryResolver.names()) do if indices[name]==wireIndex then wireName=name end end
              emit(state,dryRun and 'WIRE_CHECK_NO_SEND' or 'WIRE_SENT',1,32,
                wireIndex,readInteger(state.control+0x64+index*8),wireName)
            end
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
        if participantOwner(participant) ~= currentPlayer or participant~=state.participant or RCX~=state.keeper then return end
        if not targetMatches(object,participant) then error('REP target changed') end
        local referenceVtable = readQword(participant+0x120)
        if referenceVtable == nil or referenceVtable < profile.base or referenceVtable >= profile.base+profile.size then
          error('Participant reference interface is not valid')
        end
        if RSP % 16 ~= 8 then error('Unexpected Win64 stack alignment') end
        local baseline, selfKey = R8 & 0xFFFFFFFF, participant
        if baseline>0x7FFFFFFF then error('Incoming REP is outside the supported range') end
        state.baseline, state.selfKey = baseline, selfKey
        emit(state, 'REP_FOUND', baseline, string.format('%X', participant))
        if amount == nil then
          state.phase='inspected'
          pcall(debug_removeBreakpoint, gate)
          state.finishRequested=true
          return
        end
        local delta=target and target-baseline or amount
        if delta < 1 or delta>10000000 or baseline+delta > 0x7FFFFFFF then error('REP target/delta is outside the supported range') end
        local trialKey = string.format('%d-%d-%d-%s', pid, baseline, delta, selection)
        if not dryRun and nfsRepAward.attempted[trialKey] then error('This REP award was already attempted; wait for the total to update') end
        local shares=categoryResolver.plan(delta,selection,indices)
        for index=0,4 do
          if not writeInteger(state.control+0x40+index*4,shares[index+1]) then error('Cannot set scratch category share') end
        end
        if not writeQword(state.control+8, participant) then error('Cannot set scratch participant argument') end
        state.savedRsp, state.savedRcx, state.participant = RSP, RCX, participant
        state.phase='calling'
        nfsRepAward.sentPid = pid
        if not dryRun then nfsRepAward.attempted[trialKey] = true end
        emit(state, dryRun and 'VERIFY_INTENT_NO_SEND' or 'SEND_INTENT', string.format('%X', participant), delta, baseline)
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
        if RCX~=state.keeper or RDX~=state.participant then return end
        state.incoming=state.incoming+1
        emit(state, 'INCOMING_REP', R8 & 0xFFFFFFFF, R9 & 0xFFFFFFFF, state.phase)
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
        state.phase='process_changed'; nfsRepAward.stop(); return
      end
      if state.phase == 'calling' then return end
      if state.finishRequested or getTickCount() >= state.deadline then nfsRepAward.stop() end
    end
    state.timer.Enabled=true
    emit(state,'ARMED',dryRun and 'Earn a little REP; serializer verification only, transport disabled.' or
      (target and string.format('Earn a little REP; restore target %d, delta split across five categories.',target) or
        (selection=='All' and string.format('Earn a little REP; +%d will be split across five categories.',amount) or
          string.format('Earn a little REP; +%d will be requested for %s only.',amount,selection))))
  end)
  if not ok then nfsRepAward.stop(); error(failure) end
end

function nfsRepAward.start(amount, category, unexpected)
  if unexpected ~= nil then error('Use start(amount, category); your current REP is detected automatically') end
  begin(amount or 100,false,nil,category)
end

function nfsRepAward.inspect()
  return begin(nil)
end

function nfsRepAward.verify(amount,category)
  return begin(amount or 100,true,nil,category)
end

function nfsRepAward.categories()
  local pid=tonumber((getProcessIDFromProcessName('NFS16.exe')))
  if not pid or pid==0 then error('NFS16.exe is not running') end
  if getOpenedProcessID()~=pid then openProcess(pid) end
  if getOpenedProcessID()~=pid then error('CE could not open the current game process') end
  local base,size=getAddressSafe('NFS16.exe'),getModuleSize('NFS16.exe')
  if not base or not size then error('Cannot resolve the game module') end
  local indices=categoryResolver.discover(base,size)
  print('CATEGORY_INDEX_SOURCE','NativeKeeperBindingsAndAwardSwitch')
  for _,name in ipairs(categoryResolver.names()) do print('CATEGORY_INDEX',name,indices[name]) end
  return indices
end

function nfsRepAward.restore(total)
  if type(total)~='number' or total%1~=0 or total<1 or total>10000000 then error('Invalid REP restore target') end
  return begin(total,false,total)
end


