// Compiles a single function body (no nested functions, no varargs,
// no goto/label -- see mod.rs for the exact eligibility rules) into a
// flat list of stack-machine instructions.
//
// Internal representation (`RInstr`) uses real jump-target indices,
// resolved via backpatching as blocks are compiled; `to_bytecode_expr`
// converts the finished list into an `ast::Expr::Table` of
// `{"OPNAME", operand...}` rows -- real AST nodes, so the existing
// string-encryption and number-mangling passes sweep over the
// bytecode's own constants and indices for free when they run later
// in the pipeline.

use crate::parser::ast::*;
use std::collections::HashMap;

#[derive(Debug, Clone)]
pub enum RInstr {
    PushNil,
    PushTrue,
    PushFalse,
    PushNum(f64),
    PushStr(String),
    GetLocal(u32),
    SetLocal(u32),
    GetGlobal(String),
    SetGlobal(String),
    NewTable,
    SetIndexKeep, // pops key, value (pushed in that order); table stays
    GetIndex,     // pops key, obj; pushes value
    BinOp(&'static str),
    UnOp(&'static str),
    Call(u32, u32),              // nargs, nresults
    MethodCall(String, u32, u32), // method name, nargs, nresults
    Jump(usize),
    JumpIfFalse(usize),
    JumpIfTrue(usize),
    Pop,
    Dup,
    Return(u32),
    ReturnCall(u32), // nargs; forwards ALL of the callee's results
}

pub struct FuncCompiler {
    instrs: Vec<RInstr>,
    locals: HashMap<String, u32>,
    next_slot: u32,
    loop_exit_stack: Vec<Vec<usize>>,
    bailed: bool,
}

impl FuncCompiler {
    fn new() -> Self {
        FuncCompiler {
            instrs: Vec::new(),
            locals: HashMap::new(),
            next_slot: 1,
            loop_exit_stack: Vec::new(),
            bailed: false,
        }
    }

    fn alloc_named_slot(&mut self, name: &str) -> u32 {
        let slot = self.next_slot;
        self.next_slot += 1;
        self.locals.insert(name.to_string(), slot);
        slot
    }

    fn alloc_anon_slot(&mut self) -> u32 {
        let slot = self.next_slot;
        self.next_slot += 1;
        slot
    }

    fn patch(&mut self, idx: usize, target: usize) {
        match &mut self.instrs[idx] {
            RInstr::Jump(t) | RInstr::JumpIfFalse(t) | RInstr::JumpIfTrue(t) => *t = target,
            _ => unreachable!("patch() called on a non-jump instruction"),
        }
    }

    fn bail(&mut self) -> bool {
        self.bailed = true;
        false
    }

    // ---- blocks & statements ----

    fn compile_block(&mut self, block: &Block) -> bool {
        for stat in &block.stmts {
            if !self.compile_stat(stat) {
                return false;
            }
        }
        true
    }

    fn compile_stat(&mut self, stat: &Stat) -> bool {
        match stat {
            Stat::Local { names, exprs } => self.compile_local(names, exprs),
            Stat::Assign { targets, exprs } => self.compile_assign(targets, exprs),
            Stat::ExprStat(e) => self.compile_call_stmt(e),
            Stat::Do(b) => self.compile_block(b),
            Stat::While { cond, body } => self.compile_while(cond, body),
            Stat::Repeat { body, cond } => self.compile_repeat(body, cond),
            Stat::If { arms, else_block } => self.compile_if(arms, else_block),
            Stat::NumericFor { var, start, stop, step, body } => {
                self.compile_numeric_for(var, start, stop, step.as_ref(), body)
            }
            Stat::GenericFor { names, exprs, body } => self.compile_generic_for(names, exprs, body),
            Stat::Return(exprs) => self.compile_return(exprs),
            Stat::Break => {
                if self.loop_exit_stack.is_empty() {
                    return self.bail(); // malformed break outside a loop -- shouldn't parse, but be safe
                }
                let idx = self.instrs.len();
                self.instrs.push(RInstr::Jump(usize::MAX));
                self.loop_exit_stack.last_mut().unwrap().push(idx);
                true
            }
            // no nested functions, no goto/label in v1
            Stat::FunctionDecl { .. } | Stat::Label(_) | Stat::Goto(_) => self.bail(),
        }
    }

    fn compile_local(&mut self, names: &[String], exprs: &[Expr]) -> bool {
        let n_targets = names.len();
        if exprs.is_empty() {
            for _ in 0..n_targets {
                self.instrs.push(RInstr::PushNil);
            }
        } else {
            let last_idx = exprs.len() - 1;
            // keep the "earlier exprs vs target count" bookkeeping simple;
            // bail on the rare case of more non-tail exprs than targets.
            if last_idx > n_targets {
                return self.bail();
            }
            for e in &exprs[..last_idx] {
                if !self.compile_expr(e) {
                    return false;
                }
            }
            let remaining_needed = n_targets.saturating_sub(last_idx) as u32;
            if !self.compile_tail_expr(&exprs[last_idx], remaining_needed) {
                return false;
            }
        }
        let mut slots = Vec::with_capacity(n_targets);
        for nm in names {
            slots.push(self.alloc_named_slot(nm));
        }
        for &slot in slots.iter().rev() {
            self.instrs.push(RInstr::SetLocal(slot));
        }
        true
    }

    /// Compiles the final expression of an exprlist that needs to
    /// produce exactly `needed` values (0 is valid -- the expression
    /// is still evaluated for side effects, its value(s) just discarded).
    fn compile_tail_expr(&mut self, e: &Expr, needed: u32) -> bool {
        match e {
            Expr::Call { func, method, args } => {
                if !self.compile_expr(func) {
                    return false;
                }
                let nargs = match self.compile_call_args(args) {
                    Some(n) => n,
                    None => return false,
                };
                if let Some(m) = method {
                    self.instrs.push(RInstr::MethodCall(m.clone(), nargs, needed));
                } else {
                    self.instrs.push(RInstr::Call(nargs, needed));
                }
                true
            }
            _ => {
                if !self.compile_expr(e) {
                    return false;
                }
                if needed == 0 {
                    self.instrs.push(RInstr::Pop);
                } else {
                    for _ in 1..needed {
                        self.instrs.push(RInstr::PushNil);
                    }
                }
                true
            }
        }
    }

    fn compile_assign(&mut self, targets: &[Expr], exprs: &[Expr]) -> bool {
        // Multi-target assignment needs careful ordering (Lua evaluates
        // all RHS values before any assignment happens) that a simple
        // stack machine can't express cleanly without a scratch slot
        // per target; v1 keeps this correct by only supporting the
        // single-target case.
        if targets.len() != 1 || exprs.len() != 1 {
            return self.bail();
        }
        match &targets[0] {
            Expr::Name(n) => {
                if !self.compile_expr(&exprs[0]) {
                    return false;
                }
                if let Some(&slot) = self.locals.get(n) {
                    self.instrs.push(RInstr::SetLocal(slot));
                } else if is_renamed_local_name(n) {
                    return self.bail(); // upvalue write, unsupported in v1
                } else {
                    self.instrs.push(RInstr::SetGlobal(n.clone()));
                }
                true
            }
            Expr::Index { obj, key } => {
                // table, key, value pushed in source order to match
                // SetIndexKeep's expected stack layout (value on top).
                if !self.compile_expr(obj) {
                    return false;
                }
                if !self.compile_expr(key) {
                    return false;
                }
                if !self.compile_expr(&exprs[0]) {
                    return false;
                }
                self.instrs.push(RInstr::SetIndexKeep);
                self.instrs.push(RInstr::Pop); // discard the table, statement context doesn't need it
                true
            }
            _ => self.bail(),
        }
    }

    fn compile_call_stmt(&mut self, e: &Expr) -> bool {
        match e {
            Expr::Call { func, method, args } => {
                if !self.compile_expr(func) {
                    return false;
                }
                let nargs = match self.compile_call_args(args) {
                    Some(n) => n,
                    None => return false,
                };
                if let Some(m) = method {
                    self.instrs.push(RInstr::MethodCall(m.clone(), nargs, 0));
                } else {
                    self.instrs.push(RInstr::Call(nargs, 0));
                }
                true
            }
            _ => self.bail(), // the parser only ever produces ExprStat(Call), but stay safe
        }
    }

    fn compile_if(&mut self, arms: &[(Expr, Block)], else_block: &Option<Block>) -> bool {
        let mut end_jumps = Vec::new();
        for (cond, body) in arms {
            if !self.compile_expr(cond) {
                return false;
            }
            let jf_idx = self.instrs.len();
            self.instrs.push(RInstr::JumpIfFalse(usize::MAX));
            if !self.compile_block(body) {
                return false;
            }
            let j_idx = self.instrs.len();
            self.instrs.push(RInstr::Jump(usize::MAX));
            end_jumps.push(j_idx);
            let next_arm_start = self.instrs.len();
            self.patch(jf_idx, next_arm_start);
        }
        if let Some(b) = else_block {
            if !self.compile_block(b) {
                return false;
            }
        }
        let end = self.instrs.len();
        for idx in end_jumps {
            self.patch(idx, end);
        }
        true
    }

    fn compile_while(&mut self, cond: &Expr, body: &Block) -> bool {
        let loop_start = self.instrs.len();
        if !self.compile_expr(cond) {
            return false;
        }
        let jf_idx = self.instrs.len();
        self.instrs.push(RInstr::JumpIfFalse(usize::MAX));
        self.loop_exit_stack.push(Vec::new());
        if !self.compile_block(body) {
            self.loop_exit_stack.pop();
            return false;
        }
        self.instrs.push(RInstr::Jump(loop_start));
        let end = self.instrs.len();
        self.patch(jf_idx, end);
        let exits = self.loop_exit_stack.pop().unwrap();
        for idx in exits {
            self.patch(idx, end);
        }
        true
    }

    fn compile_repeat(&mut self, body: &Block, cond: &Expr) -> bool {
        let loop_start = self.instrs.len();
        self.loop_exit_stack.push(Vec::new());
        if !self.compile_block(body) {
            self.loop_exit_stack.pop();
            return false;
        }
        if !self.compile_expr(cond) {
            self.loop_exit_stack.pop();
            return false;
        }
        // cond false -> loop again; cond true -> fall through (exit)
        self.instrs.push(RInstr::JumpIfFalse(loop_start));
        let end = self.instrs.len();
        let exits = self.loop_exit_stack.pop().unwrap();
        for idx in exits {
            self.patch(idx, end);
        }
        true
    }

    fn compile_numeric_for(&mut self, var: &str, start: &Expr, stop: &Expr, step: Option<&Expr>, body: &Block) -> bool {
        if !self.compile_expr(start) {
            return false;
        }
        let var_slot = self.alloc_named_slot(var);
        self.instrs.push(RInstr::SetLocal(var_slot));

        if !self.compile_expr(stop) {
            return false;
        }
        let stop_slot = self.alloc_anon_slot();
        self.instrs.push(RInstr::SetLocal(stop_slot));

        match step {
            Some(s) => {
                if !self.compile_expr(s) {
                    return false;
                }
            }
            None => self.instrs.push(RInstr::PushNum(1.0)),
        }
        let step_slot = self.alloc_anon_slot();
        self.instrs.push(RInstr::SetLocal(step_slot));

        let loop_start = self.instrs.len();
        // direction-aware bound check: (step>0 and var<=stop) or (step<=0 and var>=stop)
        self.instrs.push(RInstr::GetLocal(step_slot));
        self.instrs.push(RInstr::PushNum(0.0));
        self.instrs.push(RInstr::BinOp(">"));
        let jf_pos = self.instrs.len();
        self.instrs.push(RInstr::JumpIfFalse(usize::MAX));
        self.instrs.push(RInstr::GetLocal(var_slot));
        self.instrs.push(RInstr::GetLocal(stop_slot));
        self.instrs.push(RInstr::BinOp("<="));
        let j_after = self.instrs.len();
        self.instrs.push(RInstr::Jump(usize::MAX));
        let neg_branch = self.instrs.len();
        self.patch(jf_pos, neg_branch);
        self.instrs.push(RInstr::GetLocal(var_slot));
        self.instrs.push(RInstr::GetLocal(stop_slot));
        self.instrs.push(RInstr::BinOp(">="));
        let after_cond = self.instrs.len();
        self.patch(j_after, after_cond);

        let exit_jf = self.instrs.len();
        self.instrs.push(RInstr::JumpIfFalse(usize::MAX));

        self.loop_exit_stack.push(Vec::new());
        if !self.compile_block(body) {
            self.loop_exit_stack.pop();
            return false;
        }

        self.instrs.push(RInstr::GetLocal(var_slot));
        self.instrs.push(RInstr::GetLocal(step_slot));
        self.instrs.push(RInstr::BinOp("+"));
        self.instrs.push(RInstr::SetLocal(var_slot));
        self.instrs.push(RInstr::Jump(loop_start));

        let end = self.instrs.len();
        self.patch(exit_jf, end);
        let exits = self.loop_exit_stack.pop().unwrap();
        for idx in exits {
            self.patch(idx, end);
        }
        true
    }

    fn compile_generic_for(&mut self, names: &[String], exprs: &[Expr], body: &Block) -> bool {
        if !self.compile_exprlist_exact(exprs, 3) {
            return false;
        }
        // popped in reverse: control var (3rd), state (2nd), iterator fn (1st)
        let var_ctrl_slot = self.alloc_anon_slot();
        self.instrs.push(RInstr::SetLocal(var_ctrl_slot));
        let s_slot = self.alloc_anon_slot();
        self.instrs.push(RInstr::SetLocal(s_slot));
        let f_slot = self.alloc_anon_slot();
        self.instrs.push(RInstr::SetLocal(f_slot));

        let name_slots: Vec<u32> = names.iter().map(|n| self.alloc_named_slot(n)).collect();

        let loop_start = self.instrs.len();
        self.instrs.push(RInstr::GetLocal(f_slot));
        self.instrs.push(RInstr::GetLocal(s_slot));
        self.instrs.push(RInstr::GetLocal(var_ctrl_slot));
        self.instrs.push(RInstr::Call(2, name_slots.len() as u32));
        for &slot in name_slots.iter().rev() {
            self.instrs.push(RInstr::SetLocal(slot));
        }

        // stop iff the first returned value is exactly nil (not merely falsy --
        // Lua's generic-for specifically checks for nil, so `false` must NOT stop it)
        self.instrs.push(RInstr::GetLocal(name_slots[0]));
        self.instrs.push(RInstr::PushNil);
        self.instrs.push(RInstr::BinOp("=="));
        let exit_jt = self.instrs.len();
        self.instrs.push(RInstr::JumpIfTrue(usize::MAX));

        self.instrs.push(RInstr::GetLocal(name_slots[0]));
        self.instrs.push(RInstr::SetLocal(var_ctrl_slot));

        self.loop_exit_stack.push(Vec::new());
        if !self.compile_block(body) {
            self.loop_exit_stack.pop();
            return false;
        }
        self.instrs.push(RInstr::Jump(loop_start));

        let end = self.instrs.len();
        self.patch(exit_jt, end);
        let exits = self.loop_exit_stack.pop().unwrap();
        for idx in exits {
            self.patch(idx, end);
        }
        true
    }

    fn compile_return(&mut self, exprs: &[Expr]) -> bool {
        match exprs.len() {
            0 => {
                self.instrs.push(RInstr::Return(0));
                true
            }
            1 => {
                if let Expr::Call { func, method, args } = &exprs[0] {
                    if method.is_some() {
                        // method-call tail-return forwarding not supported in v1
                        return self.bail();
                    }
                    if !self.compile_expr(func) {
                        return false;
                    }
                    let nargs = match self.compile_call_args(args) {
                        Some(n) => n,
                        None => return false,
                    };
                    self.instrs.push(RInstr::ReturnCall(nargs));
                } else {
                    if !self.compile_expr(&exprs[0]) {
                        return false;
                    }
                    self.instrs.push(RInstr::Return(1));
                }
                true
            }
            n => {
                // a bare call as the LAST of several return exprs would need
                // full forwarding, which Return(n) can't express -- bail.
                if matches!(&exprs[n - 1], Expr::Call { .. }) {
                    return self.bail();
                }
                for e in exprs {
                    if !self.compile_expr(e) {
                        return false;
                    }
                }
                self.instrs.push(RInstr::Return(n as u32));
                true
            }
        }
    }

    /// Compiles an exprlist to produce exactly `needed` values total,
    /// applying Lua's "only the last expression expands" rule.
    fn compile_exprlist_exact(&mut self, exprs: &[Expr], needed: u32) -> bool {
        if exprs.is_empty() {
            for _ in 0..needed {
                self.instrs.push(RInstr::PushNil);
            }
            return true;
        }
        let last_idx = exprs.len() - 1;
        if last_idx as u32 > needed {
            return self.bail();
        }
        for e in &exprs[..last_idx] {
            if !self.compile_expr(e) {
                return false;
            }
        }
        let remaining = needed - last_idx as u32;
        self.compile_tail_expr(&exprs[last_idx], remaining)
    }

    // ---- expressions (always push exactly 1 value) ----

    fn compile_expr(&mut self, e: &Expr) -> bool {
        match e {
            Expr::Nil => {
                self.instrs.push(RInstr::PushNil);
                true
            }
            Expr::True => {
                self.instrs.push(RInstr::PushTrue);
                true
            }
            Expr::False => {
                self.instrs.push(RInstr::PushFalse);
                true
            }
            Expr::Number(n) => {
                self.instrs.push(RInstr::PushNum(*n));
                true
            }
            Expr::Str(s) => {
                self.instrs.push(RInstr::PushStr(s.clone()));
                true
            }
            Expr::Vararg => self.bail(), // no vararg support in v1
            Expr::Function(_) => self.bail(), // no nested functions in v1
            Expr::Name(n) => {
                if let Some(&slot) = self.locals.get(n) {
                    self.instrs.push(RInstr::GetLocal(slot));
                } else if is_renamed_local_name(n) {
                    // looks like one of our own renamed locals, but isn't
                    // declared in THIS function -- an upvalue reference,
                    // which v1 doesn't support capturing.
                    return self.bail();
                } else {
                    self.instrs.push(RInstr::GetGlobal(n.clone()));
                }
                true
            }
            Expr::Index { obj, key } => {
                if !self.compile_expr(obj) {
                    return false;
                }
                if !self.compile_expr(key) {
                    return false;
                }
                self.instrs.push(RInstr::GetIndex);
                true
            }
            Expr::Table(fields) => self.compile_table(fields),
            Expr::Call { func, method, args } => {
                if !self.compile_expr(func) {
                    return false;
                }
                let nargs = match self.compile_call_args(args) {
                    Some(n) => n,
                    None => return false,
                };
                if let Some(m) = method {
                    self.instrs.push(RInstr::MethodCall(m.clone(), nargs, 1));
                } else {
                    self.instrs.push(RInstr::Call(nargs, 1));
                }
                true
            }
            Expr::BinOp { op, lhs, rhs } => self.compile_binop(*op, lhs, rhs),
            Expr::UnOp { op, expr } => {
                if !self.compile_expr(expr) {
                    return false;
                }
                self.instrs.push(RInstr::UnOp(unop_symbol(*op)));
                true
            }
            Expr::Paren(inner) => self.compile_expr(inner), // parens already truncate to 1, which compile_expr always does anyway
        }
    }

    fn compile_binop(&mut self, op: BinOp, lhs: &Expr, rhs: &Expr) -> bool {
        match op {
            BinOp::And => {
                if !self.compile_expr(lhs) {
                    return false;
                }
                self.instrs.push(RInstr::Dup);
                let jf = self.instrs.len();
                self.instrs.push(RInstr::JumpIfFalse(usize::MAX));
                self.instrs.push(RInstr::Pop);
                if !self.compile_expr(rhs) {
                    return false;
                }
                let end = self.instrs.len();
                self.patch(jf, end);
                true
            }
            BinOp::Or => {
                if !self.compile_expr(lhs) {
                    return false;
                }
                self.instrs.push(RInstr::Dup);
                let jt = self.instrs.len();
                self.instrs.push(RInstr::JumpIfTrue(usize::MAX));
                self.instrs.push(RInstr::Pop);
                if !self.compile_expr(rhs) {
                    return false;
                }
                let end = self.instrs.len();
                self.patch(jt, end);
                true
            }
            _ => {
                if !self.compile_expr(lhs) {
                    return false;
                }
                if !self.compile_expr(rhs) {
                    return false;
                }
                self.instrs.push(RInstr::BinOp(binop_symbol(op)));
                true
            }
        }
    }

    fn compile_table(&mut self, fields: &[TableField]) -> bool {
        self.instrs.push(RInstr::NewTable);
        let mut positional_idx: f64 = 1.0;
        for f in fields {
            match f {
                TableField::Keyed(k, v) => {
                    if !self.compile_expr(k) {
                        return false;
                    }
                    if !self.compile_expr(v) {
                        return false;
                    }
                    self.instrs.push(RInstr::SetIndexKeep);
                }
                TableField::Named(name, v) => {
                    self.instrs.push(RInstr::PushStr(name.clone()));
                    if !self.compile_expr(v) {
                        return false;
                    }
                    self.instrs.push(RInstr::SetIndexKeep);
                }
                TableField::Positional(v) => {
                    self.instrs.push(RInstr::PushNum(positional_idx));
                    positional_idx += 1.0;
                    if !self.compile_expr(v) {
                        return false;
                    }
                    self.instrs.push(RInstr::SetIndexKeep);
                }
            }
        }
        true
    }

    /// Compiles a call's argument list. A bare call as the final
    /// argument is rejected (bail) rather than silently truncating a
    /// potentially multi-valued result to 1 -- see module docs.
    fn compile_call_args(&mut self, args: &[Expr]) -> Option<u32> {
        if args.is_empty() {
            return Some(0);
        }
        let last_idx = args.len() - 1;
        for a in &args[..last_idx] {
            if !self.compile_expr(a) {
                return None;
            }
        }
        if matches!(&args[last_idx], Expr::Call { .. }) {
            self.bailed = true;
            return None;
        }
        if !self.compile_expr(&args[last_idx]) {
            return None;
        }
        Some(args.len() as u32)
    }
}

/// True if `name` could only have come from our own renaming pass
/// (every renamed local uses exclusively 'I' and 'l' characters). A
/// real global would have to coincidentally be spelled that way to
/// cause a false positive here, which just means a missed
/// virtualization opportunity for that rare function, never an
/// incorrect one.
fn is_renamed_local_name(name: &str) -> bool {
    !name.is_empty() && name.chars().all(|c| c == 'I' || c == 'l')
}

fn binop_symbol(op: BinOp) -> &'static str {
    use BinOp::*;
    match op {
        Add => "+",
        Sub => "-",
        Mul => "*",
        Div => "/",
        Mod => "%",
        Pow => "^",
        Concat => "..",
        Eq => "==",
        NotEq => "~=",
        Less => "<",
        LessEq => "<=",
        Greater => ">",
        GreaterEq => ">=",
        And | Or => unreachable!("and/or are compiled via short-circuit jumps, not BinOp"),
    }
}

fn unop_symbol(op: UnOp) -> &'static str {
    match op {
        UnOp::Neg => "-",
        UnOp::Not => "not",
        UnOp::Len => "#",
    }
}

