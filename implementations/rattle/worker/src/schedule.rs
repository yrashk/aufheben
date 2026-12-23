// The same stable sweep for scalar, list and child passes. The input
// position breaks ties, including between idle passes.
pub fn promote<P: Copy>(passes: &mut [P], priorities: &[u8]) -> bool {
    assert_eq!(passes.len(), priorities.len());
    if aufheben::sweep_finished(priorities) {
        return false;
    }
    let previous = passes.to_vec();
    for (i, &p) in priorities.iter().enumerate() {
        let rank = aufheben::sweep_rank(priorities, p, i);
        passes[rank] = previous[i];
    }
    true
}

#[test]
fn stable_sweeps() {
    // Exhaust the actual priority alphabets at every supported width.
    for (width, radix) in [(3, 2usize), (7, 2), (8, 2), (11, 3), (14, 2)] {
        let mut priorities = vec![0; width];
        for mut pattern in 0..radix.pow(width as u32) {
            for p in &mut priorities {
                *p = (pattern % radix + 3 - radix) as u8;
                pattern /= radix;
            }
            let mut actual: Vec<_> = (0..width).collect();
            let mut expected = actual.clone();
            expected.sort_by_key(|&i| priorities[i]);
            assert_eq!(
                promote(&mut actual, &priorities),
                priorities.iter().any(|&p| p < 2)
            );
            assert_eq!(actual, expected);
        }
    }
}

#[test]
fn scalar_control_traces() {
    // Replay every possible sequence of 14 pass outcomes, then drain
    // idle passes. Pass six probes neighbors once even on improvement.
    for outcomes in 0..(1u32 << 14) {
        let mut order = [0, 1, 2, 3, 4, 5, 6];
        let mut expected = Vec::new();
        let mut bits = outcomes;
        loop {
            let mut changed = [false; 7];
            for pass in order {
                loop {
                    expected.push(pass);
                    let success = bits & 1 == 1;
                    bits >>= 1;
                    changed[pass] |= success;
                    if !success || pass == 6 {
                        break;
                    }
                }
            }
            if !changed.contains(&true) {
                break;
            }
            order.sort_by_key(|&pass| !changed[pass]);
        }

        let mut actual = [0, 1, 2, 3, 4, 5, 6];
        let mut priority = [2; 7];
        let mut ticket = 7;
        let mut bits = outcomes;
        let mut rank = 14;
        for pass in expected {
            let i = aufheben::scalar_slot(ticket).unwrap();
            assert_eq!(actual[i], pass);
            let before = rank;
            if bits & 1 == 1 {
                priority[i] = 1;
                rank -= 1;
            }
            bits >>= 1;
            ticket = aufheben::scalar_next(ticket, before, rank, pass != 6);
            if ticket == 7 {
                assert!(promote(&mut actual, &priority));
                priority = [2; 7];
            }
        }
        assert_eq!(ticket, 0);
    }
}
