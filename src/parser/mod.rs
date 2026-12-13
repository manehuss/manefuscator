pub mod ast;

use crate::lexer::token::{SpannedToken, Token};
use ast::*;

pub type PResult<T> = Result<T, String>;

pub struct Parser {
    tokens: Vec<SpannedToken>,
    pos: usize,
}

impl Parser {
    pub fn new(tokens: Vec<SpannedToken>) -> Self {
        Parser { tokens, pos: 0 }
    }

    // ---- token helpers ----

    fn cur(&self) -> &Token {
        &self.tokens[self.pos].token
    }

    fn line(&self) -> usize {
        self.tokens[self.pos].line
    }

    fn at_eof(&self) -> bool {
        matches!(self.cur(), Token::Eof)
    }

    fn advance(&mut self) -> Token {
        let t = self.tokens[self.pos].token.clone();
        if self.pos + 1 < self.tokens.len() {
            self.pos += 1;
        }
        t
    }

    fn check(&self, t: &Token) -> bool {
        self.cur() == t
    }

    fn accept(&mut self, t: &Token) -> bool {
        if self.check(t) {
            self.advance();
            true
        } else {
            false
        }
    }

    fn expect(&mut self, t: &Token) -> PResult<()> {
        if self.accept(t) {
            Ok(())
        } else {
            Err(format!("line {}: expected {:?}, found {:?}", self.line(), t, self.cur()))
        }
    }

    fn expect_name(&mut self) -> PResult<String> {
        match self.cur().clone() {
            Token::Name(s) => { self.advance(); Ok(s) }
            other => Err(format!("line {}: expected name, found {:?}", self.line(), other)),
        }
    }

    fn is_block_end(&self) -> bool {
        matches!(
            self.cur(),
            Token::End | Token::Else | Token::Elseif | Token::Until | Token::Eof
        )
    }

    // ---- entry point ----

    pub fn parse_chunk(&mut self) -> PResult<Block> {
        let block = self.parse_block()?;
        if !self.at_eof() {
            return Err(format!("line {}: unexpected token {:?} after chunk", self.line(), self.cur()));
        }
        Ok(block)
    }

    fn parse_block(&mut self) -> PResult<Block> {
        let mut stmts = Vec::new();
        while !self.is_block_end() {
            if self.check(&Token::Return) {
                stmts.push(self.parse_return()?);
                break; // return must be the last statement in a block
            }
            if self.accept(&Token::Semicolon) {
                continue;
            }
            stmts.push(self.parse_stat()?);
        }
        Ok(Block { stmts })
    }

    // ---- statements ----

    fn parse_stat(&mut self) -> PResult<Stat> {
        match self.cur().clone() {
            Token::If => self.parse_if(),
            Token::While => self.parse_while(),
            Token::Do => {
                self.advance();
                let body = self.parse_block()?;
                self.expect(&Token::End)?;
                Ok(Stat::Do(body))
            }
            Token::For => self.parse_for(),
            Token::Repeat => self.parse_repeat(),
            Token::Function => self.parse_function_decl(),
            Token::Local => self.parse_local(),
            Token::Break => { self.advance(); Ok(Stat::Break) }
            Token::DoubleColon => {
                self.advance();
                let name = self.expect_name()?;
                self.expect(&Token::DoubleColon)?;
                Ok(Stat::Label(name))
            }
            Token::Goto => {
                self.advance();
                let name = self.expect_name()?;
                Ok(Stat::Goto(name))
            }
            _ => self.parse_expr_stat(),
        }
    }

    fn parse_return(&mut self) -> PResult<Stat> {
        self.expect(&Token::Return)?;
        let mut exprs = Vec::new();
        if !self.is_block_end() && !self.check(&Token::Semicolon) {
            exprs = self.parse_exprlist()?;
        }
        self.accept(&Token::Semicolon);
        Ok(Stat::Return(exprs))
    }

