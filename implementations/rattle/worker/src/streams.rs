// A child reserves a slot in its parent at creation. Draws are returned in
// callback order, but nodes and failure tapes follow the ownership tree.
use super::{blob, integer_json, verdict, Bounds, Draw, Json, Tape, Value};
use aufheben::stream::Case;

struct Frame {
    draw: Draw,
    parent: usize,
    slot: usize,
    depth: u32,
    spans: Vec<String>,
}

impl Frame {
    fn span(&mut self, integer: bool) {
        let start = self.draw.nodes.len();
        let present = self.draw.case.is_some() || start < self.draw.prefix.len();
        let end = start + usize::from(present);
        // Portable generator and primitive labels from the pinned oracle.
        let labels = if integer {
            ["12151622342271564127", "4292566895643532246"]
        } else {
            ["11831254163728645249", "14264759746430117512"]
        };
        for label in labels {
            self.spans
                .push(format!(r#"["{label}",{start},{end},false]"#));
        }
    }
}

pub fn execute(root: &mut Draw, p: &Json) -> Option<(String, bool)> {
    let mut children: Vec<Frame> = Vec::new();
    let mut values = Vec::new();
    let steps = p.get("steps")?.array()?;
    if steps.len() > 4096 {
        return None;
    }
    let mut complete = true;
    for step in steps {
        let args = step.array()?;
        let kind = args.first()?.text()?;
        let owner = args.get(1)?.number()?.parse::<usize>().ok()?;
        let (draw, depth) = if owner == 0 {
            (&mut *root, 0)
        } else {
            let frame = children.get_mut(owner - 1)?;
            if kind != "clone" {
                frame.span(kind == "int");
            }
            (&mut frame.draw, frame.depth)
        };
        let slot = draw.nodes.len();
        if draw.case.is_none() && slot >= draw.prefix.len() {
            complete = false;
            break;
        }
        match kind {
            "clone" => {
                let prefix = match draw.prefix.get(slot) {
                    Some(Value::Child(xs)) => xs.clone(),
                    None => Vec::new(),
                    _ => return None,
                };
                let case = draw.case.as_mut().map(Case::child);
                draw.nodes.push(String::new());
                draw.tape.values.push(Value::Child(Vec::new()));
                draw.tape.bounds.push(Bounds::Child);
                let child = Draw {
                    case,
                    prefix,
                    nodes: Vec::new(),
                    tape: Tape::default(),
                    remaining: 4096,
                };
                children.push(Frame {
                    draw: child,
                    parent: owner,
                    slot,
                    depth: aufheben::child_depth(depth)?,
                    spans: Vec::new(),
                });
            }
            "int" => {
                let (lo, hi) = if args.len() == 2 {
                    (p.int("lo")?, p.int("hi")?)
                } else {
                    (
                        args.get(2)?.number()?.parse().ok()?,
                        args.get(3)?.number()?.parse().ok()?,
                    )
                };
                let group = draw.tape.start("integer");
                let x = draw.integer(lo, hi)?;
                draw.tape.end(group);
                values.push(integer_json(x));
            }
            "boolean" => {
                let group = draw.tape.start("boolean");
                let raw = draw.tape.start("raw.bool");
                let b = match draw.prefix.get(slot) {
                    Some(Value::Flag(b)) => *b,
                    None => draw.case.as_mut()?.boolean(0.5)?,
                    _ => return None,
                };
                draw.flag(0.5, b, false);
                draw.tape.end(raw);
                draw.tape.end(group);
                values.push(b.to_string());
            }
            _ => return None,
        }
    }
    while let Some(child) = children.pop() {
        let parent = if child.parent == 0 {
            &mut *root
        } else {
            &mut children.get_mut(child.parent - 1)?.draw
        };
        let nodes = child.draw.nodes.join(",");
        let spans = child.spans.join(",");
        parent.nodes[child.slot] = format!(
            r#"{{"type":"clone","value":[{nodes}],"constraints":{{"spans":[{spans}]}},"was_forced":false}}"#
        );
        parent.tape.values[child.slot] = Value::Child(child.draw.tape.values);
    }
    Some((format!("[{}]", values.join(",")), complete))
}

pub fn failure(p: &Json, trace: &mut Vec<String>, initial: &[Value]) -> Option<String> {
    let reduce = p.get("shrink") == Some(&Json::Bool(true));
    let mut draw = Draw {
        case: None,
        prefix: initial.to_vec(),
        tape: Tape::default(),
        nodes: Vec::new(),
        remaining: 4096,
    };
    let draws = draw.draws(p)?;
    if verdict(p, &draws, false)? != "fail" || draw.tape.values != initial {
        return None;
    }
    for _ in 0..if reduce { 5 } else { 4 } {
        trace.push(format!(
            r#"{{"phase":"unreported","draws":{draws},"verdict":"fail","choice_nodes":null}}"#
        ));
    }
    if reduce {
        let mut invalid = false;
        let best = super::leaves::reduce(p, initial, &mut |prefix, eligible| {
            let mut trial = Draw {
                case: None,
                prefix: prefix.to_vec(),
                nodes: Vec::new(),
                tape: Tape::default(),
                remaining: 4096,
            };
            let Some((draws, complete)) = execute(&mut trial, p) else {
                invalid = true;
                return false;
            };
            let result = if complete {
                verdict(p, &draws, false).unwrap_or("interrupted")
            } else {
                "interrupted"
            };
            let nodes = trial.nodes.join(",");
            let fails = result == "fail" && trial.tape.values == prefix;
            let accepted = eligible && fails;
            trace.push(format!(r#"{{"phase":"shrink","choice_nodes":[{nodes}],"draws":{draws},"verdict":"{result}","accepted":{accepted}}}"#));
            fails
        })?;
        if invalid {
            return None;
        }
        draw = Draw {
            case: None,
            prefix: best,
            nodes: Vec::new(),
            tape: Tape::default(),
            remaining: 4096,
        };
    }
    let draws = if reduce { draw.draws(p)? } else { draws };
    if verdict(p, &draws, false)? != "fail" {
        return None;
    }
    let nodes = draw.nodes.join(",");
    let blob = blob::encode(&draw.tape.values);
    trace.push(format!(
        r#"{{"phase":"final","draws":{draws},"verdict":"fail","choice_nodes":[{nodes}]}}"#
    ));
    Some(format!(
        r#"{{"status":"fail","draws":{draws},"blob":"{blob}"}}"#
    ))
}

#[test]
fn nested_streams_preserve_ownership() {
    use super::{json, replay};
    use Value::{Child, Flag, Int};
    let program=json::parse(r#"{"kind":"streams","lo":0,"hi":3,"steps":[["clone",0],["int",1],["clone",1],["boolean",2]],"fail_at":0}"#).unwrap();
    let choices = vec![Child(vec![Int(0), Child(vec![Flag(false)])])];
    let encoded = blob::encode(&choices);
    assert_eq!(encoded, "AAEAAAAFAgAAAAAKAQAAAAAFAQAAAAEA");
    let response = replay(&program, blob::decode(&encoded).unwrap()).unwrap();
    assert!(response.contains("\"draws\":[0,false]"));
    assert!(replay(
        &program,
        vec![Child(vec![Int(0)]), Child(vec![Flag(false)])]
    )
    .is_none());
    assert!(replay(
        &program,
        vec![Child(vec![Int(4), Child(vec![Flag(false)])])]
    )
    .is_none());
    assert_eq!(aufheben::child_depth(99), Some(100));
    assert_eq!(aufheben::child_depth(100), None);
}
