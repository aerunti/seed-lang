// collatz.rs — longest total stopping time below n. n arrives on stdin.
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

fn steps(mut value: i64) -> i64 {
    let mut count: i64 = 0;
    while value > 1 {
        if value % 2 == 0 {
            value /= 2;
        } else {
            value = 3 * value + 1;
        }
        count += 1;
    }
    count
}

fn main() {
    let n = read_number();
    let mut best: i64 = 0;
    for i in 1..n {
        let s = steps(i);
        if s > best {
            best = s;
        }
    }
    println!("{best}");
}
