// Walks the AST and replaces every string literal with a call to an
// injected decoder function `__d(i)`, indexing into a table of
// byte-shifted (mod 256) encrypted strings baked into the output.
//
// Deliberately avoids bitwise ops (XOR etc.) since vanilla Lua 5.1 has
// no bitwise operators or `bit` library by default — only `%`, which
// every 5.1 runtime has.

use crate::parser::ast::*;

pub struct StringEncryptor {
    /// (base_key, encrypted_bytes) per encrypted string, in insertion order.
    pub entries: Vec<(u8, Vec<u8>)>,
    rng_state: u64,
}

impl StringEncryptor {
    pub fn new() -> Self {
        let seed = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos() as u64)
            .unwrap_or(0x9E3779B97F4A7C15);
        StringEncryptor {
            entries: Vec::new(),
            rng_state: seed | 1, // xorshift needs a nonzero state
        }
    }

    fn next_byte(&mut self) -> u8 {
        // xorshift64
        let mut x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.rng_state = x;
        (x & 0xFF) as u8
    }

    pub fn encrypt_block(&mut self, block: &mut Block) {
        for stat in &mut block.stmts {
            self.visit_stat(stat);
        }
    }

    fn visit_stat(&mut self, stat: &mut Stat) {
        match stat {
            Stat::Local { exprs, .. } => exprs.iter_mut().for_each(|e| self.visit_expr(e)),
            Stat::Assign { targets, exprs } => {
                targets.iter_mut().for_each(|e| self.visit_expr(e));
                exprs.iter_mut().for_each(|e| self.visit_expr(e));
            }
            Stat::ExprStat(e) => self.visit_expr(e),
            Stat::Do(b) => self.encrypt_block(b),
            Stat::While { cond, body } => {
                self.visit_expr(cond);
                self.encrypt_block(body);
            }
            Stat::Repeat { body, cond } => {
                self.encrypt_block(body);
                self.visit_expr(cond);
            }
            Stat::If { arms, else_block } => {
                for (cond, body) in arms.iter_mut() {
                    self.visit_expr(cond);
                    self.encrypt_block(body);
                }
                if let Some(b) = else_block {
                    self.encrypt_block(b);
                }
            }
            Stat::NumericFor { start, stop, step, body, .. } => {
                self.visit_expr(start);
                self.visit_expr(stop);
                if let Some(s) = step {
                    self.visit_expr(s);
                }
                self.encrypt_block(body);
            }
            Stat::GenericFor { exprs, body, .. } => {
                exprs.iter_mut().for_each(|e| self.visit_expr(e));
                self.encrypt_block(body);
            }
            Stat::FunctionDecl { body, .. } => self.encrypt_block(&mut body.block),
            Stat::Return(exprs) => exprs.iter_mut().for_each(|e| self.visit_expr(e)),
            Stat::Break | Stat::Label(_) | Stat::Goto(_) => {}
        }
    }

    fn visit_expr(&mut self, expr: &mut Expr) {
        match expr {
            Expr::Str(s) => {
                let idx = self.add_entry(s);
                *expr = Expr::Call {
                    func: Box::new(Expr::Name("__d".to_string())),
                    method: None,
                    args: vec![Expr::Number(idx as f64)],
                };
            }
            Expr::Table(fields) => {
                for f in fields {
                    match f {
                        TableField::Keyed(k, v) => {
                            self.visit_expr(k);
                            self.visit_expr(v);
                        }
                        TableField::Named(_, v) => self.visit_expr(v),
                        TableField::Positional(v) => self.visit_expr(v),
                    }
                }
            }
            Expr::Index { obj, key } => {
                self.visit_expr(obj);
                self.visit_expr(key);
            }
            Expr::Call { func, args, .. } => {
                self.visit_expr(func);
                args.iter_mut().for_each(|a| self.visit_expr(a));
            }
            Expr::BinOp { lhs, rhs, .. } => {
                self.visit_expr(lhs);
                self.visit_expr(rhs);
            }
            Expr::UnOp { expr: inner, .. } => self.visit_expr(inner),
            Expr::Paren(inner) => self.visit_expr(inner),
            Expr::Function(body) => self.encrypt_block(&mut body.block),
            Expr::Nil | Expr::True | Expr::False | Expr::Number(_) | Expr::Vararg | Expr::Name(_) => {}
        }
    }

    /// Encrypts one string and records it, returning its 1-based index
    /// into the `__S` table (matching Lua's indexing convention).
    fn add_entry(&mut self, s: &str) -> usize {
        let key = self.next_byte();
        let bytes = s.as_bytes();
        let mut enc = Vec::with_capacity(bytes.len());
        for (j, b) in bytes.iter().enumerate() {
            let kb = ((key as usize + j) % 256) as u8;
            enc.push(b.wrapping_add(kb));
        }
        self.entries.push((key, enc));
        self.entries.len()
    }

    /// Emits the `__S` encrypted-string table, a decode cache `__C`,
    /// and the `__d` decoder function. Must be prepended to the
    /// generated Lua source, before any emitted code that calls `__d`.
    pub fn emit_preamble(&self) -> String {
        let mut out = String::from("local __S={");
        for (key, bytes) in &self.entries {
            out.push('{');
            out.push_str(&key.to_string());
            for b in bytes {
                out.push(',');
                out.push_str(&b.to_string());
            }
            out.push_str("},");
        }
        out.push_str("}; ");
        out.push_str("local __C={}; ");
        out.push_str("local function __d(i) ");
        out.push_str("local c=__C[i] if c then return c end ");
        out.push_str("local e=__S[i] local k=e[1] local t={} ");
        out.push_str("for j=2,#e do local kb=(k+j-2)%256 t[j-1]=string.char((e[j]-kb)%256) end ");
        out.push_str("local s=table.concat(t) __C[i]=s return s end; ");
        out
    }
}
