// Portable scalar ranges and Hegel string landmarks, adapted from
// implementations/rust/src/sized.rs. See LICENSE.hegel.
use super::{blob, Bounds, Draw, Json, Value};

type Ranges = Vec<(u32, u32)>;

fn merge(mut pieces: Ranges) -> Ranges {
    pieces.sort_unstable();
    let mut ranges: Ranges = vec![];
    for (lo, hi) in pieces {
        if let Some((_, end)) = ranges.last_mut().filter(|(_, end)| lo <= *end + 1) {
            *end = (*end).max(hi);
            continue;
        }
        ranges.push((lo, hi))
    }
    ranges
}

fn filtered(lo: u32, hi: u32, include: &str, exclude: &str) -> Ranges {
    let mut pieces: Ranges = include.chars().map(|c| (c as u32, c as u32)).collect();
    let mut skip: Vec<_> = exclude.chars().map(u32::from).collect();
    skip.sort_unstable();
    for (mut a, b) in [(lo, hi.min(0xd7ff)), (lo.max(0xe000), hi)] {
        for &x in &skip {
            if (a..=b).contains(&x) {
                if a < x {
                    pieces.push((a, x - 1))
                }
                a = x + 1;
            }
        }
        if a <= b {
            pieces.push((a, b))
        }
    }
    merge(pieces)
}

// GLOBAL_CONSTANTS_STRINGS from Hegel (LICENSE.hegel).
const STRINGS: &[&str] = &[
    "undefined",
    "null",
    "NULL",
    "nil",
    "NIL",
    "true",
    "false",
    "True",
    "False",
    "TRUE",
    "FALSE",
    "None",
    "none",
    "if",
    "then",
    "else",
    "__dict__",
    "__proto__",
    "0",
    "1e100",
    "0..0",
    "0/0",
    "1/0",
    "+0.0",
    "Infinity",
    "-Infinity",
    "Inf",
    "INF",
    "NaN",
    "999999999999999999999999999999",
    ",./;'[]\\-=<>?:\"{}|_+!@#$%^&*()`~",
    "Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±",
    "Ⱥ",
    "Ⱦ",
    "æœÆŒﬀʤʨß",
    "(╯°□°）╯︵ ┻━┻)",
    "😍",
    "🇺🇸",
    "🏻",
    "👍🏻",
    "الكل في المجمو عة",
    "᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜",
    "กา",
    "ก ำกำ",
    "𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠",
    "𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌",
    "𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈",
    "𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰",
    "𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘",
    "ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥",
    "NUL",
    "COM1",
    "LPT1",
    "Scunthorpe",
    "Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣",
    "मनीष منش",
    "पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله",
    "lorem لا بسم الله ipsum 你好1234你好",
    "a\nb\rcd\x0be\x0cf g h\r\ni",
];

fn alphabet(p: &Json, kind: &str) -> Option<Ranges> {
    if kind == "text" {
        return match p.get("alphabet") {
            None | Some(Json::Null) => Some(vec![(0, 0xd7ff), (0xe000, 0x10ffff)]),
            Some(s) => Some(merge(
                s.text()?.chars().map(|c| (c as u32, c as u32)).collect(),
            )),
        };
    }
    let limit = match p.get("codec")?.text()? {
        "ascii" => 127,
        "latin-1" | "iso-8859-1" => 255,
        "utf-8" => 0x10ffff,
        _ => return None,
    };
    let lo = u32::try_from(p.int("min_codepoint")?).ok()?;
    let hi = u32::try_from(p.int("max_codepoint")?).ok()?;
    let include = p.get("include_characters")?.text()?;
    let exclude = p.get("exclude_characters")?.text()?;
    if lo > hi
        || hi > 0x10ffff
        || include
            .chars()
            .any(|c| c as u32 > limit || exclude.contains(c))
    {
        return None;
    }
    Some(filtered(lo, hi.min(limit), include, exclude))
}

