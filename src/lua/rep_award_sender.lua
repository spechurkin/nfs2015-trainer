-- Verified method-0 two-u32 sender copied into scratch memory with method changed to 1.
-- Original game instructions are checked but never patched.
local instructions = {
  {0x45FDBA0, '56', 'push rsi'},
  {0x45FDBA1, '57', 'push rdi'},
  {0x45FDBA2, '41 56', 'push r14'},
  {0x45FDBA4, '48 81 ec 40 03 00 00', 'sub rsp, 0x340'},
  {0x45FDBAB, '48 c7 44 24 30 fe ff ff ff', 'mov qword ptr [rsp + 0x30], -2'},
  {0x45FDBB4, '48 89 9c 24 78 03 00 00', 'mov qword ptr [rsp + 0x378], rbx'},
  {0x45FDBBC, '48 8b 05 0d bf 26 fe', 'mov rax, qword ptr [%X]', 0x2869AD0},
  {0x45FDBC3, '48 31 e0', 'xor rax, rsp'},
  {0x45FDBC6, '48 89 84 24 30 03 00 00', 'mov qword ptr [rsp + 0x330], rax'},
  {0x45FDBCE, '44 89 c7', 'mov edi, r8d'},
  {0x45FDBD1, '89 d3', 'mov ebx, edx'},
  {0x45FDBD3, '49 89 ce', 'mov r14, rcx'},
  {0x45FDBD6, 'e8 65 c2 15 ff', 'call %X', 0x3759E40},
  {0x45FDBDB, '48 85 c0', 'test rax, rax'},
  {0x45FDBDE, '74 04', 'je repRpcSend_45FDBE4'},
  {0x45FDBE0, '48 83 c0 f8', 'add rax, -8'},
  {0x45FDBE4, '83 78 08 00', 'cmp dword ptr [rax + 8], 0'},
  {0x45FDBE8, '74 1f', 'je repRpcSend_45FDC09'},
  {0x45FDBEA, '49 8b 0e', 'mov rcx, qword ptr [r14]'},
  {0x45FDBED, '48 8b 01', 'mov rax, qword ptr [rcx]'},
  {0x45FDBF0, 'ff 50 18', 'call qword ptr [rax + 0x18]'},
  {0x45FDBF3, '85 c0', 'test eax, eax'},
  {0x45FDBF5, '75 12', 'jne repRpcSend_45FDC09'},
  {0x45FDBF7, '41 38 46 0a', 'cmp byte ptr [r14 + 0xa], al'},
  {0x45FDBFB, '74 06', 'je repRpcSend_45FDC03'},
  {0x45FDBFD, '41 38 46 08', 'cmp byte ptr [r14 + 8], al'},
  {0x45FDC01, '74 06', 'je repRpcSend_45FDC09'},
  {0x45FDC03, '30 c9', 'xor cl, cl'},
  {0x45FDC05, 'eb 04', 'jmp repRpcSend_45FDC0B'},
  {0x45FDC09, 'b1 01', 'mov cl, 1'},
  {0x45FDC0B, '41 80 7e 0a 00', 'cmp byte ptr [r14 + 0xa], 0'},
  {0x45FDC10, '74 0b', 'je repRpcSend_45FDC1D'},
  {0x45FDC12, '41 80 7e 08 00', 'cmp byte ptr [r14 + 8], 0'},
  {0x45FDC17, '75 04', 'jne repRpcSend_45FDC1D'},
  {0x45FDC19, '30 c0', 'xor al, al'},
  {0x45FDC1B, 'eb 02', 'jmp repRpcSend_45FDC1F'},
  {0x45FDC1D, 'b0 01', 'mov al, 1'},
  {0x45FDC1F, '84 c9', 'test cl, cl'},
  {0x45FDC21, '0f 84 da 00 00 00', 'je repRpcSend_45FDD01'},
  {0x45FDC27, '84 c0', 'test al, al'},
  {0x45FDC29, '0f 84 d2 00 00 00', 'je repRpcSend_45FDD01'},
  {0x45FDC2F, '48 8d 8c 24 00 02 00 00', 'lea rcx, [rsp + 0x200]'},
  {0x45FDC37, 'e8 94 d9 b1 ff', 'call %X', 0x411B5D0},
  {0x45FDC3C, '90', 'nop'},
  {0x45FDC3D, '48 8d 94 24 00 02 00 00', 'lea rdx, [rsp + 0x200]'},
  {0x45FDC45, '48 8d 4c 24 40', 'lea rcx, [rsp + 0x40]'},
  {0x45FDC4A, 'e8 41 da b1 ff', 'call %X', 0x411B690},
  {0x45FDC4F, '90', 'nop'},
  {0x45FDC50, '48 8d 54 24 40', 'lea rdx, [rsp + 0x40]'},
  {0x45FDC55, '4c 89 f1', 'mov rcx, r14'},
  {0x45FDC58, 'e8 c3 ff b1 ff', 'call %X', 0x411DC20},
  {0x45FDC5D, '31 d2', 'mov edx,1'},
  {0x45FDC5F, '44 8d 42 20', 'lea r8d, [rdx + 0x20]'},
  {0x45FDC63, '48 8d 8c 24 c8 00 00 00', 'lea rcx, [rsp + 0xc8]'},
  {0x45FDC6B, 'e8 f0 74 e1 fe', 'call %X', 0x3415160},
  {0x45FDC70, '41 b8 0f a2 ff e7', 'mov r8d, 0xe7ffa20f'},
  {0x45FDC76, '89 da', 'mov edx, ebx'},
  {0x45FDC78, '48 8d 8c 24 c8 00 00 00', 'lea rcx, [rsp + 0xc8]'},
  {0x45FDC80, '45 8d 80 11 5e 00 18', 'lea r8d, [r8 + 0x18005e11]'},
  {0x45FDC87, 'e8 d4 74 e1 fe', 'call %X', 0x3415160},
  {0x45FDC8C, '41 b8 0f 05 47 c3', 'mov r8d, 0xc347050f'},
  {0x45FDC92, '89 fa', 'mov edx, edi'},
  {0x45FDC94, '48 8d 8c 24 c8 00 00 00', 'lea rcx, [rsp + 0xc8]'},
  {0x45FDC9C, '45 8d 80 11 fb b8 3c', 'lea r8d, [r8 + 0x3cb8fb11]'},
  {0x45FDCA3, 'e8 b8 74 e1 fe', 'call %X', 0x3415160},
  {0x45FDCA8, '48 8d 4c 24 40', 'lea rcx, [rsp + 0x40]'},
  {0x45FDCAD, 'e8 be e5 b1 ff', 'call %X', 0x411C270},
  {0x45FDCB2, '41 0f b6 5e 08', 'movzx ebx, byte ptr [r14 + 8]'},
  {0x45FDCB7, 'e8 64 e9 b1 ff', 'call %X', 0x411C620},
  {0x45FDCBC, '48 89 c7', 'mov rdi, rax'},
  {0x45FDCBF, '48 8b 30', 'mov rsi, qword ptr [rax]'},
  {0x45FDCC2, '49 8b 0e', 'mov rcx, qword ptr [r14]'},
  {0x45FDCC5, 'e8 16 8a 6b ff', 'call %X', 0x3CB66E0},
  {0x45FDCCA, '41 89 c1', 'mov r9d, eax'},
  {0x45FDCCD, '49 8b 4e 10', 'mov rcx, qword ptr [r14 + 0x10]'},
  {0x45FDCD1, '48 89 4c 24 20', 'mov qword ptr [rsp + 0x20], rcx'},
  {0x45FDCD6, '44 0f b6 c3', 'movzx r8d, bl'},
  {0x45FDCDA, '48 8d 94 24 00 02 00 00', 'lea rdx, [rsp + 0x200]'},
  {0x45FDCE2, '48 89 f9', 'mov rcx, rdi'},
  {0x45FDCE5, 'ff 56 18', 'call qword ptr [rsi + 0x18]'},
  {0x45FDCE8, '90', 'nop'},
  {0x45FDCE9, '48 8d 4c 24 40', 'lea rcx, [rsp + 0x40]'},
  {0x45FDCEE, 'e8 bd e1 e0 fe', 'call %X', 0x340BEB0},
  {0x45FDCF3, '90', 'nop'},
  {0x45FDCF4, '48 8d 8c 24 00 02 00 00', 'lea rcx, [rsp + 0x200]'},
  {0x45FDCFC, 'e8 7f dd b1 ff', 'call %X', 0x411BA80},
  {0x45FDD01, '48 8b 8c 24 30 03 00 00', 'mov rcx, qword ptr [rsp + 0x330]'},
  {0x45FDD09, '48 31 e1', 'xor rcx, rsp'},
  {0x45FDD0C, 'e8 ff 65 23 00', 'call %X', 0x4834310},
  {0x45FDD11, '48 8b 9c 24 78 03 00 00', 'mov rbx, qword ptr [rsp + 0x378]'},
  {0x45FDD19, '48 81 c4 40 03 00 00', 'add rsp, 0x340'},
  {0x45FDD20, '41 5e', 'pop r14'},
  {0x45FDD22, '5f', 'pop rdi'},
  {0x45FDD23, '5e', 'pop rsi'},
  {0x45FDD24, 'c3', 'ret'},
}

