// Anti-environment-logger preamble.
//
// Standard exploit-side logging works by wrapping a global like
// `game.HttpGet`, `print`, `warn` or `loadstring` in a Lua closure
// that records the call and forwards it -- the function identity the
// script sees is no longer the engine's native C closure. `iscclosure`
// is an introspection primitive most Lua executors expose for exactly
// this kind of check: it reports whether a function value is a C
// closure (engine-native) or an L closure (Lua-defined, i.e. a hook).
//
// Gated behind the primitive's own existence: on a runtime that
// doesn't expose `iscclosure` (vanilla Roblox, or an executor without
// this introspection API), the whole block is a no-op and nothing
// blocks execution. This is a real-environment check, not a decision:
// it looks at function identity, it never evaluates who is present.
//
// Unknown/unverified: which of the watched globals a given executor
// exposes `iscclosure` for versus reports as "always a C closure"
// regardless of hooking -- that varies by executor and isn't
// something this preamble can detect from here. Treat a pass here as
// "no detected hook," not a guarantee.
pub const ANTI_LOGGER_PREAMBLE: &str = r##"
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
"##;
