// chunk.zig — weighted checksum of an LCG payload in 64-byte windows. Zig
// passes a sub-slice (a view), the natural form here; seed-core copies the
// slice by value, and that copy is what the chunk ratio prices.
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

fn checksum(b: []const u8) i64 {
    var acc: i64 = 0;
    for (b, 0..) |c, i| acc += @as(i64, c) * @as(i64, @intCast(i % 7 + 1));
    return acc;
}

pub fn main() !void {
    const n: usize = @intCast(readNumber());
    const data = try std.heap.page_allocator.alloc(u8, n);
    defer std.heap.page_allocator.free(data);

    var v: i64 = 1;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        v = @mod(v * 1103515245 + 12345, 2147483647);
        data[i] = @intCast(@mod(v, 256));
    }

    var total: i64 = 0;
    var off: usize = 0;
    while (off < n) {
        var hi = off + 64;
        if (hi > n) hi = n;
        total += checksum(data[off..hi]);
        off = hi;
    }
    try std.io.getStdOut().writer().print("{d}\n", .{total});
}
