// Control-flow flattening: turns a block's sequential statements into
// a `while true do if __st==1 then ... elseif __st==2 then ... end end`
// dispatcher, so the real execution order isn't visible from reading
// the statement list top to bottom.
//
// Correctness traps this specifically guards against:
//
// 1. Scoping: each `if __st==K then ... end` arm is its own lexical
//    block in Lua, so a `local x` declared in one arm is NOT visible
//    to a later arm, even though at runtime the arms "run in sequence"
//    via the state variable. Any `local` found at the top level of a
//    block being flattened is hoisted to a single `local a,b,c` before
//    the dispatcher, and the original declaration becomes a plain
//    assignment to the now-already-declared variable.
//
// 2. break: flattening wraps the block in a brand new `while true do`
//    loop, so a bare `break` inside a case would incorrectly exit
//    *that* synthetic loop instead of whatever real loop the original
//    break targeted. Direct breaks (descending into nested if/do,
//    which share this loop's break scope, but never into a nested
//    loop or function, which don't) are rewritten to set a flag and
//    then break the synthetic loop; right after the dispatcher, `if
//    flag then break end` re-raises a real break to keep propagating
//    outward. This composes correctly across nested flattening levels.
//
// 3. Lua 5.1 requires BOTH `return` and `break` to be the absolute
//    last statement in their block -- nothing may follow either, not
//    even each other. The last case's injected exit-break must only
//    be added when the original final statement doesn't already
//    terminate the block on its own (i.e. isn't itself a return or
//    break), or we'd emit invalid "return x;break;".
//
// Blocks containing `goto`/`::label::` are left untouched entirely --
// flattening would scramble jump targets in ways this pass doesn't
// attempt to reason about.

use crate::parser::ast::*;

pub struct Flattener {
    counter: u64,
}

impl Flattener {
    pub fn new() -> Self {
        Flattener { counter: 0 }
    }

    fn fresh(&mut self, prefix: &str) -> String {
        let n = self.counter;
        self.counter += 1;
        format!("{}{}", prefix, n)
    }

    /// Flattens every nested block in the program (loop bodies, if
    /// bodies, function bodies) but deliberately leaves the top-level
    /// chunk's own statement sequence alone. Flattening the chunk
    /// itself would trap every top-level `local function` declaration
    /// inside its own if-branch scope -- hoisting only accounts for
    /// `local` variable declarations, not function declarations, so a
    /// later top-level statement calling an earlier top-level function
    /// would fail to resolve it. The top-level sequence isn't where
    /// the obfuscation value is anyway; the interesting control flow
    /// lives inside the functions, which this still fully flattens.
    pub fn flatten_chunk(&mut self, block: &mut Block) {
        for stat in &mut block.stmts {
            self.flatten_nested(stat);
        }
    }

    fn flatten_block(&mut self, block: &mut Block) {
        // Flatten children first (innermost-out); each nested block
        // handles its own direct breaks/locals independently before
        // we ever look at what's left at this level.
        for stat in &mut block.stmts {
            self.flatten_nested(stat);
        }

        if contains_goto_or_label(&block.stmts) {
            return;
        }
        if block.stmts.len() < 2 {
            return;
        }

        let state_var = self.fresh("__st");
        let flag_var = self.fresh("__brk");
        let mut used_flag = false;
        let mut hoisted: Vec<String> = Vec::new();

        let total = block.stmts.len();
        let old_stmts = std::mem::take(&mut block.stmts);
        let mut cases: Vec<(Expr, Block)> = Vec::with_capacity(total);

        for (i, mut stmt) in old_stmts.into_iter().enumerate() {
            // Hoist top-level locals so they stay visible to later
            // cases (see trap #1 above).
            if let Stat::Local { names, exprs } = stmt {
                hoisted.extend(names.iter().cloned());
                stmt = Stat::Assign {
                    targets: names.into_iter().map(Expr::Name).collect(),
                    exprs,
                };
            }

            // Lua 5.1 requires return/break to be the absolute last
            // statement in their block -- if the original final
            // statement already terminates the block on its own, we
            // must not follow it with anything, not even our own
            // exit-break (checked before rewrite_breaks, since that
            // would wrap a bare Break in a Do-block, changing the shape).
            let already_terminates = matches!(stmt, Stat::Return(_) | Stat::Break);

            if rewrite_breaks(&mut stmt, &flag_var) {
                used_flag = true;
            }

            let mut case_stmts = vec![stmt];
            if i + 1 < total {
                case_stmts.push(Stat::Assign {
                    targets: vec![Expr::Name(state_var.clone())],
                    exprs: vec![Expr::Number((i + 2) as f64)],
                });
            } else if !already_terminates {
                case_stmts.push(Stat::Break);
            }

            cases.push((
                Expr::BinOp {
                    op: BinOp::Eq,
                    lhs: Box::new(Expr::Name(state_var.clone())),
                    rhs: Box::new(Expr::Number((i + 1) as f64)),
                },
                Block { stmts: case_stmts },
            ));
        }

        let dispatcher = Stat::While {
            cond: Expr::True,
            body: Block {
                stmts: vec![Stat::If { arms: cases, else_block: None }],
            },
        };

        let mut new_stmts = Vec::new();
        if !hoisted.is_empty() {
            new_stmts.push(Stat::Local { names: hoisted, exprs: Vec::new() });
        }
        new_stmts.push(Stat::Local { names: vec![state_var], exprs: vec![Expr::Number(1.0)] });
        if used_flag {
            new_stmts.push(Stat::Local { names: vec![flag_var.clone()], exprs: vec![Expr::False] });
        }
        new_stmts.push(dispatcher);
        if used_flag {
            new_stmts.push(Stat::If {
                arms: vec![(Expr::Name(flag_var), Block { stmts: vec![Stat::Break] })],
                else_block: None,
            });
        }

        block.stmts = new_stmts;
    }

