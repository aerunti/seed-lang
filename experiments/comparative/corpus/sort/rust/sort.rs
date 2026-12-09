// sort.rs — deterministic LCG bytes in [0,250], in-place heapsort, then four
// observations of the sorted result. n arrives on stdin.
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
    let mut a = vec![0u8; n];

    let mut v: i64 = 1;
    for i in 0..n {
        v = (v * 1103515245 + 12345) % 2147483647;
        a[i] = (v % 251) as u8;
    }

    let mut start: isize = n as isize / 2 - 1;
    while start >= 0 {
        let mut root = start as usize;
        while root * 2 + 1 < n {
            let mut child = root * 2 + 1;
            if child + 1 < n && a[child] < a[child + 1] {
                child += 1;
            }
            if a[root] >= a[child] {
                break;
            }
            a.swap(root, child);
            root = child;
        }
        start -= 1;
    }

    let mut end = n - 1;
    while end > 0 {
        a.swap(0, end);
        let mut root: usize = 0;
        while root * 2 + 1 < end {
            let mut child = root * 2 + 1;
            if child + 1 < end && a[child] < a[child + 1] {
                child += 1;
            }
            if a[root] >= a[child] {
                break;
            }
            a.swap(root, child);
            root = child;
        }
        end -= 1;
    }

    let mut runs: i64 = 1;
    for i in 1..n {
        if a[i] != a[i - 1] {
            runs += 1;
        }
    }
    println!("{}", a[0]);
    println!("{}", a[n / 2]);
    println!("{}", a[n - 1]);
    println!("{runs}");
}
