// Serializes the AST back into valid Lua 5.1 source text.
//
// Favors always-correct over pretty: binary/unary expressions are
// always fully parenthesized (never relies on the reader re-deriving
// precedence), and `t.field` is always emitted as `t["field"]`, which
// happens to read a bit more like obfuscated output anyway.

use crate::parser::ast::*;

pub fn emit_block(b: &Block) -> String {
    let mut out = String::new();
    for stat in &b.stmts {
        emit_stat(stat, &mut out);
        out.push(';');
    }
    out
}

fn emit_stat(s: &Stat, out: &mut String) {
    match s {
        Stat::Local { names, exprs } => {
            out.push_str("local ");
            out.push_str(&names.join(","));
            if !exprs.is_empty() {
                out.push('=');
                emit_exprlist(exprs, out);
            }
        }
        Stat::Assign { targets, exprs } => {
            emit_exprlist(targets, out);
            out.push('=');
            emit_exprlist(exprs, out);
        }
        Stat::ExprStat(e) => emit_expr(e, out),
        Stat::Do(b) => {
            out.push_str("do ");
            out.push_str(&emit_block(b));
            out.push_str(" end");
        }
        Stat::While { cond, body } => {
            out.push_str("while ");
            emit_expr(cond, out);
            out.push_str(" do ");
            out.push_str(&emit_block(body));
            out.push_str(" end");
        }
        Stat::Repeat { body, cond } => {
            out.push_str("repeat ");
            out.push_str(&emit_block(body));
            out.push_str(" until ");
            emit_expr(cond, out);
        }
        Stat::If { arms, else_block } => {
            for (i, (cond, body)) in arms.iter().enumerate() {
                out.push_str(if i == 0 { "if " } else { "elseif " });
                emit_expr(cond, out);
                out.push_str(" then ");
                out.push_str(&emit_block(body));
                out.push(' ');
            }
            if let Some(b) = else_block {
                out.push_str("else ");
                out.push_str(&emit_block(b));
                out.push(' ');
            }
            out.push_str("end");
        }
        Stat::NumericFor { var, start, stop, step, body } => {
            out.push_str("for ");
            out.push_str(var);
            out.push('=');
            emit_expr(start, out);
            out.push(',');
            emit_expr(stop, out);
            if let Some(s) = step {
                out.push(',');
                emit_expr(s, out);
            }
            out.push_str(" do ");
            out.push_str(&emit_block(body));
            out.push_str(" end");
        }
        Stat::GenericFor { names, exprs, body } => {
            out.push_str("for ");
            out.push_str(&names.join(","));
            out.push_str(" in ");
            emit_exprlist(exprs, out);
            out.push_str(" do ");
            out.push_str(&emit_block(body));
            out.push_str(" end");
        }
        Stat::FunctionDecl { name, is_local, body } => {
            if *is_local {
                out.push_str("local function ");
                out.push_str(&name.path.join("."));
            } else {
                out.push_str("function ");
                out.push_str(&name.path.join("."));
                if let Some(m) = &name.method {
                    out.push(':');
                    out.push_str(m);
                }
            }
            out.push('(');
            // the leading `self` param is implicit in `:` syntax, so skip it here
            let params: &[String] = if name.method.is_some() { &body.params[1..] } else { &body.params[..] };
            out.push_str(&params.join(","));
            if body.is_vararg {
                if !params.is_empty() {
                    out.push(',');
                }
                out.push_str("...");
            }
            out.push_str(") ");
            out.push_str(&emit_block(&body.block));
            out.push_str(" end");
        }
        Stat::Return(exprs) => {
            out.push_str("return ");
            emit_exprlist(exprs, out);
        }
        Stat::Break => out.push_str("break"),
        Stat::Label(n) => {
            out.push_str("::");
            out.push_str(n);
            out.push_str("::");
        }
        Stat::Goto(n) => {
            out.push_str("goto ");
            out.push_str(n);
        }
    }
}

