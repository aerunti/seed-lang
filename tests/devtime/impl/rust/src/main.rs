// logstats - deterministic log aggregation (Rust, standard library only).
//
// Usage:
//   logstats --file <path> [--level <LEVEL>] [--top N]
//   logstats -h | --help

use std::collections::HashMap;
use std::env;
use std::ffi::{OsStr, OsString};
use std::fs;
use std::io::{self, Write};
use std::path::PathBuf;
use std::process;

const LEVEL_NAMES: [&str; 4] = ["DEBUG", "INFO", "WARN", "ERROR"];
const LEVEL_BYTES: [&[u8]; 4] = [b"DEBUG", b"INFO", b"WARN", b"ERROR"];
const MAX_TOP: u64 = 1_000_000;

struct Config {
    file: PathBuf,
    level: Option<usize>,
    top: u64,
}

fn usage_line() -> &'static str {
    "usage: logstats --file <path> [--level <LEVEL>] [--top N]"
}

fn print_help() {
    let text = format!(
        "{}\n       logstats -h\n       logstats --help\n\n\
         Reads a log file and prints total/valid/malformed line counts,\n\
         plus the most frequent message per level.\n\n\
         Options:\n\
         \x20 --file <path>    input file (required, exactly once)\n\
         \x20 --level <LEVEL>  only print this level: DEBUG, INFO, WARN, ERROR\n\
         \x20 --top N         max messages per level, 1..=1000000 (default 3)\n",
        usage_line()
    );
    let stdout = io::stdout();
    let mut lock = stdout.lock();
    let _ = lock.write_all(text.as_bytes());
    let _ = lock.flush();
}

fn usage_error(msg: &str) -> ! {
    eprintln!("error: {}", msg);
    process::exit(2);
}

fn io_error(msg: &str) -> ! {
    eprintln!("error: {}", msg);
    process::exit(1);
}

fn parse_top(value: &OsStr) -> u64 {
    let text = match value.to_str() {
        Some(t) => t,
        None => usage_error("invalid value for --top: expected a decimal integer"),
    };
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        usage_error("invalid value for --top: expected a decimal integer");
    }
    let mut n: u64 = 0;
    for b in text.bytes() {
        n = match n.checked_mul(10).and_then(|v| v.checked_add((b - b'0') as u64)) {
            Some(v) => v,
            None => usage_error("invalid value for --top: out of range"),
        };
    }
    if n < 1 || n > MAX_TOP {
        usage_error("invalid value for --top: must be between 1 and 1000000");
    }
    n
}

fn parse_level(value: &OsStr) -> usize {
    let text = match value.to_str() {
        Some(t) => t,
        None => usage_error("invalid value for --level"),
    };
    for (i, name) in LEVEL_NAMES.iter().enumerate() {
        if text == *name {
            return i;
        }
    }
    usage_error("invalid value for --level: expected DEBUG, INFO, WARN or ERROR");
}

fn parse_args() -> Config {
    let args: Vec<OsString> = env::args_os().skip(1).collect();

    if args.len() == 1 && (args[0] == OsStr::new("-h") || args[0] == OsStr::new("--help")) {
        print_help();
        process::exit(0);
    }

    let mut file: Option<PathBuf> = None;
    let mut level: Option<usize> = None;
    let mut top: u64 = 3;
    let mut top_set = false;

    let mut i = 0usize;
    while i < args.len() {
        let arg = &args[i];
        if arg == OsStr::new("--file") {
            if file.is_some() {
                usage_error("--file specified more than once");
            }
            i += 1;
            if i >= args.len() {
                usage_error("--file requires a path");
            }
            file = Some(PathBuf::from(&args[i]));
        } else if arg == OsStr::new("--level") {
            if level.is_some() {
                usage_error("--level specified more than once");
            }
            i += 1;
            if i >= args.len() {
                usage_error("--level requires a value");
            }
            level = Some(parse_level(&args[i]));
        } else if arg == OsStr::new("--top") {
            if top_set {
                usage_error("--top specified more than once");
            }
            i += 1;
            if i >= args.len() {
                usage_error("--top requires a value");
            }
            top = parse_top(&args[i]);
            top_set = true;
        } else if arg == OsStr::new("-h") || arg == OsStr::new("--help") {
            // Help is only valid as the sole argument (handled above).
            usage_error("help option must be used alone");
        } else {
            usage_error(&format!("unknown argument: {}", arg.to_string_lossy()));
        }
        i += 1;
    }

    let file = match file {
        Some(p) => p,
        None => usage_error("missing required --file <path>"),
    };

    Config { file, level, top }
}

