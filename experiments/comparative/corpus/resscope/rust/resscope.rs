// resscope.rs — Rust control for resscope.sd: file created, written and
// dropped every round; the checksum is read back before the buffer dies.
// n on stdin: rounds.
use std::io::{Read, Write};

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
    let rounds = read_number();
    let mut b = vec![0u8; 4096];
    let mut v: i64 = 1;
    let mut acc: i64 = 0;
    for _ in 0..rounds {
        for j in 0..16 {
            v = (v * 1103515245 + 12345) % 2147483647;
            b[j] = (v % 251) as u8;
        }
        let mut f = std::fs::File::create("/dev/null").expect("open");
        f.write_all(&b).expect("write");
        acc += b[0] as i64 + b[15] as i64;
    }
    println!("{acc}");
}
