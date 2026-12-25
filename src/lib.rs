pub mod lexer;
pub mod parser;
pub mod transforms;
pub mod emitter;
pub mod vm;

use lexer::Lexer;
use parser::Parser;
use transforms::rename::Renamer;
use transforms::flatten::Flattener;
use transforms::string_encrypt::StringEncryptor;
use transforms::number_mangle::NumberMangler;
use transforms::anti_logger::ANTI_LOGGER_PREAMBLE;
use wasm_bindgen::prelude::*;

/// Which passes to run. All on by default (matching the CLI's
/// historical fixed pipeline).
pub struct ObfuscateOptions {
    pub rename: bool,
    pub flatten: bool,
    pub encrypt_strings: bool,
    pub mangle_numbers: bool,
    pub virtualize: bool,
    pub anti_env_logger: bool,
}

impl Default for ObfuscateOptions {
    fn default() -> Self {
        ObfuscateOptions {
            rename: true,
            flatten: true,
            encrypt_strings: true,
            mangle_numbers: true,
            virtualize: true,
            anti_env_logger: true,
        }
    }
}

/// Runs the full pipeline (parse -> rename -> virtualize -> flatten ->
/// encrypt strings -> mangle numbers -> emit), skipping whichever
/// passes `opts` disables.
///
/// Virtualization's upvalue detection depends on locals already
/// having their renamed ('I'/'l'-only) names, so renaming is always
/// run ahead of it internally when virtualize is requested, even if
/// `opts.rename` asked to skip it for the final output -- otherwise
/// every upvalue reference would be silently (and incorrectly)
/// treated as a global. The final output still honors `opts.rename`
/// for whether the renamed names are what's emitted.
pub fn obfuscate_with_options(source: &str, opts: &ObfuscateOptions) -> Result<String, String> {
    let mut lexer = Lexer::new(source);
    let tokens = lexer.tokenize();

    let mut parser = Parser::new(tokens);
    let mut block = parser.parse_chunk().map_err(|e| format!("parse error: {}", e))?;

    let rename_for_correctness = opts.rename || opts.virtualize;
    if rename_for_correctness {
        let mut renamer = Renamer::new();
        renamer.rename_chunk(&mut block);
    }

    let virtualized_anything = if opts.virtualize {
        vm::virtualize(&mut block)
    } else {
        false
    };

    if opts.flatten {
        let mut flattener = Flattener::new();
        flattener.flatten_chunk(&mut block);
    }

    // Anti-logger check always runs first, ahead of the VM preamble
    // and the string decoder: it has to observe the raw globals
    // before anything else in this script's own preamble could touch
    // them, and it must not itself depend on __d or __vmrun existing.
    let mut preamble = String::new();
    if opts.anti_env_logger {
        preamble.push_str(ANTI_LOGGER_PREAMBLE);
    }

    if virtualized_anything {
        preamble.push_str(vm::runtime::VM_PREAMBLE);
    }

    if opts.encrypt_strings {
        let mut encryptor = StringEncryptor::new();
        encryptor.encrypt_block(&mut block);
        preamble.push_str(&encryptor.emit_preamble());
    }

    if opts.mangle_numbers {
        let mut mangler = NumberMangler::new();
        mangler.mangle_block(&mut block);
    }

    let body = emitter::emit_block(&block);
    Ok(format!("{}{}", preamble, body))
}

/// Browser entry point (see docs/index.html). Returns the obfuscated
/// source on success, or throws a JS exception with the parse/compile
/// error message on failure.
#[wasm_bindgen]
pub fn obfuscate_js(
    source: &str,
    rename: bool,
    flatten: bool,
    encrypt_strings: bool,
    mangle_numbers: bool,
    virtualize: bool,
    anti_env_logger: bool,
) -> Result<String, JsValue> {
    let opts = ObfuscateOptions { rename, flatten, encrypt_strings, mangle_numbers, virtualize, anti_env_logger };
    obfuscate_with_options(source, &opts).map_err(|e| JsValue::from_str(&e))
}