/// Returns (level index, message) when the line matches the valid form.
fn parse_line(line: &[u8]) -> Option<(usize, &[u8])> {
    if line.len() < 24 {
        return None;
    }
    for i in 0..19 {
        let b = line[i];
        let ok = match i {
            4 | 7 => b == b'-',
            10 => b == b' ',
            13 | 16 => b == b':',
            _ => b.is_ascii_digit(),
        };
        if !ok {
            return None;
        }
    }
    if line[19] != b' ' {
        return None;
    }
    let rest = &line[20..];
    for (idx, name) in LEVEL_BYTES.iter().enumerate() {
        if rest.starts_with(name) {
            let after = &rest[name.len()..];
            if after.is_empty() {
                return Some((idx, &[]));
            }
            if after[0] == b' ' {
                return Some((idx, &after[1..]));
            }
        }
    }
    None
}

fn aggregate(data: &[u8]) -> (u64, u64, [u64; 4], [HashMap<Vec<u8>, u64>; 4]) {
    let mut total: u64 = 0;
    let mut valid: u64 = 0;
    let mut counts: [u64; 4] = [0; 4];
    let mut maps: [HashMap<Vec<u8>, u64>; 4] = std::array::from_fn(|_| HashMap::new());

    if !data.is_empty() {
        let n = data.len();
        let mut start = 0usize;
        loop {
            let line: &[u8];
            match data[start..].iter().position(|&b| b == b'\n') {
                Some(offset) => {
                    let end = start + offset;
                    let mut raw = &data[start..end];
                    // A CR only counts as part of CRLF when a LF follows it.
                    if raw.last() == Some(&b'\r') {
                        raw = &raw[..raw.len() - 1];
                    }
                    line = raw;
                    total += 1;
                    if let Some((idx, msg)) = parse_line(line) {
                        valid += 1;
                        counts[idx] += 1;
                        *maps[idx].entry(msg.to_vec()).or_insert(0) += 1;
                    }
                    start = end + 1;
                    if start >= n {
                        break;
                    }
                }
                None => {
                    // Unterminated final line: a trailing CR is data, not CRLF.
                    line = &data[start..];
                    total += 1;
                    if let Some((idx, msg)) = parse_line(line) {
                        valid += 1;
                        counts[idx] += 1;
                        *maps[idx].entry(msg.to_vec()).or_insert(0) += 1;
                    }
                    break;
                }
            }
        }
    }

    (total, valid, counts, maps)
}

fn render(cfg: &Config, total: u64, valid: u64, counts: &[u64; 4], maps: &[HashMap<Vec<u8>, u64>; 4]) -> Vec<u8> {
    let mut out: Vec<u8> = Vec::with_capacity(4096);
    let malformed = total - valid;
    out.extend_from_slice(format!("total={}\n", total).as_bytes());
    out.extend_from_slice(format!("valid={}\n", valid).as_bytes());
    out.extend_from_slice(format!("malformed={}\n", malformed).as_bytes());

    for idx in 0..4 {
        if let Some(filter) = cfg.level {
            if idx != filter {
                continue;
            }
        } else if counts[idx] == 0 {
            continue;
        }

        out.extend_from_slice(
            format!("level={} count={}\n", LEVEL_NAMES[idx], counts[idx]).as_bytes(),
        );

        let mut entries: Vec<(&Vec<u8>, &u64)> = maps[idx].iter().collect();
        entries.sort_unstable_by(|a, b| {
            b.1.cmp(a.1)
                .then_with(|| a.0.as_slice().cmp(b.0.as_slice()))
        });

        for (msg, count) in entries.into_iter().take(cfg.top as usize) {
            out.extend_from_slice(format!("{}\t", count).as_bytes());
            out.extend_from_slice(msg);
            out.push(b'\n');
        }
    }

    out
}

fn main() {
    let cfg = parse_args();

    let data = match fs::read(&cfg.file) {
        Ok(d) => d,
        Err(e) => io_error(&format!("cannot read '{}': {}", cfg.file.display(), e)),
    };

    let (total, valid, counts, maps) = aggregate(&data);
    let out = render(&cfg, total, valid, &counts, &maps);

    let stdout = io::stdout();
    let mut lock = stdout.lock();
    if let Err(e) = lock.write_all(&out).and_then(|_| lock.flush()) {
        if e.kind() != io::ErrorKind::BrokenPipe {
            io_error(&format!("cannot write output: {}", e));
        }
        process::exit(1);
    }
}
