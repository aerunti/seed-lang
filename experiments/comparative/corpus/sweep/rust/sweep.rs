// sweep.rs — Rust control for sweep.sd: one fresh Vec per round, dropped at
// the end of the iteration. n on stdin: rounds.
use std::io::Read;

fn read_number() -> usize {
    let mut data = Vec::new();
    std::io::stdin().read_to_end(&mut data).expect("stdin");
    let mut value: usize = 0;
    for byte in data {
        if byte >= b'0' && byte <= b'9' {
            value = value * 10 + (byte - b'0') as usize;
        }
    }
    value
}

fn score(v: &[i64]) -> i64 {
    let mut acc: i64 = 0;
    for (i, &x) in v.iter().enumerate() {
        acc += x * ((i % 8) + 1) as i64;
    }
    acc
}

fn main() {
    let rounds = read_number();
    let mut v: i64 = 1;
    let mut total: i64 = 0;
    for _ in 0..rounds {
        let mut xs: Vec<i64> = Vec::with_capacity(8);
        for _ in 0..8 {
            v = (v * 1103515245 + 12345) % 2147483647;
            xs.push(v % 1000);
        }
        total += score(&xs);
    }
    println!("{total}");
}