    fn parse_if(&mut self) -> PResult<Stat> {
        self.expect(&Token::If)?;
        let mut arms = Vec::new();
        let cond = self.parse_expr()?;
        self.expect(&Token::Then)?;
        let body = self.parse_block()?;
        arms.push((cond, body));

        while self.check(&Token::Elseif) {
            self.advance();
            let cond = self.parse_expr()?;
            self.expect(&Token::Then)?;
            let body = self.parse_block()?;
            arms.push((cond, body));
        }

        let else_block = if self.accept(&Token::Else) {
            Some(self.parse_block()?)
        } else {
            None
        };

        self.expect(&Token::End)?;
        Ok(Stat::If { arms, else_block })
    }

    fn parse_while(&mut self) -> PResult<Stat> {
        self.expect(&Token::While)?;
        let cond = self.parse_expr()?;
        self.expect(&Token::Do)?;
        let body = self.parse_block()?;
        self.expect(&Token::End)?;
        Ok(Stat::While { cond, body })
    }

    fn parse_repeat(&mut self) -> PResult<Stat> {
        self.expect(&Token::Repeat)?;
        let body = self.parse_block()?;
        self.expect(&Token::Until)?;
        let cond = self.parse_expr()?;
        Ok(Stat::Repeat { body, cond })
    }

    fn parse_for(&mut self) -> PResult<Stat> {
        self.expect(&Token::For)?;
        let first = self.expect_name()?;

        if self.check(&Token::Assign) {
            // numeric for
            self.advance();
            let start = self.parse_expr()?;
            self.expect(&Token::Comma)?;
            let stop = self.parse_expr()?;
            let step = if self.accept(&Token::Comma) {
                Some(self.parse_expr()?)
            } else {
                None
            };
            self.expect(&Token::Do)?;
            let body = self.parse_block()?;
            self.expect(&Token::End)?;
            Ok(Stat::NumericFor { var: first, start, stop, step, body })
        } else {
            // generic for
            let mut names = vec![first];
            while self.accept(&Token::Comma) {
                names.push(self.expect_name()?);
            }
            self.expect(&Token::In)?;
            let exprs = self.parse_exprlist()?;
            self.expect(&Token::Do)?;
            let body = self.parse_block()?;
            self.expect(&Token::End)?;
            Ok(Stat::GenericFor { names, exprs, body })
        }
    }

    fn parse_function_decl(&mut self) -> PResult<Stat> {
        self.expect(&Token::Function)?;
        let mut path = vec![self.expect_name()?];
        while self.accept(&Token::Dot) {
            path.push(self.expect_name()?);
        }
        let method = if self.accept(&Token::Colon) {
            Some(self.expect_name()?)
        } else {
            None
        };
        let mut body = self.parse_funcbody()?;
        if method.is_some() {
            body.params.insert(0, "self".to_string());
        }
        Ok(Stat::FunctionDecl {
            name: FuncName { path, method },
            is_local: false,
            body,
        })
    }

    fn parse_local(&mut self) -> PResult<Stat> {
        self.expect(&Token::Local)?;
        if self.accept(&Token::Function) {
            let name = self.expect_name()?;
            let body = self.parse_funcbody()?;
            return Ok(Stat::FunctionDecl {
                name: FuncName { path: vec![name], method: None },
                is_local: true,
                body,
            });
        }
        let mut names = vec![self.expect_name()?];
        while self.accept(&Token::Comma) {
            names.push(self.expect_name()?);
        }
        let exprs = if self.accept(&Token::Assign) {
            self.parse_exprlist()?
        } else {
            Vec::new()
        };
        Ok(Stat::Local { names, exprs })
    }

    fn parse_expr_stat(&mut self) -> PResult<Stat> {
        let first = self.parse_suffixed_expr()?;
        if self.check(&Token::Assign) || self.check(&Token::Comma) {
            let mut targets = vec![first];
            while self.accept(&Token::Comma) {
                targets.push(self.parse_suffixed_expr()?);
            }
            self.expect(&Token::Assign)?;
            let exprs = self.parse_exprlist()?;
            Ok(Stat::Assign { targets, exprs })
        } else {
            // must be a call used as a statement
            match &first {
                Expr::Call { .. } => Ok(Stat::ExprStat(first)),
                _ => Err(format!("line {}: syntax error, expression statement must be a call", self.line())),
            }
        }
    }

