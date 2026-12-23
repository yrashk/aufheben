// Preserve numeric lexemes, including -0.0 and integers beyond binary64.
#[derive(Clone, Debug, PartialEq)]
pub enum Json {
    Null,
    Bool(bool),
    Number(String),
    Text(String),
    Array(Vec<Json>),
    Object(Vec<(String, Json)>),
}

impl Json {
    pub fn get(&self, key: &str) -> Option<&Self> {
        if let Self::Object(fields) = self {
            for (k, v) in fields {
                if k == key {
                    return Some(v);
                }
            }
        }
        None
    }

    pub fn only(&self, keys: &[&str]) -> bool {
        match self {
            Self::Object(fields) => fields.iter().all(|(k, _)| keys.contains(&k.as_str())),
            _ => false,
        }
    }

    pub fn text(&self) -> Option<&str> {
        match self {
            Self::Text(s) => Some(s),
            _ => None,
        }
    }

    pub fn array(&self) -> Option<&[Self]> {
        match self {
            Self::Array(a) => Some(a),
            _ => None,
        }
    }

    pub fn number(&self) -> Option<&str> {
        match self {
            Self::Number(s) => Some(s),
            Self::Array(a) if a.len() == 2 && a[0].text() == Some("integer") => a[1].text(),
            _ => None,
        }
    }

    pub fn int(&self, key: &str) -> Option<i64> {
        self.get(key)?.number()?.parse().ok()
    }

    pub fn encode(&self) -> String {
        match self {
            Self::Null => "null".into(),
            Self::Bool(b) => b.to_string(),
            Self::Number(s) => s.clone(),
            Self::Text(s) => quote(s),
            Self::Array(v) => format!(
                "[{}]",
                v.iter().map(Self::encode).collect::<Vec<_>>().join(",")
            ),
            Self::Object(v) => {
                let items: Vec<_> = v
                    .iter()
                    .map(|(k, x)| format!("{}:{}", quote(k), x.encode()))
                    .collect();
                format!("{{{}}}", items.join(","))
            }
        }
    }
}

fn quote(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' | '\\' => {
                out.push('\\');
                out.push(c);
            }
            '\0'..='\x1f' | '\u{85}' | '\u{2028}' | '\u{2029}' => {
                out.push_str(&format!("\\u{:04x}", c as u32))
            }
            _ => out.push(c),
        }
    }
    out.push('"');
    out
}

struct Parser<'a> {
    src: &'a [u8],
    pos: usize,
}

impl Parser<'_> {
    fn peek(&self) -> Option<u8> {
        self.src.get(self.pos).copied()
    }

    fn take(&mut self, b: u8) -> bool {
        if self.peek() != Some(b) {
            return false;
        }
        self.pos += 1;
        true
    }

    fn space(&mut self) {
        while matches!(self.peek(), Some(b' ' | b'\n' | b'\r' | b'\t')) {
            self.pos += 1;
        }
    }

    fn hex(&mut self) -> Option<u32> {
        let mut n = 0;
        for _ in 0..4 {
            n = n * 16 + (self.peek()? as char).to_digit(16)?;
            self.pos += 1;
        }
        Some(n)
    }

    fn string(&mut self) -> Option<String> {
        if !self.take(b'"') {
            return None;
        }
        let mut out = Vec::new();
        while !self.take(b'"') {
            let b = self.peek()?;
            self.pos += 1;
            if b < 32 {
                return None;
            }
            if b != b'\\' {
                out.push(b);
                continue;
            }
            let esc = self.peek()?;
            self.pos += 1;
            match esc {
                b'"' | b'/' | b'\\' => out.push(esc),
                b'b' => out.push(8),
                b'f' => out.push(12),
                b'n' => out.push(10),
                b'r' => out.push(13),
                b't' => out.push(9),
                b'u' => {
                    let mut cp = self.hex()?;
                    if (0xd800..=0xdbff).contains(&cp) {
                        if !self.take(b'\\') || !self.take(b'u') {
                            return None;
                        }
                        let low = self.hex()?;
                        if !(0xdc00..=0xdfff).contains(&low) {
                            return None;
                        }
                        cp = 65536 + (cp - 0xd800) * 1024 + low - 0xdc00;
                    }
                    let mut buf = [0; 4];
                    out.extend_from_slice(char::from_u32(cp)?.encode_utf8(&mut buf).as_bytes());
                }
                _ => return None,
            }
        }
        String::from_utf8(out).ok()
    }

    fn digits(&mut self) -> Option<()> {
        let start = self.pos;
        while matches!(self.peek(), Some(b'0'..=b'9')) {
            self.pos += 1;
        }
        if start == self.pos {
            None
        } else {
            Some(())
        }
    }

    fn value(&mut self, depth: usize) -> Option<Json> {
        if depth > 96 {
            return None;
        }
        self.space();
        if self.take(b'{') {
            let mut obj = Vec::new();
            self.space();
            if !self.take(b'}') {
                loop {
                    self.space();
                    let key = self.string()?;
                    if obj.iter().any(|(k, _)| *k == key) {
                        return None;
                    }
                    self.space();
                    if !self.take(b':') {
                        return None;
                    }
                    obj.push((key, self.value(depth + 1)?));
                    self.space();
                    if self.take(b'}') {
                        break;
                    }
                    if !self.take(b',') {
                        return None;
                    }
                }
            }
            return Some(Json::Object(obj));
        }
        if self.take(b'[') {
            let mut items = Vec::new();
            self.space();
            if !self.take(b']') {
                loop {
                    items.push(self.value(depth + 1)?);
                    self.space();
                    if self.take(b']') {
                        break;
                    }
                    if !self.take(b',') {
                        return None;
                    }
                }
            }
            return Some(Json::Array(items));
        }
        if self.peek()? == b'"' {
            return Some(Json::Text(self.string()?));
        }
        for (word, value) in [
            ("null", Json::Null),
            ("false", Json::Bool(false)),
            ("true", Json::Bool(true)),
        ] {
            if self.src[self.pos..].starts_with(word.as_bytes()) {
                self.pos += word.len();
                return Some(value);
            }
        }
        let start = self.pos;
        self.take(b'-');
        if !self.take(b'0') {
            self.digits()?;
        }
        if self.take(b'.') {
            self.digits()?;
        }
        if self.take(b'e') || self.take(b'E') {
            if !self.take(b'+') {
                self.take(b'-');
            }
            self.digits()?;
        }
        Some(Json::Number(
            std::str::from_utf8(&self.src[start..self.pos]).ok()?.into(),
        ))
    }
}

pub fn parse(text: &str) -> Option<Json> {
    let mut p = Parser {
        src: text.as_bytes(),
        pos: 0,
    };
    let result = p.value(0)?;
    p.space();
    if p.pos == text.len() {
        Some(result)
    } else {
        None
    }
}

#[test]
fn round_trip() {
    let x =
        parse(r#"["\ud83c\udf0d\t\n",-0.0,9007199254740993,["integer","18446744073709551615"]]"#)
            .unwrap();
    let a = x.array().unwrap();
    assert_eq!(a[0].text(), Some("🌍\t\n"));
    assert_eq!(a[1].number(), Some("-0.0"));
    assert_eq!(a[2].number(), Some("9007199254740993"));
    assert_eq!(a[3].number().unwrap().parse::<u64>(), Ok(u64::MAX));
    assert_eq!(parse(&x.encode()), Some(x));
    for bad in [
        "[0,]",
        "01",
        "-",
        "2e",
        "true false",
        r#""\ud800""#,
        r#"{"x":1,"x":2}"#,
    ] {
        assert!(parse(bad).is_none());
    }
}