/// Attempts to compile a function body into bytecode. Returns `None`
/// if it contains any construct outside the supported v1 subset (see
/// module docs) -- the caller should fall back to normal Lua emission
/// in that case, leaving the function untouched.
pub fn try_compile_function(params: &[String], block: &Block) -> Option<Expr> {
    let mut c = FuncCompiler::new();
    for p in params {
        c.alloc_named_slot(p);
    }
    if !c.compile_block(block) {
        return None;
    }
    if c.bailed {
        return None;
    }
    // implicit empty return if the body falls off the end without one
    match c.instrs.last() {
        Some(RInstr::Return(_)) | Some(RInstr::ReturnCall(_)) => {}
        _ => c.instrs.push(RInstr::Return(0)),
    }
    Some(to_bytecode_expr(&c.instrs))
}

fn to_bytecode_expr(instrs: &[RInstr]) -> Expr {
    let rows = instrs
        .iter()
        .map(|i| TableField::Positional(instr_to_row(i)))
        .collect();
    Expr::Table(rows)
}

fn instr_to_row(i: &RInstr) -> Expr {
    let mut fields: Vec<TableField> = Vec::new();
    macro_rules! row {
        ($name:expr $(, $operand:expr)*) => {{
            fields.push(TableField::Positional(Expr::Str($name.to_string())));
            $( fields.push(TableField::Positional($operand)); )*
        }};
    }
    match i {
        RInstr::PushNil => row!("PUSHNIL"),
        RInstr::PushTrue => row!("PUSHTRUE"),
        RInstr::PushFalse => row!("PUSHFALSE"),
        RInstr::PushNum(n) => row!("PUSHNUM", Expr::Number(*n)),
        RInstr::PushStr(s) => row!("PUSHSTR", Expr::Str(s.clone())),
        RInstr::GetLocal(slot) => row!("GETLOCAL", Expr::Number(*slot as f64)),
        RInstr::SetLocal(slot) => row!("SETLOCAL", Expr::Number(*slot as f64)),
        RInstr::GetGlobal(name) => row!("GETGLOBAL", Expr::Str(name.clone())),
        RInstr::SetGlobal(name) => row!("SETGLOBAL", Expr::Str(name.clone())),
        RInstr::NewTable => row!("NEWTABLE"),
        RInstr::SetIndexKeep => row!("SETINDEX"),
        RInstr::GetIndex => row!("GETINDEX"),
        RInstr::BinOp(sym) => row!("BINOP", Expr::Str(sym.to_string())),
        RInstr::UnOp(sym) => row!("UNOP", Expr::Str(sym.to_string())),
        RInstr::Call(nargs, nres) => row!("CALL", Expr::Number(*nargs as f64), Expr::Number(*nres as f64)),
        RInstr::MethodCall(name, nargs, nres) => {
            row!("METHODCALL", Expr::Str(name.clone()), Expr::Number(*nargs as f64), Expr::Number(*nres as f64))
        }
        // +1: our interpreter indexes the Lua array 1-based, matching `pc` directly
        RInstr::Jump(t) => row!("JUMP", Expr::Number((*t + 1) as f64)),
        RInstr::JumpIfFalse(t) => row!("JUMPIFFALSE", Expr::Number((*t + 1) as f64)),
        RInstr::JumpIfTrue(t) => row!("JUMPIFTRUE", Expr::Number((*t + 1) as f64)),
        RInstr::Pop => row!("POP"),
        RInstr::Dup => row!("DUP"),
        RInstr::Return(n) => row!("RETURN", Expr::Number(*n as f64)),
        RInstr::ReturnCall(n) => row!("RETURNCALL", Expr::Number(*n as f64)),
    }
    Expr::Table(fields)
}