impl Draw {
    pub(super) fn sized(&mut self, p: &Json, kind: &str) -> Option<String> {
        let (lo, hi) = if kind == "characters" {
            (1, 1)
        } else {
            (
                usize::try_from(p.int("minimum")?).ok()?,
                usize::try_from(p.int("maximum")?).ok()?,
            )
        };
        if lo > hi || hi > 1048576 {
            return None;
        }
        let slot = self.prefix.get(self.tape.values.len());
        if kind == "binary" {
            let data = match slot {
                Some(Value::Bytes(v)) if lo <= v.len() && v.len() <= hi => v.clone(),
                Some(_) if self.case.is_some() => vec![0; lo],
                Some(_) => return None,
                None => self.case.as_mut()?.bytes(lo, hi)?,
            };
            let value = format!(r#"["bytes","{}"]"#, blob::base64(&data));
            self.nodes.push(format!(r#"{{"type":"bytes","value":{value},"was_forced":false,"constraints":{{"min_size":{lo},"max_size":{hi}}}}}"#));
            self.tape.values.push(Value::Bytes(data));
            self.tape.bounds.push(Bounds::Bytes(lo, hi));
            return Some(value);
        }
        let ranges = alphabet(p, kind)?;
        if ranges.is_empty() {
            return if lo == 0 {
                Some("\"\"".to_string())
            } else {
                None
            };
        }
        let below = |end: u32| {
            ranges
                .iter()
                .map(|&(a, b)| end.min(b + 1).saturating_sub(a))
                .sum::<u32>()
        };
        let size = below(0x110000);
        let start = below(48);
        let stop = size.min(below(90) + 1);
        let at = |i: u32| -> Option<char> {
            let mut rank = aufheben::scalar_rank(size, start, stop, i)?;
            for &(a, b) in &ranges {
                if rank <= b - a {
                    return char::from_u32(a + rank);
                }
                rank -= b - a + 1;
            }
            None
        };
        let valid = |x: &str| {
            (lo..=hi).contains(&x.chars().count())
                && x.chars()
                    .all(|c| ranges.iter().any(|&(a, b)| a <= c as u32 && c as u32 <= b))
        };
        let first = at(0)?.to_string();
        let text = if let Some(v) = slot {
            let mut s = String::new();
            if let Value::Text(codes) = v {
                for &c in codes {
                    s.push(char::from_u32(c)?);
                }
                if !valid(&s) {
                    if self.case.is_none() {
                        return None;
                    }
                    s = first.repeat(lo);
                }
            } else if self.case.is_none() {
                return None;
            } else {
                s = first.repeat(lo);
            }
            s
        } else {
            let case = self.case.as_mut()?;
            let mut pool = vec![first.repeat(lo)];
            if lo == 0 && hi > 0 {
                pool.push(String::new());
            }
            for n in 1..=2 {
                if lo <= n && n <= hi {
                    pool.push(first.repeat(n));
                }
            }
            for &s in STRINGS {
                if valid(s) {
                    pool.push(s.to_string());
                }
            }
            if let Some(i) = case.sized_example(pool.len()) {
                pool.remove(i)
            } else {
                let mut subset = Vec::new();
                for _ in 0..=case.alphabet_index(size.min(10), false)? {
                    subset.push(at(case.alphabet_index(size, true)?)?);
                }
                let mut s = String::new();
                for _ in 0..case.sized_length(lo, hi) {
                    s.push(subset[case.alphabet_index(subset.len() as u32, false)? as usize]);
                }
                s
            }
        };
        self.tape
            .values
            .push(Value::Text(text.chars().map(|c| c as u32).collect()));
        self.tape.bounds.push(Bounds::Text(lo, hi));
        let value = Json::Text(text).encode();
        let pairs = ranges
            .iter()
            .map(|(a, b)| format!("[{a},{b}]"))
            .collect::<Vec<_>>()
            .join(",");
        self.nodes.push(format!(r#"{{"type":"string","value":{value},"was_forced":false,"constraints":{{"min_size":{lo},"max_size":{hi},"intervals":[{pairs}]}}}}"#));
        Some(value)
    }
}

#[test]
fn preferred_ranks_cover_the_alphabet_once() {
    for n in [1, 48, 49, 90, 91, 256, 257] {
        let mut ranks: Vec<_> = (0..n)
            .map(|i| aufheben::scalar_rank(n, n.min(48), n.min(91), i).unwrap())
            .collect();
        assert_eq!(ranks[0], if n > 48 { 48 } else { n - 1 });
        ranks.sort_unstable();
        assert_eq!(ranks, (0..n).collect::<Vec<_>>());
    }
}

#[test]
fn replay_checks_scalars_and_binary_lengths() {
    use super::{json, replay};
    let text = json::parse(r#"{"kind":"text","alphabet":"😀a","minimum":1,"maximum":1}"#).unwrap();
    let bytes = json::parse(r#"{"kind":"binary","minimum":1,"maximum":1}"#).unwrap();
    for c in [0xd800, 0x110000, 98] {
        assert!(replay(&text, vec![Value::Text(vec![c])]).is_none());
    }
    assert!(replay(&bytes, vec![Value::Bytes(vec![0, 1])]).is_none());
    for (program, value, expected) in [
        (text, Value::Text(vec![0x1f600]), "😀"),
        (bytes, Value::Bytes(vec![255]), "/w=="),
    ] {
        let recorded = blob::uncompressed(&[value]);
        let event = replay(&program, blob::decode(&recorded).unwrap()).unwrap();
        assert!(event.contains(expected));
    }
}