fn emit_exprlist(exprs: &[Expr], out: &mut String) {
    for (i, e) in exprs.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        emit_expr(e, out);
    }
}

fn emit_expr(e: &Expr, out: &mut String) {
    match e {
        Expr::Nil => out.push_str("nil"),
        Expr::True => out.push_str("true"),
        Expr::False => out.push_str("false"),
        Expr::Number(n) => out.push_str(&format_number(*n)),
        Expr::Str(s) => {
            out.push('"');
            out.push_str(&escape_str(s));
            out.push('"');
        }
        Expr::Vararg => out.push_str("..."),
        Expr::Function(body) => {
            out.push_str("function(");
            out.push_str(&body.params.join(","));
            if body.is_vararg {
                if !body.params.is_empty() {
                    out.push(',');
                }
                out.push_str("...");
            }
            out.push_str(") ");
            out.push_str(&emit_block(&body.block));
            out.push_str(" end");
        }
        Expr::Table(fields) => {
            out.push('{');
            for (i, f) in fields.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                match f {
                    TableField::Keyed(k, v) => {
                        out.push('[');
                        emit_expr(k, out);
                        out.push_str("]=");
                        emit_expr(v, out);
                    }
                    TableField::Named(n, v) => {
                        out.push_str(n);
                        out.push('=');
                        emit_expr(v, out);
                    }
                    TableField::Positional(v) => emit_expr(v, out),
                }
            }
            out.push('}');
        }
        Expr::Name(n) => out.push_str(n),
        Expr::Index { obj, key } => {
            emit_expr(obj, out);
            out.push('[');
            emit_expr(key, out);
            out.push(']');
        }
        Expr::Call { func, method, args } => {
            emit_expr(func, out);
            if let Some(m) = method {
                out.push(':');
                out.push_str(m);
            }
            out.push('(');
            emit_exprlist(args, out);
            out.push(')');
        }
        Expr::BinOp { op, lhs, rhs } => {
            out.push('(');
            emit_expr(lhs, out);
            out.push_str(binop_str(*op));
            emit_expr(rhs, out);
            out.push(')');
        }
        Expr::UnOp { op, expr } => {
            out.push('(');
            out.push_str(unop_str(*op));
            emit_expr(expr, out);
            out.push(')');
        }
        Expr::Paren(inner) => {
            out.push('(');
            emit_expr(inner, out);
            out.push(')');
        }
    }
}

fn format_number(n: f64) -> String {
    let s = if n.fract() == 0.0 && n.abs() < 1e15 {
        format!("{}", n as i64)
    } else {
        format!("{}", n)
    };
    // A bare negative literal right after a '-' operator (e.g. "x--5")
    // would read as "--" to Lua's lexer, starting a comment that eats
    // the rest of the line. Parenthesizing it means a '-' is always
    // followed by '(' here, never by another '-'.
    if s.starts_with('-') {
        format!("({})", s)
    } else {
        s
    }
}

fn escape_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            _ => out.push(c),
        }
    }
    out
}

fn binop_str(op: BinOp) -> &'static str {
    use BinOp::*;
    match op {
        Add => "+",
        Sub => "-",
        Mul => "*",
        Div => "/",
        Mod => "%",
        Pow => "^",
        // spaces are required: an unspaced ".." next to a number literal
        // (e.g. "1..2") gets mis-lexed by Lua as "1." then ".2" (two
        // number tokens) rather than NUMBER ".." NUMBER.
        Concat => " .. ",
        Eq => "==",
        NotEq => "~=",
        Less => "<",
        LessEq => "<=",
        Greater => ">",
        GreaterEq => ">=",
        And => " and ",
        Or => " or ",
    }
}

fn unop_str(op: UnOp) -> &'static str {
    match op {
        UnOp::Neg => "-",
        UnOp::Not => "not ",
        UnOp::Len => "#",
    }
}
