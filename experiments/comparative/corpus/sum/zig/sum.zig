// sum.zig — Σ i for i in [0,n). n arrives on stdin so no compiler can close
// the form: every target does the same per-iteration work.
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

pub fn main() void {
    const n = readNumber();
    var total: i64 = 0;
    var i: i64 = 0;
    while (i < n) : (i += 1) total += i;
    std.io.getStdOut().writer().print("{d}\n", .{total}) catch {};
}
