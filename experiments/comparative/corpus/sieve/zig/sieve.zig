// sieve.zig — Eratosthenes over one byte per candidate, the same three passes
// as every other target: zeroed allocation, fill ones, mark, count.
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

pub fn main() !void {
    const n = readNumber();
    const nsz: usize = @intCast(n);
    const flags = try std.heap.page_allocator.alloc(u8, nsz);
    defer std.heap.page_allocator.free(flags);
    @memset(flags, 0);
    var i: usize = 2;
    while (i < nsz) : (i += 1) flags[i] = 1;
    var p: usize = 2;
    while (p * p < nsz) : (p += 1) {
        if (flags[p] == 1) {
            var m = p * p;
            while (m < nsz) : (m += p) flags[m] = 0;
        }
    }
    var count: i64 = 0;
    i = 2;
    while (i < nsz) : (i += 1) {
        if (flags[i] == 1) count += 1;
    }
    try std.io.getStdOut().writer().print("{d}\n", .{count});
}
