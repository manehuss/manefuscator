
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
local __S={{66,146,175,165,190,171,185,187},{14,86,131,132,129,101,120,134,139,127,122,125},{228,48,84,73,72,84,57,86,76,101,82,96},{135,239,252,253,250,254,198,188,189,246,249,5,250,8,246,195,249,6,5,200,224,10,11,17,255,6,5,20,23,22,211,252,15,21,12,254,243,218,30,18,26,20,17,36,23,38,227,33,23,43,29,44,46,234,32,44,53,45,44,48,35,39,243,50,39,48,54,247,54,64,45},{176,24,37,38,35,39,239,229,230,37,26,40,32,36,50,32,236,43,38,59,54,242,50,39,53,45,57,57,64,51,53,252,70,63,67,61,56,70,72,4,59,61,79},{233,54,75,89,81,48,90,88,85,95,102},{60,137,158,172,164,136,182,164},{166,237,236,252,240,246,250,238,238,250},{63,166,165,181,170,186,173,169},{55,137,125,141,143,141,138,128,127,139,140},{69,154,185,172,186,146,174},{213,61,77,64,60,22},{74,191,180,176,138},{64,149,180,167,181,141,169},{24,129,135,141,128,142,145},{36,97},{108,173,221,215,196,226,221},{18,65,123,137,119,85},{30,129,142,142,132,131,151},{140,178},{99,214,216,215,207,213,207},{151,222,221,237,225,231,235,223,223,235},{144,252,0,243,247,7,9,8,0,6,0},{83,154,153,169,162,166,155,154,166},{33,100,99,111,112},{147,230,217,233,226,230,219,218,230},{226,53,40,56,49,53,42,41,53},{35,106,105,121,114,118,107,106,118},{9,94,88,90,92},{29,139,141,147},{25,99,111,104,108,102,100,101,97,109,117,104},{105,176,175,191,179,185,189,177,177,189},{13,132,111,129,126},{17,97,103,102,92,104,106,105},{3,94,81,102,116,108,80,126,108,104,44,117,131,113,48,119,115,124,128,122,122,55,140,136,58,126,139,138,142,136,140,134,92,67},{145,216,215,231,219,225,229,217,217,229},{150,10,6,11,13,12,4,10,4},{247,62,61,77,70,74,63,62,74},{196,7,6,18,19},{191,1,9,15,17,19},{144,190,191},{17,84,83,95,96},{251,77,65,81,83,81,78},{78,152,164,157,161},{228,43,42,58,51,55,44,43,55},{245,56,55,67,68},{82,164,152,168,170,168,165},{70,135,183,177,158,188,183},{88},{254,89,76,97,111,103,75,121,103,99,39,123,110,126,43,79,124,124,117,121,120,64,84,132,126,107,137,132},{127,205,225,238,231},{173,4,23,29,20,6,251,8,38,33},{212},{79,116,195,124},{197},{126},{76,113,192,125,178,184,182,181,190,147,192,187,208,149,126,205,129,209,198,194,156,133,197,136,203,219,206,202,164,141,220},{82,147,195,189,170,200,195},{38,123,154,141,155,115,143},{154,229,0,21,189,241,24,19,21,7,16},{137,212,239,4,172,0,243,1,6,246,4,179,9,3,8,252,249,252,2,252,254,9,3,203,192,21,20,28,196,6,13,8,17,23,216},{82,198,197,189,182,196,190,196,190,135,188,200,194,208,211},{238,98,80,82,93,87},{167,242,13,34,202,254,37,32,34,20,29},{180,246,22,26,215,25,39,45,50,33,47,222,37,50,48,47,227,56,45,43,231,51,46,67,235,63,50,64,69,53,67,0},{247,107,106,98,91,105,99,105,99,44,97,109,103,117,120},{158,20,0,12,10,6},{113,227,215,212,231,228,228},{13,127,115,112,131,128,128},{65,170,176,185,165,177,175,171,104,184,188,107,177,197,190,184,194,182,182,115,191,186,207},{47,122,149,170,82,134,173,168,170,156,165},{229,87,75,72,91,88,88},{248,108,107,99,92,106,100,106,100,45,98,110,104,118,121},{61,179,159,171,169,165},{215,77,57,69,67,63},{120,190,232,230,223,225,239},{12,82,124,122,115,117,131},{18,102,124,136,129,123},{10,80,122,120,113,115,129},{108,192,214,226,219,213},{234,10,54,81,102},{183,7,42,30,45,46,220,4,35,51,224,44,39,60,240,229,44,48,54,50,61,51,236,65,54,52,240,61,59,65,63,1,246,71,57,76,78,64,252,81,70,68,0,76,71,92,4,77,75,89,77,23},{158,223,15,9,246,20,15},{87,134,191,190,206},{239,74,61,82,96,88,60,106,88,84,24,109,98,96,28,112,99,113,118,102,116,35,104,110,106,39,118,120,126,43,116,110,124,115,48,128,136,120,134,53,138,127,125,57,130,144,126,73,62,147,146,154,66,132,139,134,143,149},}; local __C={}; local function __d(i) local c=__C[i] if c then return c end local e=__S[i] local k=e[1] local t={} for j=2,#e do local kb=(k+j-2)%256 t[j-1]=string.char((e[j]-kb)%256) end local s=table.concat(t) __C[i]=s return s end; local II=game:GetService(__d(((-3520)+3521)));local Il=game:GetService(__d(((-4026)+4028)));local lI=II[__d(((-5633)+5636))];local ll={WindUIUrl=__d(((-5456)+5460)),ApiUrl=__d((3451-3446)),Folder=__d(((-7443)-(-7449))),Title=__d(((-2530)-(-2537)))};local function lII() local lIl,llI;local __st0=(5340-5339);while true do if (__st0==((-6981)-(-6982))) then lIl,llI=pcall(function() return __vmrun({{__d(((-8128)+8136)),__d((8738-8729))},{__d((6042-6032)),(1876+(-1876))}},{}); end);__st0=(3212+(-3210)); elseif (__st0==(538-536)) then if (lIl and llI) then return tostring(llI); end;__st0=((-9885)+9888); elseif (__st0==((-8324)-(-8327))) then return tostring(lI[__d((7794-7783))]); end; end; end;local function lll(lIII) local lIIl,llII,llIl,lllI;local __st2=(4152-4151);while true do if (__st2==((-4585)+4586)) then lIIl={(__d((6150-6138)) .. Il:UrlEncode(lII())),(__d(((-871)-(-884))) .. lI[__d((3887-3873))])};__st2=((-9589)+9591); elseif (__st2==(6829-6827)) then for lIlI,lIll in pairs(lIII) do table[__d((3526-3511))](lIIl,(lIlI .. (__d((5828-5812)) .. Il:UrlEncode(lIll)))); end;__st2=((-4973)-(-4976)); elseif (__st2==(1303-1300)) then llII=(ll[__d((6461-6444))] .. (__d((8499+(-8481))) .. table[__d(((-6016)-(-6035)))](lIIl,__d(((-8396)-(-8416))))));__st2=((-998)+1002); elseif (__st2==((-8644)+8648)) then llIl,lllI=pcall(function() return game:HttpGet(llII,true); end);__st2=(7280+(-7275)); elseif (__st2==(7534+(-7529))) then if ((llIl and (type(lllI)==__d(((-2221)-(-2242))))) and ((#lllI)>(6009+(-6009)))) then return lllI; end;__st2=((-8798)-(-8804)); elseif (__st2==((-6990)-(-6996))) then return nil; end; end; end;local function llll(lIIII) return __vmrun({{__d(((-792)+814)),__d(((-4057)-(-4080)))},{__d((7764+(-7740))),((-8504)-(-8505))},{__d((6640-6615)),(9117+(-9116)),((-4343)+4345)},{__d((4254+(-4228))),(5156+(-5153))},{__d(((-6828)-(-6855))),((-9922)-(-9924))},{__d(((-9207)-(-9235))),((-9881)-(-9883))},{__d(((-52)+81)),__d((3651+(-3621)))},{__d(((-625)-(-656))),((-9112)-(-9130))},{__d(((-3687)+3719)),__d((5679-5646))},{__d((6866+(-6832))),__d(((-6612)+6647))},{__d(((-9894)+9930)),__d(((-4732)-(-4769)))},{__d(((-814)-(-852))),(840+(-837))},{__d(((-8993)-(-9032))),((-6345)+6346),((-8466)-(-8467))},{__d(((-7714)+7754)),__d(((-4900)+4941))},{__d(((-281)-(-323))),((-6997)-(-6998)),((-6663)+6663)},{__d((4760-4717)),(1595-1595)},{__d((6074-6030)),((-5157)+5175)},{__d((3125-3080)),(6360+(-6358))},{__d(((-3553)-(-3599))),((-4397)-(-4397)),(5986+(-5986))},{__d(((-1758)-(-1805))),(5810-5810)}},{lIIII}); end;if (ll[__d((2622-2574))]==__d(((-7187)+7236))) then local __st4=(1314-1313);while true do if (__st4==((-6311)-(-6312))) then warn(__d(((-4698)-(-4748))));__st4=(9213-9211); elseif (__st4==(9619-9617)) then return ; end; end; end;local lIIll=lll({name=lI[__d((1474+(-1423)))]});if lIIll then local __st6=(3680-3679);while true do if (__st6==(8053-8052)) then llll(lIIll);__st6=((-9362)+9364); elseif (__st6==((-4489)+4491)) then return ; end; end; end;local lIlII=loadstring(game:HttpGet(ll[__d((7387+(-7335)))]))();local lIlIl=nil;local function lIllI(lIlll) local llIII,llIIl,llIlI,llIll,lllII,lllIl;local __st12=((-4428)-(-4429));while true do if (__st12==(3946-3945)) then llIII=(tostring((lIlll or __d((71-18)))):gsub(__d(((-461)+515)),__d((9087+(-9032)))));__st12=((-4288)-(-4290)); elseif (__st12==(4230+(-4228))) then if (llIII==__d((8670+(-8614)))) then return false; end;__st12=(3535+(-3532)); elseif (__st12==(3325-3322)) then llIIl=(__d((1137+(-1080)))):format(ll[__d((8558-8500))],Il:UrlEncode(llIII),lI[__d((9767-9708))],Il:UrlEncode(lII()));__st12=(9771+(-9767)); elseif (__st12==((-5671)-(-5675))) then llIlI,llIll=pcall(function() return game:HttpGet(llIIl,true); end);__st12=(1489+(-1484)); elseif (__st12==((-4838)+4843)) then if (not llIlI) then local __st8=((-3209)-(-3210));while true do if (__st8==((-6060)-(-6061))) then lIlII:Notify({Title=__d(((-8908)-(-8968))),Content=__d((97+(-36))),Icon=__d(((-6463)-(-6525)))});__st8=((-1960)+1962); elseif (__st8==((-6663)-(-6665))) then return false; end; end; end;__st12=((-960)-(-966)); elseif (__st12==(2209-2203)) then lllII,lllIl=pcall(function() return Il:JSONDecode(llIll); end);__st12=(6037-6030); elseif (__st12==(8727+(-8720))) then if ((not lllII) or (type(lllIl)~=__d(((-4337)-(-4400))))) then local __st10=(3738-3737);while true do if (__st10==(4859-4858)) then lIlII:Notify({Title=__d(((-457)-(-521))),Content=__d((7933-7868)),Icon=__d((1607+(-1541)))});__st10=(7264-7262); elseif (__st10==((-1590)-(-1592))) then return false; end; end; end;__st12=(9208-9200); elseif (__st12==(7891-7883)) then if (((lllIl[__d((1550+(-1483)))]~=true) and lllIl[__d(((-9600)+9668))]) and (lllIl[__d((3306+(-3237)))]~=__d((2080+(-2010))))) then lIlII:Notify({Title=__d(((-5875)+5946)),Content=tostring(lllIl[__d(((-2723)-(-2795)))]),Icon=__d(((-8560)-(-8633)))}); end;__st12=((-4964)+4973); elseif (__st12==((-2465)-(-2474))) then if (lllIl[__d(((-5186)-(-5260)))]==true) then lIlIl=llIII; end;__st12=((-5162)+5172); elseif (__st12==((-7504)-(-7514))) then return (lllIl[__d((6333+(-6258)))]==true); end; end; end;if ((makefolder and isfolder) and (not isfolder(ll[__d(((-3643)-(-3719)))]))) then pcall(makefolder,ll[__d((9207-9130))]); end;local llllI=lIlII:CreateWindow({Title=ll[__d((2530-2452))],Folder=ll[__d(((-3512)-(-3591)))],KeySystem={Title=(ll[__d(((-828)-(-908)))] .. __d((7248+(-7167)))),Note=__d((9949-9867)),URL=(ll[__d((5838+(-5755)))] .. __d(((-4)+88))),SaveKey=true,KeyValidator=lIllI}});pcall(function() llllI:Destroy(); end);local lllll=(lIlIl and lll({key=lIlIl}));if (not lllll) then local __st14=(1957-1956);while true do if (__st14==((-1408)-(-1409))) then warn(__d(((-4987)-(-5072))));__st14=((-9413)-(-9415)); elseif (__st14==(4147+(-4145))) then return ; end; end; end;llll(lllll);
