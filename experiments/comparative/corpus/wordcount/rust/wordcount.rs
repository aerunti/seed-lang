use std::io::Read;

fn main() {
    let mut data = Vec::new();
    std::io::stdin().read_to_end(&mut data).expect("stdin");
    let mut lines: u64 = 0;
    let mut words: u64 = 0;
    let mut in_word = false;
    for &c in &data {
        if c == b'\n' {
            lines += 1;
        }
        let space = c == b' ' || c == b'\t' || c == b'\n' || c == b'\r';
        if space {
            in_word = false;
        } else if !in_word {
            words += 1;
            in_word = true;
        }
    }
    if !data.is_empty() && data[data.len() - 1] != b'\n' {
        lines += 1;
    }
    println!("{} {} {}", lines, words, data.len());
}
