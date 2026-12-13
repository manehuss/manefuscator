// AST node definitions for Lua 5.1.
//
// This tree is what every later pass (renaming, string encryption,
// number mangling, control-flow flattening, and eventually the VM
// compiler) operates on instead of raw tokens.

#[derive(Debug, Clone)]
pub struct Block {
    pub stmts: Vec<Stat>,
}

#[derive(Debug, Clone)]
pub enum Stat {
    /// local a, b, c = e1, e2
    Local { names: Vec<String>, exprs: Vec<Expr> },
    /// a, b = e1, e2   (also covers a single assignment)
    Assign { targets: Vec<Expr>, exprs: Vec<Expr> },
    /// bare function/method call used as a statement
    ExprStat(Expr),
    /// do ... end
    Do(Block),
    /// while cond do ... end
    While { cond: Expr, body: Block },
    /// repeat ... until cond
    Repeat { body: Block, cond: Expr },
    /// if cond then ... elseif cond then ... else ... end
    If { arms: Vec<(Expr, Block)>, else_block: Option<Block> },
    /// numeric for: for i = start, stop, step do ... end
    NumericFor { var: String, start: Expr, stop: Expr, step: Option<Expr>, body: Block },
    /// generic for: for a, b in explist do ... end
    GenericFor { names: Vec<String>, exprs: Vec<Expr>, body: Block },
    /// function Name.Field:method(params) ... end  (sugar, kept distinct from FuncExpr for emission)
    FunctionDecl { name: FuncName, is_local: bool, body: FuncBody },
    /// return e1, e2, ...
    Return(Vec<Expr>),
    /// break
    Break,
    /// ::label::
    Label(String),
    /// goto label
    Goto(String),
}

#[derive(Debug, Clone)]
pub struct FuncName {
    /// dotted path, e.g. a.b.c
    pub path: Vec<String>,
    /// trailing :method, if any (implies an implicit `self` param)
    pub method: Option<String>,
}

#[derive(Debug, Clone)]
pub struct FuncBody {
    pub params: Vec<String>,
    pub is_vararg: bool,
    pub block: Block,
}

#[derive(Debug, Clone)]
pub enum Expr {
    Nil,
    True,
    False,
    Number(f64),
    Str(String),
    Vararg,
    Function(FuncBody),
    /// table constructor: { [k]=v, k=v, v }
    Table(Vec<TableField>),
    /// plain variable reference, resolved to local/upvalue/global later
    Name(String),
    /// t[k] or t.k (Dot is just sugar; represented uniformly here)
    Index { obj: Box<Expr>, key: Box<Expr> },
    /// f(args) or obj:method(args)
    Call { func: Box<Expr>, method: Option<String>, args: Vec<Expr> },
    BinOp { op: BinOp, lhs: Box<Expr>, rhs: Box<Expr> },
    UnOp { op: UnOp, expr: Box<Expr> },
    /// parenthesized expr — truncates multret to 1 value, kept explicit
    Paren(Box<Expr>),
}

#[derive(Debug, Clone)]
pub enum TableField {
    /// [k] = v
    Keyed(Expr, Expr),
    /// name = v
    Named(String, Expr),
    /// positional value
    Positional(Expr),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum BinOp {
    Add, Sub, Mul, Div, Mod, Pow, Concat,
    Eq, NotEq, Less, LessEq, Greater, GreaterEq,
    And, Or,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum UnOp {
    Neg, Not, Len,
}
