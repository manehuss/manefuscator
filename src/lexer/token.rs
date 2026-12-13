#[derive(Debug, Clone, PartialEq)]
pub enum Token {
    Number(f64),
    Str(String),
    Name(String),

    And, Break, Do, Else, Elseif, End, False, For, Function,
    Goto, If, In, Local, Nil, Not, Or, Repeat, Return, Then, True,
    Until, While,

    Plus, Minus, Star, Slash, Percent, Caret, Hash,
    Eq, NotEq, LessEq, GreaterEq, Less, Greater, Assign,
    LParen, RParen, LBrace, RBrace, LBracket, RBracket,
    DoubleColon, Semicolon, Colon, Comma, Dot, DotDot, Ellipsis,

    Eof,
}

#[derive(Debug, Clone)]
pub struct SpannedToken {
    pub token: Token,
    pub line: usize,
}
