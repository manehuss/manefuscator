use manefuscator::{obfuscate_with_options, ObfuscateOptions};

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

    match obfuscate_with_options(&src, &ObfuscateOptions::default()) {
        Ok(output) => println!("{}", output),
        Err(e) => {
            eprintln!("{}", e);
            std::process::exit(1);
        }
    }
}
