// prime.rs — count primes below n by 6k±1 trial division. n arrives on stdin.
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

fn is_prime(value: i64) -> bool {
    if value <= 1 {
        return false;
    }
    if value <= 3 {
        return true;
    }
    if value % 2 == 0 {
        return false;
    }
    if value % 3 == 0 {
        return false;
    }
    let mut d: i64 = 5;
    while d * d <= value {
        if value % d == 0 {
            return false;
        }
        if value % (d + 2) == 0 {
            return false;
        }
        d += 6;
    }
    true
}

fn main() {
    let n = read_number();
    let mut count: i64 = 0;
    for i in 2..n {
        if is_prime(i) {
            count += 1;
        }
    }
    println!("{count}");
}
