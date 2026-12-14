mod lexer;
mod parser;
mod transforms;
mod emitter;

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

    // Order matters: rename first, while names are still meaningful
    // and before any synthetic "__st"/"__brk" names exist. Flatten
    // next, so control flow is restructured before literals get
    // mangled. String/number mangling last, sweeping up literals
    // introduced by the earlier passes too (e.g. flatten's own state
    // numbers get mangled as a bonus).
    let mut renamer = Renamer::new();
    renamer.rename_chunk(&mut block);

    let mut flattener = Flattener::new();
    flattener.flatten_chunk(&mut block);

    let mut encryptor = StringEncryptor::new();
    encryptor.encrypt_block(&mut block);

    let mut mangler = NumberMangler::new();
    mangler.mangle_block(&mut block);

    let preamble = encryptor.emit_preamble();
    let body = emitter::emit_block(&block);

    println!("{}{}", preamble, body);
}
