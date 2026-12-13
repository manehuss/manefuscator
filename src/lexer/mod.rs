pub mod token;
use token::{Token, SpannedToken};

pub struct Lexer<'a> {
    src: &'a [u8],
    pos: usize,
    line: usize,
}

impl<'a> Lexer<'a> {
    pub fn new(src: &'a str) -> Self {
        Lexer { src: src.as_bytes(), pos: 0, line: 1 }
    }

    fn peek(&self) -> u8 {
        *self.src.get(self.pos).unwrap_or(&0)
    }

    fn peek_at(&self, offset: usize) -> u8 {
        *self.src.get(self.pos + offset).unwrap_or(&0)
    }

    fn advance(&mut self) -> u8 {
        let c = self.peek();
        self.pos += 1;
        if c == b'\n' { self.line += 1; }
        c
    }

    pub fn tokenize(&mut self) -> Vec<SpannedToken> {
        let mut tokens = Vec::new();
        loop {
            self.skip_whitespace_and_comments();
            let line = self.line;
            if self.pos >= self.src.len() {
                tokens.push(SpannedToken { token: Token::Eof, line });
                break;
            }
            let c = self.peek();
            let tok = match c {
                b'0'..=b'9' => self.read_number(),
                b'"' | b'\'' => self.read_string(c),
                b'_' | b'a'..=b'z' | b'A'..=b'Z' => self.read_name_or_keyword(),
                _ => self.read_symbol(),
            };
            tokens.push(SpannedToken { token: tok, line });
        }
        tokens
    }

    fn skip_whitespace_and_comments(&mut self) {
        loop {
            match self.peek() {
                b' ' | b'\t' | b'\r' | b'\n' => { self.advance(); }
                b'-' if self.peek_at(1) == b'-' => {
                    self.pos += 2;
                    if self.peek() == b'[' && (self.peek_at(1) == b'[' || self.peek_at(1) == b'=') {
                        self.skip_long_bracket();
                    } else {
                        while self.peek() != b'\n' && self.pos < self.src.len() {
                            self.advance();
                        }
                    }
                }
                _ => break,
            }
        }
    }

    fn skip_long_bracket(&mut self) {
        let mut level = 0;
        self.advance();
        while self.peek() == b'=' { level += 1; self.advance(); }
        if self.peek() == b'[' { self.advance(); }
        loop {
            if self.pos >= self.src.len() { break; }
            if self.peek() == b']' {
                let save = self.pos;
                self.advance();
                let mut eq = 0;
                while self.peek() == b'=' { eq += 1; self.advance(); }
                if eq == level && self.peek() == b']' {
                    self.advance();
                    break;
                } else {
                    self.pos = save;
                    self.advance();
                }
            } else {
                self.advance();
            }
        }
    }

    fn read_number(&mut self) -> Token {
        let start = self.pos;
        if self.peek() == b'0' && (self.peek_at(1) == b'x' || self.peek_at(1) == b'X') {
            self.pos += 2;
            while self.peek().is_ascii_hexdigit() { self.pos += 1; }
        } else {
            while self.peek().is_ascii_digit() { self.pos += 1; }
            if self.peek() == b'.' {
                self.pos += 1;
                while self.peek().is_ascii_digit() { self.pos += 1; }
            }
            if self.peek() == b'e' || self.peek() == b'E' {
                self.pos += 1;
                if self.peek() == b'+' || self.peek() == b'-' { self.pos += 1; }
                while self.peek().is_ascii_digit() { self.pos += 1; }
            }
        }
        let s = std::str::from_utf8(&self.src[start..self.pos]).unwrap();
        let val = if s.starts_with("0x") || s.starts_with("0X") {
            i64::from_str_radix(&s[2..], 16).unwrap_or(0) as f64
        } else {
            s.parse::<f64>().unwrap_or(0.0)
        };
        Token::Number(val)
    }

    fn read_string(&mut self, quote: u8) -> Token {
        self.advance();
        let mut s = String::new();
        while self.peek() != quote && self.pos < self.src.len() {
            let c = self.advance();
            if c == b'\\' {
                let esc = self.advance();
                s.push(match esc {
                    b'n' => '\n', b't' => '\t', b'r' => '\r',
                    b'\\' => '\\', b'"' => '"', b'\'' => '\'',
                    other => other as char,
                });
            } else {
                s.push(c as char);
            }
        }
        self.advance();
        Token::Str(s)
    }

    fn read_name_or_keyword(&mut self) -> Token {
        let start = self.pos;
        while matches!(self.peek(), b'_' | b'a'..=b'z' | b'A'..=b'Z' | b'0'..=b'9') {
            self.pos += 1;
        }
        let s = std::str::from_utf8(&self.src[start..self.pos]).unwrap();
        match s {
            "and" => Token::And, "break" => Token::Break, "do" => Token::Do,
            "else" => Token::Else, "elseif" => Token::Elseif, "end" => Token::End,
            "false" => Token::False, "for" => Token::For, "function" => Token::Function,
            "goto" => Token::Goto,
            "if" => Token::If, "in" => Token::In, "local" => Token::Local,
            "nil" => Token::Nil, "not" => Token::Not, "or" => Token::Or,
            "repeat" => Token::Repeat, "return" => Token::Return, "then" => Token::Then,
            "true" => Token::True, "until" => Token::Until, "while" => Token::While,
            _ => Token::Name(s.to_string()),
        }
    }

    fn read_symbol(&mut self) -> Token {
        let c = self.advance();
        match c {
            b'+' => Token::Plus,
            b'-' => Token::Minus,
            b'*' => Token::Star,
            b'/' => Token::Slash,
            b'%' => Token::Percent,
            b'^' => Token::Caret,
            b'#' => Token::Hash,
            b'=' => if self.peek() == b'=' { self.advance(); Token::Eq } else { Token::Assign },
            b'~' => if self.peek() == b'=' { self.advance(); Token::NotEq } else { Token::NotEq },
            b'<' => if self.peek() == b'=' { self.advance(); Token::LessEq } else { Token::Less },
            b'>' => if self.peek() == b'=' { self.advance(); Token::GreaterEq } else { Token::Greater },
            b'(' => Token::LParen,
            b')' => Token::RParen,
            b'{' => Token::LBrace,
            b'}' => Token::RBrace,
            b'[' => Token::LBracket,
            b']' => Token::RBracket,
            b';' => Token::Semicolon,
            b':' => if self.peek() == b':' { self.advance(); Token::DoubleColon } else { Token::Colon },
            b',' => Token::Comma,
            b'.' => {
                if self.peek() == b'.' {
                    self.advance();
                    if self.peek() == b'.' { self.advance(); Token::Ellipsis } else { Token::DotDot }
                } else {
                    Token::Dot
                }
            }
            _ => Token::Eof,
        }
    }
}
