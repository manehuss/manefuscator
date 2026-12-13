# manefuscator

A Lua 5.1 source-code obfuscator written in Rust, built for protecting your own original Lua scripts from casual reading and copying.

## Planned pipeline

1. **Lexer** — tokenizes Lua 5.1 source (done)
2. **Parser** — builds an AST from tokens
3. **Transforms** — identifier renaming, string encryption, control-flow flattening, number mangling
4. **Custom VM** — compiles the AST into a custom instruction set and emits a Lua-side interpreter loop, so the shipped script contains no readable Lua logic

## Status

Early development. Lexer is functional; parser/AST, transforms, and VM compiler are in progress.

## Usage

```bash
cargo build --release
./target/release/manefuscator path/to/script.lua -o obfuscated.lua
```

(CLI args not wired up yet — placeholder.)

## License

TBD.
