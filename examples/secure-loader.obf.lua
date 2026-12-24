
local function __vmrun(code, regs)
  regs = regs or {}
  local stack = {}
  local sp = 0
  local pc = 1
  while true do
    local inst = code[pc]
    local op = inst[1]
    local jumped = false
    if op == "PUSHNIL" then
      sp = sp + 1
      stack[sp] = nil
    elseif op == "PUSHTRUE" then
      sp = sp + 1
      stack[sp] = true
    elseif op == "PUSHFALSE" then
      sp = sp + 1
      stack[sp] = false
    elseif op == "PUSHNUM" then
      sp = sp + 1
      stack[sp] = inst[2]
    elseif op == "PUSHSTR" then
      sp = sp + 1
      stack[sp] = inst[2]
    elseif op == "GETLOCAL" then
      sp = sp + 1
      stack[sp] = regs[inst[2]]
    elseif op == "SETLOCAL" then
      regs[inst[2]] = stack[sp]
      stack[sp] = nil
      sp = sp - 1
    elseif op == "GETGLOBAL" then
      sp = sp + 1
      stack[sp] = _G[inst[2]]
    elseif op == "SETGLOBAL" then
      _G[inst[2]] = stack[sp]
      stack[sp] = nil
      sp = sp - 1
    elseif op == "NEWTABLE" then
      sp = sp + 1
      stack[sp] = {}
    elseif op == "SETINDEX" then
      local v = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      local k = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      stack[sp][k] = v
    elseif op == "GETINDEX" then
      local k = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      local t = stack[sp]
      stack[sp] = t[k]
    elseif op == "BINOP" then
      local b = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      local a = stack[sp]
      local o = inst[2]
      local r
      if o == "+" then
        r = a + b
      elseif o == "-" then
        r = a - b
      elseif o == "*" then
        r = a * b
      elseif o == "/" then
        r = a / b
      elseif o == "%" then
        r = a % b
      elseif o == "^" then
        r = a ^ b
      elseif o == ".." then
        r = a .. b
      elseif o == "==" then
        r = a == b
      elseif o == "~=" then
        r = a ~= b
      elseif o == "<" then
        r = a < b
      elseif o == "<=" then
        r = a <= b
      elseif o == ">" then
        r = a > b
      elseif o == ">=" then
        r = a >= b
      end
      stack[sp] = r
    elseif op == "UNOP" then
      local a = stack[sp]
      local o = inst[2]
      local r
      if o == "-" then
        r = -a
      elseif o == "not" then
        r = not a
      elseif o == "#" then
        r = #a
      end
      stack[sp] = r
    elseif op == "CALL" then
      local nargs = inst[2]
      local nres = inst[3]
      local args = {}
      for i = nargs, 1, -1 do
        args[i] = stack[sp]
        stack[sp] = nil
        sp = sp - 1
      end
      local f = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      local results = { f(unpack(args, 1, nargs)) }
      for i = 1, nres do
        sp = sp + 1
        stack[sp] = results[i]
      end
    elseif op == "METHODCALL" then
      local mname = inst[2]
      local nargs = inst[3]
      local nres = inst[4]
      local args = {}
      for i = nargs, 1, -1 do
        args[i] = stack[sp]
        stack[sp] = nil
        sp = sp - 1
      end
      local obj = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      local results = { obj[mname](obj, unpack(args, 1, nargs)) }
      for i = 1, nres do
        sp = sp + 1
        stack[sp] = results[i]
      end
    elseif op == "JUMP" then
      pc = inst[2]
      jumped = true
    elseif op == "JUMPIFFALSE" then
      local c = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      if not c then
        pc = inst[2]
        jumped = true
      end
    elseif op == "JUMPIFTRUE" then
      local c = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      if c then
        pc = inst[2]
        jumped = true
      end
    elseif op == "POP" then
      stack[sp] = nil
      sp = sp - 1
    elseif op == "DUP" then
      local v = stack[sp]
      sp = sp + 1
      stack[sp] = v
    elseif op == "RETURN" then
      local n = inst[2]
      local out = {}
      for i = n, 1, -1 do
        out[i] = stack[sp]
        stack[sp] = nil
        sp = sp - 1
      end
      return unpack(out, 1, n)
    elseif op == "RETURNCALL" then
      local nargs = inst[2]
      local args = {}
      for i = nargs, 1, -1 do
        args[i] = stack[sp]
        stack[sp] = nil
        sp = sp - 1
      end
      local f = stack[sp]
      stack[sp] = nil
      sp = sp - 1
      return f(unpack(args, 1, nargs))
    end
    if not jumped then
      pc = pc + 1
    end
  end
