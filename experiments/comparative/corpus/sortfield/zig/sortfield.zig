const std = @import("std");

pub fn main() !void {
    const alloc = std.heap.page_allocator;
    const stdin = std.io.getStdIn();
    const data = try stdin.readToEndAlloc(alloc, 64 * 1024 * 1024);
    defer alloc.free(data);

    var keys = std.ArrayList(i64).init(alloc);
    defer keys.deinit();

    var pos: usize = 0;
    while (pos < data.len) {
        var key: i64 = 0;
        while (pos < data.len and data[pos] != '\t') {
            const c = data[pos];
            if (c >= '0' and c <= '9') key = key * 10 + @as(i64, c - '0');
            pos += 1;
        }
        try keys.append(key);
        while (pos < data.len and data[pos] != '\n') pos += 1;
        pos += 1;
    }
    if (keys.items.len == 0) {
        try std.io.getStdOut().writer().print("0 0 0 0 0\n", .{});
        return;
    }
    std.mem.sort(i64, keys.items, {}, std.sort.asc(i64));
    var sum: i64 = 0;
    var i: usize = 0;
    while (i < keys.items.len) : (i += 100) sum += keys.items[i];
    try std.io.getStdOut().writer().print("{d} {d} {d} {d} {d}\n", .{
        keys.items.len,
        keys.items[0],
        keys.items[keys.items.len - 1],
        keys.items[keys.items.len / 2],
        sum,
    });
}
