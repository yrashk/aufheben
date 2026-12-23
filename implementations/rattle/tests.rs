use stream::Runner;

// Test transport only. Receives program parameters, never expected values.
fn main() {
    use std::io::{self, BufRead};
    for line in io::stdin().lock().lines() {
        let line = line.unwrap();
        let mut args = line.split_whitespace();
        let seed = args.next().unwrap().parse().unwrap();
        let count: usize = args.next().unwrap().parse().unwrap();
        let mut runner = Runner::new(seed, count);
        let kind = args.next().unwrap();
        let lo = args.next().unwrap().parse().unwrap();
        let hi = args.next().unwrap().parse().unwrap();
        for _ in 0..count {
            let mut case = runner.next_case();
            let draw = match kind {
                "boolean" => case.boolean(0.5).unwrap() as i32,
                "integer" => case.integer(lo, hi).unwrap(),
                _ => panic!("unsupported test kind"),
            };
            print!("{draw} ");
        }
        println!();
    }
}
