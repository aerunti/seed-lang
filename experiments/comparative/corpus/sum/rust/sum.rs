// sum.rs — Σ i for i in [0,n). n arrives on stdin so no compiler can close the
// form: every target does the same per-iteration work.
use std::io::Read;

fn read_number() -> i64 {
    let mut data = Vec::new();
    std::io::stdin().read_to_end(&mut data).expect("stdin");
    let mut value: i64 = 0;
    for byte in data {
        if byte >= b'0' && byte <= b'9' {
            value = value * 10 + (byte - b'0') as i64;
        }
    }
    value
}

fn main() {
    let n = read_number();
    let mut total: i64 = 0;
    for i in 0..n {
        total += i;
    }
    println!("{total}");
}
