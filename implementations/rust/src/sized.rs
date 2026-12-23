//! Whole byte strings and Unicode scalar sequences are single choices.
use super::{Choice, Phase, Stream, TestCase, Value};

fn length(r: &mut Stream, lo: usize, hi: usize) -> usize {
    if lo == hi {
        return lo;
    }
    let p = 1.0 - 1.0 / (2.0 + (lo.max(5) as f64).min((hi - lo) as f64 / 2.0));
    let u = r.unit();
    if u == 0.0 {
        hi
    } else {
        hi.min(lo + (u.ln() / p.ln()) as usize)
    }
}

fn sample<T: Clone>(
    r: Option<&mut Stream>,
    pool: &[T],
    generate: impl FnOnce(&mut Stream) -> T,
) -> T {
    let Some(r) = r else { return pool[0].clone() };
    if r.unit() < (pool.len() as f64 * 0.01).min(0.5) {
        pool[r.index(pool.len())].clone()
    } else {
        generate(r)
    }
}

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
    let mut pieces: Ranges = include
        .chars()
        .map(|c| {
            assert!(!exclude.contains(c));
            (c as u32, c as u32)
        })
        .collect();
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

impl TestCase {
    pub fn binary(&self, lo: usize, hi: usize) -> Vec<u8> {
        assert!(lo <= hi && hi <= u32::MAX as usize);
        let mut s = self.0.borrow_mut();
        let value = match s.next() {
            Some(Value::Bytes(v)) if (lo..=hi).contains(&v.len()) => v,
            Some(_) if s.phase == Phase::Generate => vec![0; lo],
            Some(_) => panic!("invalid bytes choice"),
            None => {
                let mut pool = vec![vec![0; lo]];
                if lo == 0 && hi > 0 {
                    pool.push(vec![0])
                }
                if lo <= 1 && hi >= 1 {
                    pool.push(vec![255])
                }
                sample(s.rng.as_mut(), &pool, |r| {
                    (0..length(r, lo, hi))
                        .map(|_| (r.word() >> 32) as u8)
                        .collect()
                })
            }
        };
        s.nodes.push(Choice::Bytes {
            lo,
            hi,
            value: value.clone(),
        });
        value
    }

    /// Bounds count Unicode scalar values. None allows every scalar.
    pub fn text(&self, lo: usize, hi: usize, alphabet: Option<&str>) -> String {
        let ranges = match alphabet {
            Some(chars) => merge(chars.chars().map(|c| (c as u32, c as u32)).collect()),
            None => vec![(0, 0xd7ff), (0xe000, 0x10ffff)],
        };
        self.scalar_text(lo, hi, ranges)
    }

    /// Apply scalar bounds and explicit inclusions within the encoding.
    pub fn character(&self, lo: u32, hi: u32, codec: &str, include: &str, exclude: &str) -> char {
        let limit = match codec {
            "ascii" => 127,
            "latin-1" | "iso-8859-1" => 255,
            "utf-8" => 0x10ffff,
            _ => panic!("unsupported encoding"),
        };
        assert!(lo <= hi && hi <= 0x10ffff && include.chars().all(|c| c as u32 <= limit));
        self.scalar_text(1, 1, filtered(lo, hi.min(limit), include, exclude))
            .chars()
            .next()
            .unwrap()
    }

    fn scalar_text(&self, lo: usize, hi: usize, ranges: Ranges) -> String {
        assert!(lo <= hi && hi <= u32::MAX as usize);
        if ranges.is_empty() {
            assert_eq!(lo, 0);
            return String::new();
        }
        let below = |n: u32| {
            ranges
                .iter()
                .map(|&(a, b)| n.min(b + 1).saturating_sub(a) as usize)
                .sum::<usize>()
        };
        let size = below(0x110000);
        let start = below(48);
        let stop = size.min(below(90) + 1);
        let at = |i: usize| {
            let mut j = if i < stop - start {
                i + start
            } else if i < stop {
                stop - 1 - i
            } else {
                i
            };
            for &(a, b) in &ranges {
                let n = (b - a + 1) as usize;
                if j < n {
                    return char::from_u32(a + j as u32).unwrap();
                }
                j -= n;
            }
            unreachable!()
        };
        let valid = |x: &str| {
            (lo..=hi).contains(&x.chars().count())
                && x.chars()
                    .all(|c| ranges.iter().any(|&(a, b)| (a..=b).contains(&(c as u32))))
        };
        let first = at(0).to_string();
        let mut s = self.0.borrow_mut();
        let value = match s.next() {
            Some(Value::Text(v)) if valid(&v) => v,
            Some(_) if s.phase == Phase::Generate => first.repeat(lo),
            Some(_) => panic!("invalid text choice"),
            None => {
                let mut pool = vec![first.repeat(lo)];
                if lo == 0 && hi > 0 {
                    pool.push(String::new())
                }
                for n in 1..=2 {
                    if (lo..=hi).contains(&n) {
                        pool.push(first.repeat(n))
                    }
                }
                pool.extend(STRINGS.iter().filter(|s| valid(s)).map(|&s| s.to_owned()));
                sample(s.rng.as_mut(), &pool, |r| {
                    let subset: Vec<_> = (0..=r.index(size.min(10)))
                        .map(|_| {
                            at(if size <= 256 {
                                r.index(size)
                            } else if r.unit() < 0.2 {
                                256 + r.index(size - 256)
                            } else {
                                r.index(256)
                            })
                        })
                        .collect();
                    (0..length(r, lo, hi))
                        .map(|_| subset[r.index(subset.len())])
                        .collect()
                })
            }
        };
        s.nodes.push(Choice::Text {
            lo,
            hi,
            ranges,
            value: value.clone(),
        });
        value
    }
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
