use std::io::Read;

fn main() {
    let mut data = Vec::new();
    std::io::stdin().read_to_end(&mut data).expect("stdin");
    let mut keys: Vec<i64> = Vec::new();
    let mut pos = 0;
    while pos < data.len() {
        let mut key: i64 = 0;
        while pos < data.len() && data[pos] != b'\t' {
            let c = data[pos];
            if c.is_ascii_digit() {
                key = key * 10 + (c - b'0') as i64;
            }
            pos += 1;
        }
        keys.push(key);
        while pos < data.len() && data[pos] != b'\n' {
            pos += 1;
        }
        pos += 1;
    }
    if keys.is_empty() {
        println!("0 0 0 0 0");
        return;
    }
    keys.sort_unstable();
    let count = keys.len();
    let mut sum: i64 = 0;
    let mut i = 0;
    while i < count {
        sum += keys[i];
        i += 100;
    }
    println!("{} {} {} {} {}", count, keys[0], keys[count - 1], keys[count / 2], sum);
}