end
local __S={{117,197,226,216,241,222,236,238},{19,91,136,137,134,106,125,139,144,132,127,130},{185,5,41,30,29,41,14,43,33,58,39,53},{96,200,213,214,211,215,159,149,150,207,210,222,211,225,207,156,210,223,222,161,185,227,228,234,216,223,222,237,240,239,172,213,232,238,229,215,204,179,247,235,243,237,234,253,240,255,188,250,240,4,246,5,7,195,249,5,14,6,5,9,252,0,204,11,0,9,15,208,15,25,6},{2,106,119,120,117,121,65,55,56,119,108,122,114,118,132,114,62,125,120,141,136,68,132,121,135,127,139,139,146,133,135,78,152,145,149,143,138,152,154,86,141,143,161},{84,161,182,196,188,155,197,195,192,202,209},{140,217,238,252,244,216,6,244},{55,126,125,141,129,135,139,127,127,139},{35,138,137,153,142,158,145,141},{15,97,85,101,103,101,98,88,87,99,100},{137,222,253,240,254,214,242},{38,142,158,145,141,103},{28,145,134,130,92},{116,201,232,219,233,193,221},{248,97,103,109,96,110,113},{19,80},{73,138,186,180,161,191,186},{105,152,210,224,206,172},{127,226,239,239,229,228,248},{145,183},{116,231,233,232,224,230,224},{174,245,244,4,248,254,2,246,246,2},{233,85,89,76,80,96,98,97,89,95,89},{14,85,84,100,93,97,86,85,97},{110,177,176,188,189},{84,167,154,170,163,167,156,155,167},{10,93,80,96,89,93,82,81,93},{164,235,234,250,243,247,236,235,247},{61,146,140,142,144},{69,179,181,187},{253,71,83,76,80,74,72,73,69,81,89,76},{222,37,36,52,40,46,50,38,38,50},{15,134,113,131,128},{217,41,47,46,36,48,50,49},{18,109,96,117,131,123,95,141,123,119,59,132,146,128,63,134,130,139,143,137,137,70,155,151,73,141,154,153,157,151,155,149,107,82},{202,17,16,32,20,26,30,18,18,30},{75,191,187,192,194,193,185,191,185},{57,128,127,143,136,140,129,128,140},{39,106,105,117,118},{253,63,71,77,79,81},{84,130,131},{238,49,48,60,61},{29,111,99,115,117,115,112},{109,183,195,188,192},{71,142,141,157,150,154,143,142,154},{33,100,99,111,112},{19,101,89,105,107,105,102},{103,168,216,210,191,221,216},{1},{237,72,59,80,94,86,58,104,86,82,22,106,93,109,26,62,107,107,100,104,103,47,67,115,109,90,120,115},{188,10,30,43,36},{67,154,173,179,170,156,145,158,188,183},{67},{95,132,211,140},{155},{180},{75,112,191,124,177,183,181,180,189,146,191,186,207,148,125,204,128,208,197,193,155,132,196,135,202,218,205,201,163,140,219},{39,104,152,146,127,157,152},{181,10,41,28,42,2,30},{182,1,28,49,217,13,52,47,49,35,44},{213,32,59,80,248,76,63,77,82,66,80,255,85,79,84,72,69,72,78,72,74,85,79,23,12,97,96,104,16,82,89,84,93,99,36},{62,178,177,169,162,176,170,176,170,115,168,180,174,188,191},{78,194,176,178,189,183},{60,135,162,183,95,147,186,181,183,169,178},{60,126,158,162,95,161,175,181,186,169,183,102,173,186,184,183,107,192,181,179,111,187,182,203,115,199,186,200,205,189,203,136},{212,72,71,63,56,70,64,70,64,9,62,74,68,82,85},{183,45,25,37,35,31},{88,202,190,187,206,203,203},{254,112,100,97,116,113,113},{103,208,214,223,203,215,213,209,142,222,226,145,215,235,228,222,232,220,220,153,229,224,245},{245,64,91,112,24,76,115,110,112,98,107},{60,174,162,159,178,175,175},{100,216,215,207,200,214,208,214,208,153,206,218,212,226,229},{214,76,56,68,66,62},{77,195,175,187,185,181},{125,195,237,235,228,230,244},{133,203,245,243,236,238,252},{180,8,30,42,35,29},{137,207,249,247,240,242,0},{28,112,134,146,139,133},{54,86,130,157,178},{50,130,165,153,168,169,87,127,158,174,91,167,162,183,107,96,167,171,177,173,184,174,103,188,177,175,107,184,182,188,186,124,113,194,180,199,201,187,119,204,193,191,123,199,194,215,127,200,198,212,200,146},{74,139,187,181,162,192,187},{24,71,128,127,143},{198,33,20,41,55,47,19,65,47,43,239,68,57,55,243,71,58,72,77,61,75,250,63,69,65,254,77,79,85,2,75,69,83,74,7,87,95,79,93,12,97,86,84,16,89,103,85,32,21,106,105,113,25,91,98,93,102,108},}; local __C={}; local function __d(i) local c=__C[i] if c then return c end local e=__S[i] local k=e[1] local t={} for j=2,#e do local kb=(k+j-2)%256 t[j-1]=string.char((e[j]-kb)%256) end local s=table.concat(t) __C[i]=s return s end; local II=game:GetService(__d((5785+(-5784))));local Il=game:GetService(__d(((-5846)-(-5848))));local lI=II[__d(((-837)+840))];local ll={WindUIUrl=__d((9911+(-9907))),ApiUrl=__d(((-275)-(-280))),Folder=__d((5571-5565)),Title=__d((7272-7265))};local function lII() local lIl,llI;local __st0=(8339+(-8338));while true do if (__st0==((-8895)+8896)) then lIl,llI=pcall(function() return __vmrun({{__d((4519-4511)),__d(((-5288)-(-5297)))},{__d(((-4712)-(-4722))),(9280-9280)}},{}); end);__st0=(516-514); elseif (__st0==((-259)-(-261))) then if (lIl and llI) then return tostring(llI); end;__st0=((-3091)+3094); elseif (__st0==(3801-3798)) then return tostring(lI[__d((3045+(-3034)))]); end; end; end;local function lll(lIII) local lIIl,llII,llIl,lllI;local __st2=(2818-2817);while true do if (__st2==((-6603)+6604)) then lIIl={(__d(((-3689)+3701)) .. Il:UrlEncode(lII())),(__d(((-1270)+1283)) .. lI[__d((1374-1360))])};__st2=((-1297)-(-1299)); elseif (__st2==((-1210)-(-1212))) then for lIlI,lIll in pairs(lIII) do table[__d(((-6536)+6551))](lIIl,(lIlI .. (__d((1915+(-1899))) .. Il:UrlEncode(lIll)))); end;__st2=((-4391)-(-4394)); elseif (__st2==(6595-6592)) then llII=(ll[__d(((-4226)-(-4243)))] .. (__d((7499+(-7481))) .. table[__d((6722+(-6703)))](lIIl,__d((1088+(-1068))))));__st2=((-742)-(-746)); elseif (__st2==((-6877)-(-6881))) then llIl,lllI=pcall(function() return game:HttpGet(llII,true); end);__st2=(8900+(-8895)); elseif (__st2==((-9556)+9561)) then if ((llIl and (type(lllI)==__d((5834-5813)))) and ((#lllI)>(9125+(-9125)))) then return lllI; end;__st2=(9427-9421); elseif (__st2==(3757-3751)) then return nil; end; end; end;local function llll(lIIII) return __vmrun({{__d(((-8861)-(-8883))),__d(((-2866)-(-2889)))},{__d((644-620)),(373+(-372))},{__d((117+(-92))),(9324-9323),(5868+(-5866))},{__d(((-7039)-(-7065))),((-824)+827)},{__d((3163-3136)),((-4492)-(-4494))},{__d((6688-6660)),((-7308)-(-7310))},{__d(((-9267)-(-9296))),__d(((-3080)-(-3110)))},{__d((8812+(-8781))),(1185+(-1167))},{__d(((-3295)+3327)),__d((7896-7863))},{__d(((-8835)+8869)),__d((343+(-308)))},{__d((1116+(-1080))),__d(((-5701)+5738))},{__d(((-7760)-(-7798))),(8969+(-8966))},{__d((3984+(-3945))),(1873-1872),((-4836)-(-4837))},{__d((6773+(-6733))),__d(((-8082)-(-8123)))},{__d((6223-6181)),(8987-8986),(3230-3230)},{__d((4099+(-4056))),((-7151)-(-7151))},{__d(((-7355)+7399)),((-2126)+2144)},{__d((4623+(-4578))),((-9708)+9710)},{__d((6722-6676)),((-8220)-(-8220)),(260-260)},{__d((5401+(-5354))),(9972+(-9972))}},{lIIII}); end;if (ll[__d((8440-8392))]==__d((9675-9626))) then local __st4=(9930+(-9929));while true do if (__st4==(5400+(-5399))) then warn(__d((7986+(-7936))));__st4=((-8666)-(-8668)); elseif (__st4==(3312-3310)) then return ; end; end; end;local lIIll=lll({name=lI[__d((1162+(-1111)))]});if lIIll then local __st6=(9510+(-9509));while true do if (__st6==(5330-5329)) then llll(lIIll);__st6=((-4638)+4640); elseif (__st6==(1826-1824)) then return ; end; end; end;local lIlII=loadstring(game:HttpGet(ll[__d(((-7806)+7858))]))();local lIlIl=nil;local function lIllI(lIlll) local llIII,llIIl,llIlI,llIll,lllII,lllIl;local __st12=((-1120)-(-1121));while true do if (__st12==((-1209)+1210)) then llIII=(tostring((lIlll or __d(((-4999)+5052)))):gsub(__d(((-4969)-(-5023))),__d((3581+(-3526)))));__st12=(1427-1425); elseif (__st12==((-7741)+7743)) then if (llIII==__d(((-6090)+6146))) then return false; end;__st12=(259-256); elseif (__st12==(452-449)) then llIIl=(__d((6349+(-6292)))):format(ll[__d(((-3951)+4009))],Il:UrlEncode(llIII),lI[__d(((-637)-(-696)))],Il:UrlEncode(lII()));__st12=((-8495)+8499); elseif (__st12==((-1383)-(-1387))) then llIlI,llIll=pcall(function() return game:HttpGet(llIIl,true); end);__st12=((-2223)-(-2228)); elseif (__st12==((-4571)+4576)) then if (not llIlI) then local __st8=((-9240)-(-9241));while true do if (__st8==((-3868)-(-3869))) then lIlII:Notify({Title=__d((5181+(-5121))),Content=__d(((-6288)-(-6349))),Icon=__d(((-469)-(-531)))});__st8=(8877-8875); elseif (__st8==(7721+(-7719))) then return false; end; end; end;__st12=((-6000)-(-6006)); elseif (__st12==(1337-1331)) then lllII,lllIl=pcall(function() return Il:JSONDecode(llIll); end);__st12=(1842-1835); elseif (__st12==(9373+(-9366))) then if ((not lllII) or (type(lllIl)~=__d(((-4300)-(-4363))))) then local __st10=(9584+(-9583));while true do if (__st10==(6996-6995)) then lIlII:Notify({Title=__d((6332-6268)),Content=__d((4011+(-3946))),Icon=__d((1364+(-1298)))});__st10=((-6609)+6611); elseif (__st10==((-306)+308)) then return false; end; end; end;__st12=((-9108)-(-9116)); elseif (__st12==(5117+(-5109))) then if (((lllIl[__d(((-639)-(-706)))]~=true) and lllIl[__d(((-6621)-(-6689)))]) and (lllIl[__d(((-3895)+3964))]~=__d((668+(-598))))) then lIlII:Notify({Title=__d(((-5231)+5302)),Content=tostring(lllIl[__d(((-24)+96))]),Icon=__d((9148-9075))}); end;__st12=(2077-2068); elseif (__st12==(4572+(-4563))) then if (lllIl[__d((9695+(-9621)))]==true) then lIlIl=llIII; end;__st12=((-278)+288); elseif (__st12==(7045-7035)) then return (lllIl[__d((1792-1717))]==true); end; end; end;if ((makefolder and isfolder) and (not isfolder(ll[__d(((-4378)-(-4454)))]))) then pcall(makefolder,ll[__d((4838-4761))]); end;local llllI=lIlII:CreateWindow({Title=ll[__d((1020-942))],Folder=ll[__d(((-5473)+5552))],KeySystem={Title=(ll[__d((6473-6393))] .. __d(((-6446)+6527))),Note=__d(((-3119)-(-3201))),URL=(ll[__d((151+(-68)))] .. __d(((-4143)-(-4227)))),SaveKey=true,KeyValidator=lIllI}});pcall(function() llllI:Destroy(); end);local lllll=(lIlIl and lll({key=lIlIl}));if (not lllll) then local __st14=((-2843)-(-2844));while true do if (__st14==(2372-2371)) then warn(__d((1384-1299)));__st14=(8926-8924); elseif (__st14==((-2622)+2624)) then return ; end; end; end;llll(lllll);