    fn parse_funcbody(&mut self) -> PResult<FuncBody> {
        self.expect(&Token::LParen)?;
        let mut params = Vec::new();
        let mut is_vararg = false;
        if !self.check(&Token::RParen) {
            loop {
                if self.accept(&Token::Ellipsis) {
                    is_vararg = true;
                    break;
                }
                params.push(self.expect_name()?);
                if !self.accept(&Token::Comma) {
                    break;
                }
            }
        }
        self.expect(&Token::RParen)?;
        let block = self.parse_block()?;
        self.expect(&Token::End)?;
        Ok(FuncBody { params, is_vararg, block })
    }

    // ---- expressions ----

    fn parse_exprlist(&mut self) -> PResult<Vec<Expr>> {
        let mut list = vec![self.parse_expr()?];
        while self.accept(&Token::Comma) {
            list.push(self.parse_expr()?);
        }
        Ok(list)
    }

    pub fn parse_expr(&mut self) -> PResult<Expr> {
        self.parse_expr_bp(0)
    }

    /// Pratt parser. `min_bp` is the minimum left-binding-power an
    /// infix operator needs to be consumed by this call.
    fn parse_expr_bp(&mut self, min_bp: u8) -> PResult<Expr> {
        let mut lhs = self.parse_unary_or_primary()?;

        loop {
            let (op, l_bp, r_bp) = match binop_info(self.cur()) {
                Some(info) => info,
                None => break,
            };
            if l_bp < min_bp {
                break;
            }
            self.advance();
            let rhs = self.parse_expr_bp(r_bp)?;
            lhs = Expr::BinOp { op, lhs: Box::new(lhs), rhs: Box::new(rhs) };
        }

        Ok(lhs)
    }

    fn parse_unary_or_primary(&mut self) -> PResult<Expr> {
        let unop = match self.cur() {
            Token::Not => Some(UnOp::Not),
            Token::Minus => Some(UnOp::Neg),
            Token::Hash => Some(UnOp::Len),
            _ => None,
        };
        if let Some(op) = unop {
            self.advance();
            // 14 sits above mul/div/mod (12/13) and below pow (16/17),
            // matching Lua's actual precedence for unary operators.
            let expr = self.parse_expr_bp(14)?;
            return Ok(Expr::UnOp { op, expr: Box::new(expr) });
        }
        self.parse_simple_expr()
    }

    fn parse_simple_expr(&mut self) -> PResult<Expr> {
        match self.cur().clone() {
            Token::Nil => { self.advance(); Ok(Expr::Nil) }
            Token::True => { self.advance(); Ok(Expr::True) }
            Token::False => { self.advance(); Ok(Expr::False) }
            Token::Number(n) => { self.advance(); Ok(Expr::Number(n)) }
            Token::Str(s) => { self.advance(); Ok(Expr::Str(s)) }
            Token::Ellipsis => { self.advance(); Ok(Expr::Vararg) }
            Token::Function => {
                self.advance();
                let body = self.parse_funcbody()?;
                Ok(Expr::Function(body))
            }
            Token::LBrace => self.parse_table(),
            _ => self.parse_suffixed_expr(),
        }
    }

