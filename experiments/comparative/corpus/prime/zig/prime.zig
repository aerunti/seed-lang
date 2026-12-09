// prime.zig — count primes below n by 6k±1 trial division. n arrives on stdin.
const std = @import("std");

fn readNumber() i64 {
    var v: i64 = 0;
    var buf: [4096]u8 = undefined;
    const in = std.io.getStdIn();
    while (true) {
        const got = in.read(&buf) catch return v;
        if (got == 0) break;
        for (buf[0..got]) |c| {
            if (c >= '0' and c <= '9') v = v * 10 + @as(i64, c - '0');
        }
    }
    return v;
}

fn isPrime(value: i64) bool {
    if (value <= 1) return false;
    if (value <= 3) return true;
    if (@rem(value, 2) == 0) return false;
    if (@rem(value, 3) == 0) return false;
    var d: i64 = 5;
    while (d * d <= value) : (d += 6) {
        if (@rem(value, d) == 0) return false;
        if (@rem(value, d + 2) == 0) return false;
    }
    return true;
}

pub fn main() void {
    const n = readNumber();
    var count: i64 = 0;
    var i: i64 = 2;
    while (i < n) : (i += 1) {
        if (isPrime(i)) count += 1;
    }
    std.io.getStdOut().writer().print("{d}\n", .{count}) catch {};
}
