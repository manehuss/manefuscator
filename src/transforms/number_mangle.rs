// Walks the AST and rewrites integer literals into an equivalent
// arithmetic expression (e.g. `42` -> `(137 - 95)`), so no literal
// numeric constant appears in the output as-is.
//
// Only touches exact integers within a range where f64 add/sub is
// always exact (no rounding) — that's what guarantees the rewritten
// expression evaluates back to precisely the original value at
// runtime. Floats are left untouched rather than risk a value that's
// off by a rounding error.

use crate::parser::ast::*;

pub struct NumberMangler {
    rng_state: u64,
}

impl NumberMangler {
    pub fn new() -> Self {
        let seed = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos() as u64)
            .unwrap_or(0xD1B54A32D192ED03);
        NumberMangler { rng_state: seed | 1 }
    }

    fn next_u64(&mut self) -> u64 {
        let mut x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.rng_state = x;
        x
    }

    pub fn mangle_block(&mut self, block: &mut Block) {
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
            Stat::Do(b) => self.mangle_block(b),
            Stat::While { cond, body } => {
                self.visit_expr(cond);
                self.mangle_block(body);
            }
            Stat::Repeat { body, cond } => {
                self.mangle_block(body);
                self.visit_expr(cond);
            }
            Stat::If { arms, else_block } => {
                for (cond, body) in arms.iter_mut() {
                    self.visit_expr(cond);
                    self.mangle_block(body);
                }
                if let Some(b) = else_block {
                    self.mangle_block(b);
                }
            }
            Stat::NumericFor { start, stop, step, body, .. } => {
                self.visit_expr(start);
                self.visit_expr(stop);
                if let Some(s) = step {
                    self.visit_expr(s);
                }
                self.mangle_block(body);
            }
            Stat::GenericFor { exprs, body, .. } => {
                exprs.iter_mut().for_each(|e| self.visit_expr(e));
                self.mangle_block(body);
            }
            Stat::FunctionDecl { body, .. } => self.mangle_block(&mut body.block),
            Stat::Return(exprs) => exprs.iter_mut().for_each(|e| self.visit_expr(e)),
            Stat::Break | Stat::Label(_) | Stat::Goto(_) => {}
        }
    }

    fn visit_expr(&mut self, expr: &mut Expr) {
        match expr {
            Expr::Number(n) => {
                if let Some(mangled) = self.try_mangle(*n) {
                    *expr = mangled;
                }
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
            Expr::Function(body) => self.mangle_block(&mut body.block),
            Expr::Nil | Expr::True | Expr::False | Expr::Str(_) | Expr::Vararg | Expr::Name(_) => {}
        }
    }

    /// Splits an exact integer `n` into `p op r` such that evaluating
    /// it reproduces `n` bit-for-bit. Returns `None` for non-integers
    /// or values outside the exact-arithmetic range, leaving them as
    /// plain literals rather than risk a rounding mismatch.
    fn try_mangle(&mut self, n: f64) -> Option<Expr> {
        if n.fract() != 0.0 || n.abs() >= 1e15 {
            return None;
        }
        let ni = n as i64;
        let r = ((self.next_u64() % 20000) as i64) - 10000; // [-10000, 9999]
        let use_sub = self.next_u64() % 2 == 0;

        if use_sub {
            // ni = p - r  =>  p = ni + r
            let p = ni.checked_add(r)?;
            Some(Expr::BinOp {
                op: BinOp::Sub,
                lhs: Box::new(Expr::Number(p as f64)),
                rhs: Box::new(Expr::Number(r as f64)),
            })
        } else {
            // ni = p + r  =>  p = ni - r
            let p = ni.checked_sub(r)?;
            Some(Expr::BinOp {
                op: BinOp::Add,
                lhs: Box::new(Expr::Number(p as f64)),
                rhs: Box::new(Expr::Number(r as f64)),
            })
        }
    }
}
