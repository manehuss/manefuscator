mod lexer;
mod parser;

use lexer::Lexer;
use parser::Parser;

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
    match parser.parse_chunk() {
        Ok(block) => println!("{:#?}", block),
        Err(e) => {
            eprintln!("parse error: {}", e);
            std::process::exit(1);
        }
    }
}
