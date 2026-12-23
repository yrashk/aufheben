use super::{Bounds, Draw, Json, Value};

pub fn wire(x: i128) -> String {
    if x <= i64::MIN as i128 || x > i64::MAX as i128 {
        format!(r#"["integer","{x}"]"#)
    } else {
        x.to_string()
    }
}
pub fn int(p: &Json, k: &str) -> Option<i128> {
    p.get(k)?.number()?.parse().ok()
}

impl Value {
    pub fn number(x: i128) -> Self {
        match i64::try_from(x) {
            Ok(n) => Self::Int(n),
            Err(_) => Self::Wide(x),
        }
    }
    pub fn signed(&self) -> Option<i128> {
        match self {
            Self::Int(x) => Some(*x as i128),
            Self::Wide(x) => Some(*x),
            _ => None,
        }
    }
}

impl Draw {
    pub(super) fn wide(&mut self, lo: i128, hi: i128, dependent: bool) -> Option<i128> {
        if let (Ok(l), Ok(h)) = (i64::try_from(lo), i64::try_from(hi)) {
            return self.bounded(l, h, dependent).map(i128::from);
        }
        let span = self.tape.start("raw.int");
        let center = aufheben::project_i128(lo, hi, 0)?;
        let x = match self.prefix.get(self.tape.values.len()) {
            Some(v) => match v.signed().and_then(|x| aufheben::replay_i128(lo, hi, x)) {
                Some(x) => x,
                None if self.case.is_none() => return None,
                None if dependent => center,
                None if center < hi => center + 1,
                None => center.saturating_sub(1).max(lo),
            },
            None => self.case.as_mut()?.integer128(lo, hi)?,
        };
        self.tape.values.push(Value::number(x));
        self.tape.bounds.push(Bounds::Int(lo, hi));
        self.tape.end(span);
        let (a, b, v) = (wire(lo), wire(hi), wire(x));
        self.nodes.push(format!(r#"{{"type":"integer","value":{v},"was_forced":false,"constraints":{{"min_value":{a},"max_value":{b},"weights":null,"shrink_towards":0}}}}"#));
        Some(x)
    }
}

pub fn verdict(p: &Json, draws: &str, replay: bool) -> Option<&'static str> {
    let x = super::json::parse(draws)?
        .array()?
        .first()?
        .number()?
        .parse::<i128>()
        .ok()?;
    if p.get("even_only") == Some(&Json::Bool(true)) && x % 2 != 0 {
        return Some("reject");
    }
    if p.get("multiple_of").is_some() && x.checked_rem(int(p, "multiple_of")?)? != 0 {
        return Some("reject");
    }
    if p.get("fail_at").is_none() {
        return if replay { None } else { Some("pass") };
    }
    let hi = if p.get("fail_through").is_some() {
        int(p, "fail_through")?
    } else {
        i128::MAX
    };
    Some(
        if aufheben::replay_i128(int(p, "fail_at")?, hi, x).is_some() {
            "fail"
        } else {
            "pass"
        },
    )
}

#[test]
fn replay_across_unsigned_boundary() {
    use super::{blob, json, replay};
    let p=json::parse(r#"{"kind":"integer","lo":9223372036854775807,"hi":["integer","18446744073709551615"],"fail_at":9223372036854775807}"#).unwrap();
    for x in [i64::MAX as i128, 1 << 63, u64::MAX as i128] {
        let tape = blob::uncompressed(&[Value::number(x)]);
        let result = replay(&p, blob::decode(&tape).unwrap()).unwrap();
        assert!(result.contains(&wire(x)));
    }
    for x in [i64::MAX as i128 - 1, 1 << 64] {
        assert!(replay(&p, vec![Value::number(x)]).is_none());
    }
}