return function(base)
  local labels, body = {'label(repRpcSend)','label(repWireAbort)','label(repTransport)'}, {'repRpcSend:'}
  for _, instruction in ipairs(instructions) do
    local expected = {}
    for byte in instruction[2]:gmatch('%x%x') do expected[#expected+1]=tonumber(byte,16) end
    local observed=readBytes(base+instruction[1],#expected,true)
    if observed == nil then error('REP sender template is unreadable') end
    for index, byte in ipairs(expected) do
      if observed[index] ~= byte then error('REP sender template differs; no RPC sent') end
    end
    local label=string.format('repRpcSend_%X',instruction[1])
    labels[#labels+1]='label(' .. label .. ')'
    body[#body+1]=label .. ':'
    local guards
    if instruction[1]==0x45FDC6B then
      guards={'cmp edx,1','jne repWireAbort','cmp r8d,20','jne repWireAbort'}
    elseif instruction[1]==0x45FDC87 then
      guards={'cmp edx,4','ja repWireAbort','cmp r8d,20','jne repWireAbort',
        'mov [nfsRepAwardControl+28],edx'}
    elseif instruction[1]==0x45FDCA3 then
      guards={'test edx,edx','jz repWireAbort','cmp edx,989680','ja repWireAbort',
        'cmp r8d,20','jne repWireAbort','mov [nfsRepAwardControl+2C],edx'}
    end
    if guards then for _,line in ipairs(guards) do body[#body+1]=line end end
    if instruction[1]==0x45FDC5D then
      -- MOV EDX,1 replaces XOR EDX,EDX only in this allocated copy.
      body[#body+1]='db BA 01 00 00 00'
    elseif instruction[1]==0x45FDC5F then
      -- The original LEA derived width 32 from EDX=0; method 1 must keep that width.
      body[#body+1]='db 41 B8 20 00 00 00'
    elseif instruction[1]==0x45FDCE5 then
      local transport={
        'mov eax,[nfsRepAwardControl+20]','cmp eax,5','jae repWireAbort',
        'lea r10,[nfsRepAwardControl+60]','lea r10,[r10+rax*8]',
        'mov r11d,[nfsRepAwardControl+28]','mov [r10],r11d',
        'mov r11d,[nfsRepAwardControl+2C]','mov [r10+4],r11d',
        'inc dword ptr [nfsRepAwardControl+20]',
        'cmp dword ptr [nfsRepAwardControl+1C],0','je repTransport',
        'jmp repRpcSend_45FDCE9','repTransport:','db ff 56 18',
      }
      for _,line in ipairs(transport) do body[#body+1]=line end
    elseif instruction[4] then
      body[#body+1]=string.format(instruction[3],base+instruction[4]):gsub('qword ptr ','')
    elseif instruction[3]:match('^j') then
      body[#body+1]=instruction[3]
    else
      -- Register/stack instructions contain no PC-relative address to relocate.
      body[#body+1]='db ' .. instruction[2]
    end
  end
  body[#body+1]='repWireAbort:'
  body[#body+1]='mov dword ptr [nfsRepAwardControl+18],1'
  body[#body+1]='jmp repRpcSend_45FDCE9'
  return labels, body
end

