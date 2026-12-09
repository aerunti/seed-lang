// sieve.rs — Eratosthenes over one byte per candidate. n arrives on stdin.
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

fn main() {
    let n = read_number();
    let mut flags = vec![0u8; n];
    for i in 2..n {
        flags[i] = 1;
    }
    let mut p: usize = 2;
    while p * p < n {
        if flags[p] == 1 {
            let mut m = p * p;
            while m < n {
                flags[m] = 0;
                m += p;
            }
        }
        p += 1;
    }
    let mut count: i64 = 0;
    for i in 2..n {
        if flags[i] == 1 {
            count += 1;
        }
    }
    println!("{count}");
}
