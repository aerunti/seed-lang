// sort.zig — deterministic LCG bytes in [0,250], in-place heapsort, then four
// observations of the sorted result. n arrives on stdin. Zig passes a slice,
// so the sift-down is a function on the buffer, not a copy of it.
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

fn siftDown(a: []u8, start: usize, end: usize) void {
    var root = start;
    while (root * 2 + 1 < end) {
        var child = root * 2 + 1;
        if (child + 1 < end and a[child] < a[child + 1]) child += 1;
        if (a[root] >= a[child]) break;
        const t = a[root];
        a[root] = a[child];
        a[child] = t;
        root = child;
    }
}

pub fn main() !void {
    const n = readNumber();
    const nsz: usize = @intCast(n);
    const a = try std.heap.page_allocator.alloc(u8, nsz);
    defer std.heap.page_allocator.free(a);

    var v: i64 = 1;
    var i: usize = 0;
    while (i < nsz) : (i += 1) {
        v = @mod(v * 1103515245 + 12345, 2147483647);
        a[i] = @intCast(@mod(v, 251));
    }

    var start = nsz / 2;
    while (start > 0) {
        start -= 1;
        siftDown(a, start, nsz);
    }
    var end = nsz - 1;
    while (end > 0) {
        const t = a[0];
        a[0] = a[end];
        a[end] = t;
        siftDown(a, 0, end);
        end -= 1;
    }

    var runs: i64 = 1;
    i = 1;
    while (i < nsz) : (i += 1) {
        if (a[i] != a[i - 1]) runs += 1;
    }
    try std.io.getStdOut().writer().print("{d}\n{d}\n{d}\n{d}\n", .{ a[0], a[nsz / 2], a[nsz - 1], runs });
}
