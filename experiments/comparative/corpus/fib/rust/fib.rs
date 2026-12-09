// fib.rs — naive recursive Fibonacci of n. n arrives on stdin.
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

fn fib(n: i64) -> i64 {
    if n <= 1 {
        return n;
    }
    fib(n - 1) + fib(n - 2)
}

fn main() {
    let n = read_number();
    println!("{}", fib(n));
}
