-- CE can return no values for a missing process; parenthesized lookups force one nil.
local runtime = assert(nfsTrainerRuntime)
local ui = {events={}, logLines={}, executing=false, operation=nil, mode='money_rep'}
ui.version=runtime.version
nfsTrainer = ui

local function number(value)
  local text=tostring(math.floor(value))
  local reversed=text:reverse():gsub('(%d%d%d)','%1,'):reverse()
  return reversed:gsub('^,','')
end

local function amount(text,maximum)
  local cleaned=tostring(text):gsub('[,%s]','')
  if not cleaned:match('^%d+$') then error('Enter a whole number, such as 100000.') end
  local value=tonumber(cleaned)
  if not value or value<1 or value>maximum then
    error('Amount must be between 1 and ' .. number(maximum) .. '.')
  end
  return value
end

local form=createForm(false)
ui.form=form
form.Caption='NFS 2015 | Money, REP & Drift Trainer'
form.ClientWidth=660;form.ClientHeight=646
form.Position='poScreenCenter'
form.Font.Name='Segoe UI';form.Font.Size=10
form.Constraints.MinWidth=form.Width;form.Constraints.MinHeight=form.Height

local function label(parent,caption,x,y,width)
  local control=createLabel(parent)
  control.Caption=caption;control.Left=x;control.Top=y
  control.AutoSize=false;control.Width=width;control.Height=24
  return control
end
local function button(parent,caption,x,y,width,tab)
  local control=createButton(parent)
  control.Caption=caption;control.Left=x;control.Top=y
  control.Width=width;control.Height=34;control.TabOrder=tab
  return control
end
local function edit(parent,text,x,y,width,tab)
  local control=createEdit(parent)
  control.Text=text;control.Left=x;control.Top=y
  control.Width=width;control.Height=28;control.TabOrder=tab
  return control
end
local function group(caption,x,y,width,height,tab)
  local control=createGroupBox(form)
  control.Caption=caption;control.Left=x;control.Top=y
  control.Width=width;control.Height=height;control.TabOrder=tab
  control.Anchors='[akTop,akLeft,akRight]'
  return control
end

ui.process=label(form,'Game: not checked',20,16,284)
ui.modeMoneyRep=button(form,'&1. Money && REP',312,12,156,0)
ui.modeMoneyRep.Height=30;ui.modeMoneyRep.Anchors='[akTop,akRight]'
ui.modeDrift=button(form,'&2. Drift Multiplier',476,12,160,1)
ui.modeDrift.Height=30;ui.modeDrift.Anchors='[akTop,akRight]'

ui.moneyValue=label(form,'Money: not read',20,60,208)
ui.repValue=label(form,'REP: not read',232,60,210)
ui.read=button(form,'&Read current values',452,52,184,2)
ui.read.Anchors='[akTop,akRight]'

local money=group('Money',20,98,616,111,3)
local moneyLabel=label(money,'Amount to add',16,25,150)
ui.moneyAmount=edit(money,'100000',16,53,230,0)
moneyLabel.FocusControl=ui.moneyAmount
ui.moneyAmount.Hint='Whole number from 1 to 1,000,000';ui.moneyAmount.ShowHint=true
ui.addMoney=button(money,'Add &money',430,49,168,1)
ui.addMoney.Anchors='[akTop,akRight]'
label(money,'1 to 1,000,000',264,57,160)

local rep=group('REP',20,221,616,145,4)
local categoryLabel=label(rep,'Category',16,25,220)
ui.category=createComboBox(rep)
ui.category.Left=16;ui.category.Top=52;ui.category.Width=230
ui.category.Style='csDropDownList';ui.category.TabOrder=0
ui.categoryNames={'All','Speed','Style','Build','Crew','Outlaw'}
for _,name in ipairs(ui.categoryNames) do ui.category.Items.add(name) end
ui.category.ItemIndex=0
categoryLabel.FocusControl=ui.category
local repLabel=label(rep,'Amount to add',264,25,150)
ui.repAmount=edit(rep,'100000',264,52,150,1)
repLabel.FocusControl=ui.repAmount
ui.repAmount.Hint='Whole number from 1 to 10,000,000';ui.repAmount.ShowHint=true
ui.addRep=button(rep,'Add &REP',430,49,168,2)
ui.addRep.Anchors='[akTop,akRight]'
ui.categoryHelp=label(rep,'All divides the amount across the five categories.',16,96,580)
ui.categoryHelp.Anchors='[akTop,akLeft,akRight]'