    fn flatten_nested(&mut self, stat: &mut Stat) {
        match stat {
            Stat::Local { exprs, .. } => exprs.iter_mut().for_each(|e| self.flatten_expr(e)),
            Stat::Assign { targets, exprs } => {
                targets.iter_mut().for_each(|e| self.flatten_expr(e));
                exprs.iter_mut().for_each(|e| self.flatten_expr(e));
            }
            Stat::ExprStat(e) => self.flatten_expr(e),
            Stat::Do(b) => self.flatten_block(b),
            Stat::While { cond, body } => {
                self.flatten_expr(cond);
                self.flatten_block(body);
            }
            Stat::Repeat { body, cond } => {
                self.flatten_block(body);
                self.flatten_expr(cond);
            }
            Stat::If { arms, else_block } => {
                for (cond, b) in arms.iter_mut() {
                    self.flatten_expr(cond);
                    self.flatten_block(b);
                }
                if let Some(b) = else_block {
                    self.flatten_block(b);
                }
            }
            Stat::NumericFor { start, stop, step, body, .. } => {
                self.flatten_expr(start);
                self.flatten_expr(stop);
                if let Some(s) = step {
                    self.flatten_expr(s);
                }
                self.flatten_block(body);
            }
            Stat::GenericFor { exprs, body, .. } => {
                exprs.iter_mut().for_each(|e| self.flatten_expr(e));
                self.flatten_block(body);
            }
            Stat::FunctionDecl { body, .. } => self.flatten_block(&mut body.block),
            Stat::Return(exprs) => exprs.iter_mut().for_each(|e| self.flatten_expr(e)),
            Stat::Break | Stat::Label(_) | Stat::Goto(_) => {}
        }
    }

    fn flatten_expr(&mut self, expr: &mut Expr) {
        match expr {
            Expr::Function(body) => self.flatten_block(&mut body.block),
            Expr::Table(fields) => {
                for f in fields {
                    match f {
                        TableField::Keyed(k, v) => {
                            self.flatten_expr(k);
                            self.flatten_expr(v);
                        }
                        TableField::Named(_, v) => self.flatten_expr(v),
                        TableField::Positional(v) => self.flatten_expr(v),
                    }
                }
            }
            Expr::Index { obj, key } => {
                self.flatten_expr(obj);
                self.flatten_expr(key);
            }
            Expr::Call { func, args, .. } => {
                self.flatten_expr(func);
                args.iter_mut().for_each(|a| self.flatten_expr(a));
            }
            Expr::BinOp { lhs, rhs, .. } => {
                self.flatten_expr(lhs);
                self.flatten_expr(rhs);
            }
            Expr::UnOp { expr: inner, .. } => self.flatten_expr(inner),
            Expr::Paren(inner) => self.flatten_expr(inner),
            Expr::Nil | Expr::True | Expr::False | Expr::Number(_) | Expr::Str(_) | Expr::Vararg | Expr::Name(_) => {}
        }
    }
}

fn contains_goto_or_label(stmts: &[Stat]) -> bool {
    stmts.iter().any(|s| match s {
        Stat::Label(_) | Stat::Goto(_) => true,
        Stat::Do(b) => contains_goto_or_label(&b.stmts),
        Stat::If { arms, else_block } => {
            arms.iter().any(|(_, b)| contains_goto_or_label(&b.stmts))
                || else_block.as_ref().map_or(false, |b| contains_goto_or_label(&b.stmts))
        }
        _ => false,
    })
}

/// Rewrites every direct `break` in `stmt` (descending into nested
/// if/do, which share this loop's break scope, but never into a
/// nested loop or function body, which have their own) into
/// "set flag; break". Returns whether any rewrite happened.
fn rewrite_breaks(stmt: &mut Stat, flag: &str) -> bool {
    match stmt {
        Stat::Break => {
            *stmt = Stat::Do(Block {
                stmts: vec![
                    Stat::Assign { targets: vec![Expr::Name(flag.to_string())], exprs: vec![Expr::True] },
                    Stat::Break,
                ],
            });
            true
        }
        Stat::Do(b) => rewrite_breaks_in_block(b, flag),
        Stat::If { arms, else_block } => {
            let mut used = false;
            for (_, b) in arms.iter_mut() {
                used |= rewrite_breaks_in_block(b, flag);
            }
            if let Some(b) = else_block {
                used |= rewrite_breaks_in_block(b, flag);
            }
            used
        }
        _ => false,
    }
}

fn rewrite_breaks_in_block(block: &mut Block, flag: &str) -> bool {
    let mut used = false;
    for s in &mut block.stmts {
        used |= rewrite_breaks(s, flag);
    }
    used
}
