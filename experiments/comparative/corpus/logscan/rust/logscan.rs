use std::io::Read;

fn main() {
    let mut data = Vec::new();
    std::io::stdin().read_to_end(&mut data).expect("stdin");
    let mut lines: u64 = 0;
    for &c in &data {
        if c == b'\n' {
            lines += 1;
        }
    }
    if !data.is_empty() && data[data.len() - 1] != b'\n' {
        lines += 1;
    }
    let errors = data.windows(5).filter(|w| *w == b"ERROR").count();
    let warns = data.windows(4).filter(|w| *w == b"WARN").count();
    println!("{} {} {}", lines, errors, warns);
}