    /// Parses a primary expression (Name or parenthesized expr) followed
    /// by any number of `.field`, `[expr]`, `:method(...)`, or `(...)` suffixes.
    fn parse_suffixed_expr(&mut self) -> PResult<Expr> {
        let mut expr = match self.cur().clone() {
            Token::Name(s) => { self.advance(); Expr::Name(s) }
            Token::LParen => {
                self.advance();
                let inner = self.parse_expr()?;
                self.expect(&Token::RParen)?;
                Expr::Paren(Box::new(inner))
            }
            other => return Err(format!("line {}: unexpected token {:?} in expression", self.line(), other)),
        };

        loop {
            match self.cur().clone() {
                Token::Dot => {
                    self.advance();
                    let field = self.expect_name()?;
                    expr = Expr::Index { obj: Box::new(expr), key: Box::new(Expr::Str(field)) };
                }
                Token::LBracket => {
                    self.advance();
                    let key = self.parse_expr()?;
                    self.expect(&Token::RBracket)?;
                    expr = Expr::Index { obj: Box::new(expr), key: Box::new(key) };
                }
                Token::Colon => {
                    self.advance();
                    let method = self.expect_name()?;
                    let args = self.parse_call_args()?;
                    expr = Expr::Call { func: Box::new(expr), method: Some(method), args };
                }
                Token::LParen | Token::Str(_) | Token::LBrace => {
                    let args = self.parse_call_args()?;
                    expr = Expr::Call { func: Box::new(expr), method: None, args };
                }
                _ => break,
            }
        }

        Ok(expr)
    }

    fn parse_call_args(&mut self) -> PResult<Vec<Expr>> {
        match self.cur().clone() {
            Token::LParen => {
                self.advance();
                let args = if self.check(&Token::RParen) {
                    Vec::new()
                } else {
                    self.parse_exprlist()?
                };
                self.expect(&Token::RParen)?;
                Ok(args)
            }
            Token::Str(s) => {
                self.advance();
                Ok(vec![Expr::Str(s)])
            }
            Token::LBrace => Ok(vec![self.parse_table()?]),
            other => Err(format!("line {}: expected call arguments, found {:?}", self.line(), other)),
        }
    }

    fn parse_table(&mut self) -> PResult<Expr> {
        self.expect(&Token::LBrace)?;
        let mut fields = Vec::new();
        while !self.check(&Token::RBrace) {
            match self.cur().clone() {
                Token::LBracket => {
                    self.advance();
                    let key = self.parse_expr()?;
                    self.expect(&Token::RBracket)?;
                    self.expect(&Token::Assign)?;
                    let value = self.parse_expr()?;
                    fields.push(TableField::Keyed(key, value));
                }
                Token::Name(n) if self.peek_is_assign_after_name() => {
                    self.advance();
                    self.expect(&Token::Assign)?;
                    let value = self.parse_expr()?;
                    fields.push(TableField::Named(n, value));
                }
                _ => {
                    let value = self.parse_expr()?;
                    fields.push(TableField::Positional(value));
                }
            }
            if !self.accept(&Token::Comma) && !self.accept(&Token::Semicolon) {
                break;
            }
        }
        self.expect(&Token::RBrace)?;
        Ok(Expr::Table(fields))
    }

    /// Lookahead used only to disambiguate `Name = expr` from a bare
    /// `Name` positional field inside a table constructor.
    fn peek_is_assign_after_name(&self) -> bool {
        matches!(self.tokens.get(self.pos + 1).map(|t| &t.token), Some(Token::Assign))
    }
}

fn binop_info(t: &Token) -> Option<(BinOp, u8, u8)> {
    Some(match t {
        Token::Or => (BinOp::Or, 2, 3),
        Token::And => (BinOp::And, 4, 5),
        Token::Less => (BinOp::Less, 6, 7),
        Token::Greater => (BinOp::Greater, 6, 7),
        Token::LessEq => (BinOp::LessEq, 6, 7),
        Token::GreaterEq => (BinOp::GreaterEq, 6, 7),
        Token::NotEq => (BinOp::NotEq, 6, 7),
        Token::Eq => (BinOp::Eq, 6, 7),
        Token::DotDot => (BinOp::Concat, 9, 8), // right-assoc
        Token::Plus => (BinOp::Add, 10, 11),
        Token::Minus => (BinOp::Sub, 10, 11),
        Token::Star => (BinOp::Mul, 12, 13),
        Token::Slash => (BinOp::Div, 12, 13),
        Token::Percent => (BinOp::Mod, 12, 13),
        Token::Caret => (BinOp::Pow, 17, 16), // right-assoc, binds tighter than unary
        _ => return None,
    })
}
