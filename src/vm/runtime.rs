// The Lua-side interpreter for compiler.rs's bytecode. Written in
// plain Lua 5.1 (no goto/labels -- those are 5.2+ -- so jumps are
// implemented with a `jumped` flag that suppresses the normal pc
// increment instead).
//
// Each instruction is a Lua array `{"OPNAME", operand...}`; `code` is
// an array of those. `regs` holds the function's registers (its
// params, pre-populated positionally by the caller, plus whatever
// locals the compiler allocated beyond that).
pub const VM_PREAMBLE: &str = r##"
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
"##;