local drift=group('Drift Multiplier (Races)',20,54,616,312,5)
ui.driftGroup=drift
local driftMultLabel=label(drift,'Drift score multiplier',16,26,200)
ui.driftMultiplier=edit(drift,'3.0',16,54,140,0)
driftMultLabel.FocusControl=ui.driftMultiplier
ui.driftMultiplier.Hint='Number from 1.0 to 100.0 (e.g. 2, 3.5, 5)';ui.driftMultiplier.ShowHint=true
ui.driftPreset2=button(drift,'2x',168,51,48,1)
ui.driftPreset3=button(drift,'3x',222,51,48,2)
ui.driftPreset5=button(drift,'5x',276,51,48,3)
ui.driftPreset10=button(drift,'10x',330,51,54,4)
ui.driftEnable=button(drift,'&Enable / apply',400,51,198,5)
ui.driftEnable.Anchors='[akTop,akRight]'
ui.driftDisable=button(drift,'&Disable',400,95,198,6)
ui.driftDisable.Anchors='[akTop,akRight]'
label(drift,'Range: 1.0 to 100.0 (decimals allowed, e.g. 2.5)',16,96,368)
ui.driftState=label(drift,'Drift multiplier: inactive',16,144,580)
ui.driftState.Anchors='[akTop,akLeft,akRight]'
ui.driftTelemetry=label(drift,'Live telemetry: enable before or during a drift race.',16,174,580)
ui.driftTelemetry.Anchors='[akTop,akLeft,akRight]'
local driftNote=label(drift,'Multiplies drift points in drift races (Drift Contest, Trial, Train, Gymkhana, Touge) by scaling outgoing network velocity while drifting (angle >= 9 deg). Local car physics stay unchanged; no restart needed. Disable outside drift events.',16,214,580)
driftNote.Anchors='[akTop,akLeft,akRight]';driftNote.WordWrap=true;driftNote.Height=84

ui.status=label(form,'First use: read at the main menu, then enter the world and read again.',20,378,616)
ui.status.Anchors='[akTop,akLeft,akRight]';ui.status.WordWrap=true;ui.status.Height=42
ui.mode1Hint=label(form,'After starting an award, earn a little REP by driving.',20,422,616)
ui.mode2Hint=label(form,'Enable before or during a drift race. Disable to restore original game bytes.',20,422,616)
ui.log=createMemo(form)
ui.log.Left=20;ui.log.Top=456;ui.log.Width=616;ui.log.Height=120
ui.log.ReadOnly=true;ui.log.ScrollBars='ssVertical';ui.log.WordWrap=false
ui.log.TabOrder=6;ui.log.Anchors='[akTop,akLeft,akRight,akBottom]'
ui.stopButton=button(form,'&Stop / cancel',20,590,154,7)
ui.copy=button(form,'&Copy log',186,590,130,8)
ui.close=button(form,'&Close',506,590,130,9)
for _,control in ipairs({ui.stopButton,ui.copy,ui.close}) do control.Anchors='[akLeft,akBottom]' end
ui.close.Anchors='[akRight,akBottom]';ui.close.Cancel=true

