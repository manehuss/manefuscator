
if iscclosure then
  local __hooked = false
  local __watch = {print, warn, game.HttpGet, loadstring}
  for _, __fn in ipairs(__watch) do
    if __fn and not iscclosure(__fn) then
      __hooked = true
      break
    end
  end
  if __hooked then
    error("environment check failed", 0)
  end
end
local __S={{28,147,140,144,138,133,133},}; local __C={}; local function __d(i) local c=__C[i] if c then return c end local e=__S[i] local k=e[1] local t={} for j=2,#e do local kb=(k+j-2)%256 t[j-1]=string.char((e[j]-kb)%256) end local s=table.concat(t) __C[i]=s return s end; local II=__d(((-8835)-(-8836)));print(II);
