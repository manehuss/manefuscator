// Scope-aware local-variable renaming.
//
// Only ever renames identifiers resolved as locals/upvalues through
// real lexical scope tracking. Globals, table field names (`.field`,
// `:method`, `{name=...}`), and dotted function-declaration paths
// (`function t.f()`) are never touched -- our parser already
// represents all of those as plain strings or `Expr::Str` keys, never
// as `Expr::Name`, so they're structurally safe from this pass.
//
// Generated names use only 'I' and 'l' (visually near-identical in
// most fonts), encoding a counter in binary -- unique by construction,
// Luraph-style confusable.

use crate::parser::ast::*;
use std::collections::HashMap;

pub struct Renamer {
    scopes: Vec<HashMap<String, String>>,
    counter: u64,
}

impl Renamer {
    pub fn new() -> Self {
        Renamer { scopes: vec![HashMap::new()], counter: 0 }
    }

    fn gen_name(&mut self) -> String {
        let mut n = self.counter;
        self.counter += 1;
        let mut s = String::new();
        loop {
            s.push(if n % 2 == 0 { 'I' } else { 'l' });
            n /= 2;
            if n == 0 {
                break;
            }
        }
        while s.len() < 2 {
            s.push('I');
        }
        s.chars().rev().collect()
    }

    fn push_scope(&mut self) {
        self.scopes.push(HashMap::new());
    }

    fn pop_scope(&mut self) {
        self.scopes.pop();
    }

    /// Declares a new local in the innermost scope, returning its
    /// generated name.
    fn declare(&mut self, original: &str) -> String {
        let new_name = self.gen_name();
        self.scopes.last_mut().unwrap().insert(original.to_string(), new_name.clone());
        new_name
    }

    /// Resolves a name against the scope stack, innermost first.
    /// `None` means it's not a known local anywhere in scope -- i.e.
    /// a global, which must be left exactly as-is.
    fn resolve(&self, name: &str) -> Option<String> {
        for scope in self.scopes.iter().rev() {
            if let Some(renamed) = scope.get(name) {
                return Some(renamed.clone());
            }
        }
        None
    }

    pub fn rename_chunk(&mut self, block: &mut Block) {
        self.rename_block(block);
    }

    fn rename_block(&mut self, block: &mut Block) {
        self.push_scope();
        for stat in &mut block.stmts {
            self.rename_stat(stat);
        }
        self.pop_scope();
    }

    fn rename_stat(&mut self, stat: &mut Stat) {
        match stat {
            Stat::Local { names, exprs } => {
                // RHS is evaluated in the *enclosing* scope, before
                // these new locals exist -- visit it first.
                exprs.iter_mut().for_each(|e| self.rename_expr(e));
                for n in names.iter_mut() {
                    *n = self.declare(n);
                }
            }
            Stat::Assign { targets, exprs } => {
                exprs.iter_mut().for_each(|e| self.rename_expr(e));
                targets.iter_mut().for_each(|e| self.rename_expr(e));
            }
            Stat::ExprStat(e) => self.rename_expr(e),
            Stat::Do(b) => self.rename_block(b),
            Stat::While { cond, body } => {
                self.rename_expr(cond);
                self.rename_block(body);
            }
            Stat::Repeat { body, cond } => {
                // `until` can see locals declared inside the repeat
                // body, so keep this scope open through the cond too
                // instead of delegating to rename_block.
                self.push_scope();
                for s in &mut body.stmts {
                    self.rename_stat(s);
                }
                self.rename_expr(cond);
                self.pop_scope();
            }
            Stat::If { arms, else_block } => {
                for (cond, body) in arms.iter_mut() {
                    self.rename_expr(cond);
                    self.rename_block(body);
                }
                if let Some(b) = else_block {
                    self.rename_block(b);
                }
            }
            Stat::NumericFor { var, start, stop, step, body } => {
                self.rename_expr(start);
                self.rename_expr(stop);
                if let Some(s) = step {
                    self.rename_expr(s);
                }
                self.push_scope();
                *var = self.declare(var);
                for s in &mut body.stmts {
                    self.rename_stat(s);
                }
                self.pop_scope();
            }
            Stat::GenericFor { names, exprs, body } => {
                exprs.iter_mut().for_each(|e| self.rename_expr(e));
                self.push_scope();
                for n in names.iter_mut() {
                    *n = self.declare(n);
                }
                for s in &mut body.stmts {
                    self.rename_stat(s);
                }
                self.pop_scope();
            }
            Stat::FunctionDecl { name, is_local, body } => {
                let has_method = name.method.is_some();
                if *is_local {
                    // visible inside its own body (recursion) and in
                    // the rest of the enclosing scope from here on
                    name.path[0] = self.declare(&name.path[0]);
                } else {
                    // path[0] is always a plain variable reference --
                    // local or global -- whether this is `function
                    // foo(...)`, `function t.f()`, or `function
                    // obj:method()`. Only path[1..] and the :method
                    // name itself are genuine table-field strings;
                    // those are never renamed (handled below).
                    if let Some(renamed) = self.resolve(&name.path[0]) {
                        name.path[0] = renamed;
                    }
                }
                // dotted paths beyond path[0] (`function t.f()`'s `f`)
                // and `:method` names are table fields, never renamed.

                self.push_scope();
                if has_method {
                    // Lua's `:` sugar always binds the first implicit
                    // parameter to the literal name "self" -- an
                    // identity mapping here means any `self` reference
                    // resolves to itself, correctly shadowing an
                    // unrelated outer local that happened to also be
                    // named "self" before renaming.
                    self.scopes.last_mut().unwrap().insert("self".to_string(), "self".to_string());
                    for p in body.params[1..].iter_mut() {
                        *p = self.declare(p);
                    }
                } else {
                    for p in body.params.iter_mut() {
                        *p = self.declare(p);
                    }
                }
                for s in &mut body.block.stmts {
                    self.rename_stat(s);
                }
                self.pop_scope();
            }
            Stat::Return(exprs) => exprs.iter_mut().for_each(|e| self.rename_expr(e)),
            Stat::Break | Stat::Label(_) | Stat::Goto(_) => {}
        }
    }

    fn rename_expr(&mut self, expr: &mut Expr) {
        match expr {
            Expr::Name(n) => {
                if let Some(renamed) = self.resolve(n) {
                    *n = renamed;
                }
                // unresolved => global, left untouched
            }
            Expr::Table(fields) => {
                for f in fields {
                    match f {
                        TableField::Keyed(k, v) => {
                            self.rename_expr(k);
                            self.rename_expr(v);
                        }
                        TableField::Named(_, v) => self.rename_expr(v),
                        TableField::Positional(v) => self.rename_expr(v),
                    }
                }
            }
            Expr::Index { obj, key } => {
                self.rename_expr(obj);
                self.rename_expr(key);
            }
            Expr::Call { func, args, .. } => {
                self.rename_expr(func);
                args.iter_mut().for_each(|a| self.rename_expr(a));
            }
            Expr::BinOp { lhs, rhs, .. } => {
                self.rename_expr(lhs);
                self.rename_expr(rhs);
            }
            Expr::UnOp { expr: inner, .. } => self.rename_expr(inner),
            Expr::Paren(inner) => self.rename_expr(inner),
            Expr::Function(body) => {
                self.push_scope();
                for p in body.params.iter_mut() {
                    *p = self.declare(p);
                }
                for s in &mut body.block.stmts {
                    self.rename_stat(s);
                }
                self.pop_scope();
            }
            Expr::Nil | Expr::True | Expr::False | Expr::Number(_) | Expr::Str(_) | Expr::Vararg => {}
        }
    }
}