local function log(text)
  ui.logLines[#ui.logLines+1]=os.date('%H:%M:%S') .. '  ' .. text
  if #ui.logLines>250 then table.remove(ui.logLines,1) end
  ui.logDirty=true
end
local function engines()
  return {nfsMoneyDeposit,nfsRepAward}
end
local function calling()
  for _,engine in ipairs(engines()) do
    local state=engine.state
    if state and not state.stopped and state.phase=='calling' then return true end
  end
  return false
end
local function driftActive()
  return nfsDriftMultiplier and nfsDriftMultiplier.state and nfsDriftMultiplier.state.installed and true or false
end
local function active()
  local capture=nfsProgressSession and nfsProgressSession.capture
  if capture and capture.installed then return true end
  if driftActive() then return true end
  for _,engine in ipairs(engines()) do
    if engine.state and not engine.state.stopped then return true end
  end
  return false
end
local function refreshModeButtons()
  ui.modeMoneyRep.Caption=ui.mode=='money_rep' and '[1. Money && REP]' or '&1. Money && REP'
  local driftSuffix=driftActive() and ' (ON)' or ''
  ui.modeDrift.Caption=(ui.mode=='drift' and '[2. Drift Multiplier' .. driftSuffix .. ']' or '&2. Drift Multiplier' .. driftSuffix)
end
function ui.setMode(mode)
  ui.mode=mode=='drift' and 'drift' or 'money_rep'
  local showMoneyRep=ui.mode=='money_rep'
  for _,control in ipairs({ui.read,ui.moneyValue,ui.repValue,money,rep,ui.mode1Hint}) do control.Visible=showMoneyRep end
  for _,control in ipairs({drift,ui.mode2Hint}) do control.Visible=not showMoneyRep end
  refreshModeButtons()
end
local function controls()
  local busy=ui.executing or ui.operation~=nil
  for _,control in ipairs({ui.read,ui.addMoney,ui.addRep,ui.moneyAmount,ui.repAmount,ui.category}) do control.Enabled=not busy end
  for _,control in ipairs({ui.driftMultiplier,ui.driftPreset2,ui.driftPreset3,ui.driftPreset5,ui.driftPreset10,ui.driftEnable}) do
    control.Enabled=not ui.executing
  end
  ui.driftDisable.Enabled=(not ui.executing) and driftActive()
  ui.stopButton.Enabled=ui.executing or ui.operation~=nil or active()
  refreshModeButtons()
end
local function stopEngines()
  if calling() then return false end
  for _,engine in ipairs(engines()) do engine.stop() end
  return true
end
function ui.stop()
  if ui.executing then
    runtime.cancelRequested=true
    ui.status.Caption='Cancelling discovery...'
    return false
  end
  if not stopEngines() then ui.status.Caption='Finishing the current request. Wait for it to return.';return false end
  runtime.module('nfs_session').stopCapture()
  if nfsDriftMultiplier and nfsDriftMultiplier.stop then
    local ok,problem=pcall(nfsDriftMultiplier.stop)
    if not ok then
      ui.status.Caption='Error: ' .. tostring(problem):gsub('^.-:%d+: ','')
      log(ui.status.Caption)
      controls()
      return false
    end
  end
  ui.driftState.Caption='Drift multiplier: inactive'
  ui.driftTelemetry.Caption='Live telemetry: enable before or during a drift race.'
  ui.operation=nil
  ui.status.Caption='Stopped. No further request is armed.'
  controls()
  return true
end

local jobs=createTimer(form,false)
jobs.Interval=50
local function schedule(message,prepare,complete)
  if ui.executing or ui.operation then return end
  ui.executing=true;ui.status.Caption=message;controls()
  runtime.cancelRequested=false
  ui.job={prepare=prepare,complete=complete,startedAt=getTickCount()};ui.workerResult=nil
  jobs.Enabled=true
end
jobs.OnTimer=function()
  local job=ui.job
  if not job then jobs.Enabled=false;return end
  if not job.started then
    job.started=true
    local ok,problem=pcall(function()
      if not stopEngines() then error('Wait for the current request to return.') end
      local warm=true
      for _,engine in ipairs(engines()) do
        if not engine.state or engine.state.pid~=getOpenedProcessID() or engine.state.handle~=getOpenedProcessHandle() then warm=false end
      end
      if not warm then runtime.module('nfs_session').startCapture() end
      job.pid=tonumber((getProcessIDFromProcessName('NFS16.exe')));job.handle=getOpenedProcessHandle()
      runtime.preparing=true
      createThread(function()
        local result=table.pack(pcall(job.prepare))
        runtime.preparing=false
        ui.workerResult=result
      end)
    end)
    if not ok then ui.workerResult={false,problem,n=2} end
    return
  end
  if not ui.workerResult then return end
  jobs.Enabled=false
  local result=ui.workerResult;ui.workerResult=nil;ui.job=nil
  local ok,problem=result[1],result[2]
  if runtime.cancelRequested then ok=false;problem='Discovery cancelled.'
  elseif ok then
    ok,problem=pcall(function()
      if job.pid~=tonumber((getProcessIDFromProcessName('NFS16.exe'))) or job.handle~=getOpenedProcessHandle() then
        error('Game process changed during discovery. Read current values again.')
      end
      runtime.module('nfs_session').stopCapture()
      job.complete(table.unpack(result,2,result.n))
    end)
  end
  ui.executing=false
  if not ok then
    if not calling() then stopEngines();ui.operation=nil end
    if runtime.cancelRequested then runtime.module('nfs_session').stopCapture() end
    local text=tostring(problem):gsub('^.-:%d+: ','')
    ui.status.Caption='Error: ' .. text
    local capture=nfsProgressSession and nfsProgressSession.capture
    if text:find('Pointer capture is ready',1,true) or
      (capture and capture.installed and (text:find('Local player',1,true) or text:find('Local participant',1,true))) then
      ui.status.Caption='Capture ready. Load the world, then read current values again.'
    end
    log(ui.status.Caption)
  end
  runtime.cancelRequested=false
  log(string.format('Operation finished in %.2f s.',(getTickCount()-(job.startedAt or getTickCount()))/1000))
  controls()
end

runtime.onEvent=function(kind,state,event,...)
  if #ui.events>=1000 then table.remove(ui.events,1) end
  ui.events[#ui.events+1]={kind=kind,state=state,event=event,values={...},baseline=state.baseline}
end
local function drain()
  local pending=ui.events;ui.events={}
  for _,entry in ipairs(pending) do
    local fields={entry.kind:upper(),entry.event}
    for _,value in ipairs(entry.values) do fields[#fields+1]=tostring(value) end
    log(table.concat(fields,'  '))
    local event,values=entry.event,entry.values
    if event=='BALANCE_FOUND' or event=='INCOMING_BALANCE' then ui.moneyValue.Caption='Money: ' .. number(values[1]) end
    if event=='REP_FOUND' or event=='INCOMING_REP' then ui.repValue.Caption='REP: ' .. number(values[1]) end
    local operation=ui.operation
    if operation and operation.kind==entry.kind and (not operation.state or operation.state==entry.state) then
      operation.state=entry.state
      if event=='ARMED' then ui.status.Caption='Waiting for normal REP. Drive a little to trigger the request.' end
      if event=='SEND_INTENT' then operation.expected=entry.baseline+operation.amount;ui.status.Caption='Sending the award request...' end
      if event=='RETURN' then
        if values[1]==2 then ui.status.Caption='Request returned. Waiting for the game update...'
        else ui.status.Caption='Request did not complete (status ' .. tostring(values[1]) .. ').';operation.failed=true end
      end
      if event=='ERROR' then ui.status.Caption='Error: ' .. tostring(values[1]);operation.failed=true end
      if (event=='INCOMING_BALANCE' or event=='INCOMING_REP') and operation.expected and values[1]>=operation.expected then
        ui.status.Caption=entry.kind=='money' and 'Money update received.' or ('REP update received for ' .. operation.category .. '.')
        operation.complete=true
      end
      if event=='END' then
        if entry.state.phase=='process_changed' then ui.status.Caption='Game process changed. Read current values again.'
        elseif not operation.complete and not operation.failed then ui.status.Caption='Observation ended. Read current values to check the result.' end
        ui.operation=nil
      end
    end
  end
  local operation=ui.operation
  if operation and (operation.complete or operation.failed) and not calling() then
    stopEngines();ui.operation=nil
  end
end

local timer=createTimer(form,false)
timer.Interval=250
timer.OnTimer=function()
  drain()
  local now=getTickCount()
  local pid=ui.lastPid
  if not ui.nextProcessCheck or now>=ui.nextProcessCheck then
    pid=tonumber((getProcessIDFromProcessName('NFS16.exe')));ui.nextProcessCheck=now+1000
  end
  ui.process.Caption=pid and pid~=0 and ('Game: NFS16.exe (PID ' .. tostring(pid) .. ')') or 'Game: not running'
  if ui.lastPid and pid~=ui.lastPid then
    ui.moneyValue.Caption='Money: not read';ui.repValue.Caption='REP: not read'
  end
  ui.lastPid=pid
  if nfsDriftMultiplier and nfsDriftMultiplier.status then
    local info=nfsDriftMultiplier.status()
    if info.active then
      ui.driftState.Caption=string.format('Drift multiplier: ACTIVE (%.2fx)',info.multiplier or 1.0)
      local tag=info.drifting and 'DRIFTING' or 'driving'
      ui.driftTelemetry.Caption=string.format('Live: %s | angle %.1f deg | speed %.0f km/h | scaled %d / %d ticks',
        tag,info.angleDeg or 0,info.speedKmh or 0,info.ticksScaled or 0,info.ticksTotal or 0)
    else
      ui.driftState.Caption='Drift multiplier: inactive'
      if info.processChanged then
        ui.driftTelemetry.Caption='Game process changed. Enable again when ready.'
        log('DRIFT  PROCESS_CHANGED')
      end
    end
  end
  if ui.logDirty then ui.log.Lines.Text=table.concat(ui.logLines,'\r\n');ui.logDirty=false end
  controls()
end

ui.read.OnClick=function()
  schedule('Reading current money and REP...',function()
    local money=nfsMoneyDeposit.inspect()
    local rep=nfsRepAward.inspect()
    return money,rep
  end,function(money,rep)
    ui.moneyValue.Caption='Money: ' .. number(money);ui.repValue.Caption='REP: ' .. number(rep)
    ui.status.Caption='Current values read. Choose an amount and category.'
  end)
end
ui.addMoney.OnClick=function()
  if ui.executing or ui.operation then return end
  local ok,value=pcall(amount,ui.moneyAmount.Text,1000000)
  if not ok then ui.status.Caption='Error: ' .. tostring(value);log(ui.status.Caption);return end
  schedule('Locating your current balance...',function()
    nfsMoneyDeposit.inspect()
  end,function()
    ui.operation={kind='money',amount=value}
    nfsMoneyDeposit.start(value)
  end)
end
ui.addRep.OnClick=function()
  if ui.executing or ui.operation then return end
  local ok,value=pcall(amount,ui.repAmount.Text,10000000)
  local category=ui.categoryNames[ui.category.ItemIndex+1]
  if not ok or not category then ui.status.Caption='Error: ' .. tostring(ok and 'Choose a REP category.' or value);log(ui.status.Caption);return end
  schedule('Locating REP and category bindings...',function()
    nfsRepAward.inspect()
  end,function()
    ui.operation={kind='rep',amount=value,category=category}
    nfsRepAward.start(value,category)
  end)
end
ui.category.OnChange=function()
  local name=ui.categoryNames[ui.category.ItemIndex+1]
  ui.categoryHelp.Caption=name=='All' and 'All divides the amount across the five categories.' or
    ('The entire amount will be added to ' .. (name or 'the selected category') .. '.')
end
ui.modeMoneyRep.OnClick=function() ui.setMode('money_rep') end
ui.modeDrift.OnClick=function() ui.setMode('drift') end
local function applyDrift(text)
  if ui.executing then return end
  local ok,result=pcall(nfsDriftMultiplier.start,text)
  if not ok then
    ui.status.Caption='Error: ' .. tostring(result):gsub('^.-:%d+: ','')
    log(ui.status.Caption)
    controls()
    return
  end
  ui.driftMultiplier.Text=string.format('%.2f',result):gsub('%.00$',''):gsub('(%.%d)0$','%1')
  ui.driftState.Caption=string.format('Drift multiplier: ACTIVE (%.2fx)',result)
  ui.status.Caption=string.format('Drift multiplier active (%.2fx). Drift in a race to multiply points.',result)
  controls()
end
ui.driftEnable.OnClick=function() applyDrift(ui.driftMultiplier.Text) end
ui.driftPreset2.OnClick=function() ui.driftMultiplier.Text='2'; if driftActive() then applyDrift('2') end end
ui.driftPreset3.OnClick=function() ui.driftMultiplier.Text='3'; if driftActive() then applyDrift('3') end end
ui.driftPreset5.OnClick=function() ui.driftMultiplier.Text='5'; if driftActive() then applyDrift('5') end end
ui.driftPreset10.OnClick=function() ui.driftMultiplier.Text='10'; if driftActive() then applyDrift('10') end end
ui.driftDisable.OnClick=function()
  if ui.executing then return end
  local ok,problem=pcall(nfsDriftMultiplier.stop)
  if not ok then
    ui.status.Caption='Error: ' .. tostring(problem):gsub('^.-:%d+: ','')
    log(ui.status.Caption)
    controls()
    return
  end
  ui.driftState.Caption='Drift multiplier: inactive'
  ui.driftTelemetry.Caption='Live telemetry: enable before or during a drift race.'
  ui.status.Caption='Drift multiplier disabled. Original vehicle code restored.'
  controls()
end
ui.stopButton.OnClick=ui.stop
ui.copy.OnClick=function() writeToClipboard(table.concat(ui.logLines,'\r\n')) end
function ui.hide()
  if not ui.stop() then return false end
  timer.Enabled=false;form.hide();return true
end
form.OnClose=function() return ui.hide() and caHide or caNone end
ui.close.OnClick=function() form.close() end
function ui.show()
  timer.Enabled=true;ui.setMode(ui.mode);controls();form.show();form.bringToFront()
end
ui.timer=timer;ui.jobs=jobs
log('First use: read at the main menu before entering the world, then read again in the world.')
ui.show()
