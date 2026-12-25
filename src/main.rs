use manefuscator::{obfuscate_with_options, ObfuscateOptions};

fn print_usage() {
    eprintln!("usage: manefuscator [flags] <input.lua>");
    eprintln!("  --no-rename           skip identifier renaming");
    eprintln!("  --no-flatten          skip control-flow flattening");
    eprintln!("  --no-encrypt-strings  skip string encryption");
    eprintln!("  --no-mangle-numbers   skip number mangling");
    eprintln!("  --no-virtualize       skip VM virtualization (WIP, known issue: see #1)");
    eprintln!("  --no-anti-logger      skip the anti-env-logger runtime check");
    eprintln!("All passes run by default.");
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();

    let mut opts = ObfuscateOptions::default();
    let mut input_path: Option<String> = None;

    for arg in &args {
        match arg.as_str() {
            "--no-rename" => opts.rename = false,
            "--no-flatten" => opts.flatten = false,
            "--no-encrypt-strings" => opts.encrypt_strings = false,
            "--no-mangle-numbers" => opts.mangle_numbers = false,
            "--no-virtualize" => opts.virtualize = false,
            "--no-anti-logger" => opts.anti_env_logger = false,
            "-h" | "--help" => {
                print_usage();
                std::process::exit(0);
            }
            other if other.starts_with("--") => {
                eprintln!("unknown flag: {}", other);
                print_usage();
                std::process::exit(1);
            }
            other => {
                if input_path.is_some() {
                    eprintln!("only one input path is accepted, got a second: {}", other);
                    std::process::exit(1);
                }
                input_path = Some(other.to_string());
            }
        }
    }

    let input_path = input_path.unwrap_or_else(|| {
        print_usage();
        std::process::exit(1);
    });

    let src = std::fs::read_to_string(&input_path).unwrap_or_else(|e| {
        eprintln!("failed to read {}: {}", input_path, e);
        std::process::exit(1);
    });

    match obfuscate_with_options(&src, &opts) {
        Ok(output) => println!("{}", output),
        Err(e) => {
            eprintln!("{}", e);
            std::process::exit(1);
        }
    }
}
