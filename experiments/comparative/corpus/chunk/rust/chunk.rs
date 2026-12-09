// chunk.rs — Rust control for chunk.sd: slices are passed as &[u8] views,
// no per-call copy; seed-core passes the bytes slice by value. n on stdin.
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

fn checksum(b: &[u8]) -> i64 {
    let mut acc: i64 = 0;
    for (i, &x) in b.iter().enumerate() {
        acc += x as i64 * ((i % 7) + 1) as i64;
    }
    acc
}

fn main() {
    let n = read_number();
    let mut data = vec![0u8; n];
    let mut v: i64 = 1;
    for x in data.iter_mut() {
        v = (v * 1103515245 + 12345) % 2147483647;
        *x = (v % 256) as u8;
    }
    let mut total: i64 = 0;
    let mut off = 0;
    while off < n {
        let hi = std::cmp::min(off + 64, n);
        total += checksum(&data[off..hi]);
        off = hi;
    }
    println!("{total}");
}
