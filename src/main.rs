mod lexer;
mod parser;
mod transforms;
mod emitter;
mod vm;

use lexer::Lexer;
use parser::Parser;
use transforms::rename::Renamer;
use transforms::flatten::Flattener;
use transforms::string_encrypt::StringEncryptor;
use transforms::number_mangle::NumberMangler;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        eprintln!("usage: manefuscator <input.lua>");
        std::process::exit(1);
    }

    let src = std::fs::read_to_string(&args[1]).unwrap_or_else(|e| {
        eprintln!("failed to read {}: {}", args[1], e);
        std::process::exit(1);
    });

    let mut lexer = Lexer::new(&src);
    let tokens = lexer.tokenize();

    let mut parser = Parser::new(tokens);
    let mut block = match parser.parse_chunk() {
        Ok(b) => b,
        Err(e) => {
            eprintln!("parse error: {}", e);
            std::process::exit(1);
        }
    };

    // Order: rename first, while names are still meaningful and
    // before any synthetic names exist. Virtualize next -- eligible
    // function bodies get replaced with tiny VM-dispatch shells, so
    // flatten (which runs after) naturally skips them (too small to
    // bother flattening) rather than wastefully flattening control
    // flow we're about to throw away anyway. String/number mangling
    // last, sweeping up literals introduced by every earlier pass too
    // (bytecode constants, flatten's state numbers, all get caught).
    let mut renamer = Renamer::new();
    renamer.rename_chunk(&mut block);

    let virtualized_anything = vm::virtualize(&mut block);

    let mut flattener = Flattener::new();
    flattener.flatten_chunk(&mut block);

    let mut encryptor = StringEncryptor::new();
    encryptor.encrypt_block(&mut block);

    let mut mangler = NumberMangler::new();
    mangler.mangle_block(&mut block);

    let mut preamble = String::new();
    if virtualized_anything {
        preamble.push_str(vm::runtime::VM_PREAMBLE);
    }
    preamble.push_str(&encryptor.emit_preamble());

    let body = emitter::emit_block(&block);

    println!("{}{}", preamble, body);
}
