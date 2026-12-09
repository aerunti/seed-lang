// sweep.zig — a fresh 8-element array per round, scored, then dead. Zig has no
// cheap general-purpose heap for eight words, so the direct spelling is a stack
// array: this row prices "the compiler can see the lifetime", which is the
// other side of the policy seed-core pays for.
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

fn score(xs: []const i64) i64 {
    var acc: i64 = 0;
    for (xs, 0..) |x, i| acc += x * @as(i64, @intCast(i % 8 + 1));
    return acc;
}

pub fn main() void {
    const rounds = readNumber();
    var v: i64 = 1;
    var total: i64 = 0;
    var i: i64 = 0;
    while (i < rounds) : (i += 1) {
        var xs: [8]i64 = undefined;
        for (&xs) |*x| {
            v = @mod(v * 1103515245 + 12345, 2147483647);
            x.* = @mod(v, 1000);
        }
        total += score(&xs);
    }
    std.io.getStdOut().writer().print("{d}\n", .{total}) catch {};
}
