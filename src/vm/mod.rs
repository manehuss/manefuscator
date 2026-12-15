pub mod compiler;
pub mod runtime;

use crate::parser::ast::*;

/// Walks the program looking for function bodies eligible for
/// virtualization (see compiler.rs's module docs for the exact
/// subset supported -- no nested functions, no varargs, no
/// goto/label, a couple of narrow multi-return edge cases), replacing
/// each eligible one with a tiny shell that runs its logic through
/// the bytecode interpreter instead of plain Lua statements.
///
/// Returns whether anything was actually virtualized, so the caller
/// knows whether runtime::VM_PREAMBLE needs to be included in the
/// output at all.
///
/// The top-level chunk itself is never virtualized, only nested
/// function declarations/literals within it -- this sidesteps any
/// special-casing for top-level `...` script arguments.
pub fn virtualize(block: &mut Block) -> bool {
    let mut any = false;
    for stat in &mut block.stmts {
        virtualize_stat(stat, &mut any);
    }
    any
}

fn virtualize_stat(stat: &mut Stat, any: &mut bool) {
    match stat {
        Stat::FunctionDecl { body, .. } => {
            virtualize_block_inner(&mut body.block, any);
            try_replace_with_vm(body, any);
        }
        Stat::Do(b) => virtualize_block_inner(b, any),
        Stat::While { cond, body } => {
            virtualize_expr(cond, any);
            virtualize_block_inner(body, any);
        }
        Stat::Repeat { body, cond } => {
            virtualize_block_inner(body, any);
            virtualize_expr(cond, any);
        }
        Stat::If { arms, else_block } => {
            for (cond, b) in arms.iter_mut() {
                virtualize_expr(cond, any);
                virtualize_block_inner(b, any);
            }
            if let Some(b) = else_block {
                virtualize_block_inner(b, any);
            }
        }
        Stat::NumericFor { start, stop, step, body, .. } => {
            virtualize_expr(start, any);
            virtualize_expr(stop, any);
            if let Some(s) = step {
                virtualize_expr(s, any);
            }
            virtualize_block_inner(body, any);
        }
        Stat::GenericFor { exprs, body, .. } => {
            exprs.iter_mut().for_each(|e| virtualize_expr(e, any));
            virtualize_block_inner(body, any);
        }
        Stat::Local { exprs, .. } | Stat::Return(exprs) => {
            exprs.iter_mut().for_each(|e| virtualize_expr(e, any));
        }
        Stat::Assign { targets, exprs } => {
            targets.iter_mut().for_each(|e| virtualize_expr(e, any));
            exprs.iter_mut().for_each(|e| virtualize_expr(e, any));
        }
        Stat::ExprStat(e) => virtualize_expr(e, any),
        Stat::Break | Stat::Label(_) | Stat::Goto(_) => {}
    }
}

fn virtualize_block_inner(block: &mut Block, any: &mut bool) {
    for stat in &mut block.stmts {
        virtualize_stat(stat, any);
    }
}

fn virtualize_expr(expr: &mut Expr, any: &mut bool) {
    if let Expr::Function(body) = expr {
        virtualize_block_inner(&mut body.block, any);
        try_replace_with_vm(body, any);
    }
    match expr {
        Expr::Table(fields) => {
            for f in fields {
                match f {
                    TableField::Keyed(k, v) => {
                        virtualize_expr(k, any);
                        virtualize_expr(v, any);
                    }
                    TableField::Named(_, v) | TableField::Positional(v) => virtualize_expr(v, any),
                }
            }
        }
        Expr::Index { obj, key } => {
            virtualize_expr(obj, any);
            virtualize_expr(key, any);
        }
        Expr::Call { func, args, .. } => {
            virtualize_expr(func, any);
            args.iter_mut().for_each(|a| virtualize_expr(a, any));
        }
        Expr::BinOp { lhs, rhs, .. } => {
            virtualize_expr(lhs, any);
            virtualize_expr(rhs, any);
        }
        Expr::UnOp { expr: inner, .. } => virtualize_expr(inner, any),
        Expr::Paren(inner) => virtualize_expr(inner, any),
        _ => {}
    }
}

/// Attempts to compile `body`'s logic to bytecode; on success,
/// replaces its block with a one-statement shell that dispatches into
/// `__vmrun`. `body.params`/`body.is_vararg` are left untouched, so
/// the function is still a completely normal Lua closure from the
/// outside -- only its internal logic is virtualized.
fn try_replace_with_vm(body: &mut FuncBody, any: &mut bool) {
    if body.is_vararg {
        return; // no vararg support in v1
    }
    if let Some(bytecode_expr) = compiler::try_compile_function(&body.params, &body.block) {
        let args_table = Expr::Table(
            body.params.iter().cloned().map(Expr::Name).map(TableField::Positional).collect(),
        );
        let call = Expr::Call {
            func: Box::new(Expr::Name("__vmrun".to_string())),
            method: None,
            args: vec![bytecode_expr, args_table],
        };
        body.block = Block { stmts: vec![Stat::Return(vec![call])] };
        *any = true;
    }
}
