# manefuscator

A Lua 5.1 source-code obfuscator written in Rust, built for protecting your own original Lua scripts from casual reading and copying.

## Planned pipeline

1. **Lexer** — tokenizes Lua 5.1 source (done)
2. **Parser** — builds an AST from tokens
3. **Transforms** — identifier renaming, string encryption, control-flow flattening, number mangling
4. **Custom VM** — compiles the AST into a custom instruction set and emits a Lua-side interpreter loop, so the shipped script contains no readable Lua logic

## Status

Early development. Lexer is functional; parser/AST and transforms are working. The VM compiler (virtualization) has a known bug -- see Known issues.

## Usage

```bash
cargo build --release
./target/release/manefuscator path/to/script.lua > obfuscated.lua
```

All passes run by default. Disable individual passes with flags:

```
--no-rename           skip identifier renaming
--no-flatten          skip control-flow flattening
--no-encrypt-strings  skip string encryption
--no-mangle-numbers   skip number mangling
--no-virtualize       skip VM virtualization (see Known issues)
```

## Known issues

- Virtualization (`src/vm/compiler.rs`, `src/vm/runtime.rs`) can emit a `CALL` that invokes a nil value at runtime (`runtime.rs` `__vmrun`, the `local results = { f(unpack(args, 1, nargs)) }` line). Root cause not yet isolated. Until it's fixed, pass `--no-virtualize` on anything you're shipping to a live target.

## License

TBD.
