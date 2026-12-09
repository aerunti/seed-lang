// collatz.zig — longest total stopping time below n. n arrives on stdin.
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

fn steps(start: i64) i64 {
    var value = start;
    var count: i64 = 0;
    while (value > 1) {
        value = if (@rem(value, 2) == 0) @divTrunc(value, 2) else 3 * value + 1;
        count += 1;
    }
    return count;
}

pub fn main() void {
    const n = readNumber();
    var best: i64 = 0;
    var i: i64 = 1;
    while (i < n) : (i += 1) {
        const s = steps(i);
        if (s > best) best = s;
    }
    std.io.getStdOut().writer().print("{d}\n", .{best}) catch {};
}
