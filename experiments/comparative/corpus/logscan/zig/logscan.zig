const std = @import("std");

pub fn main() !void {
    const alloc = std.heap.page_allocator;
    const stdin = std.io.getStdIn();
    const data = try stdin.readToEndAlloc(alloc, 64 * 1024 * 1024);
    defer alloc.free(data);

    var lines: u64 = 0;
    for (data) |c| if (c == '\n') {
        lines += 1;
    };
    if (data.len > 0 and data[data.len - 1] != '\n') lines += 1;
    const errors = std.mem.count(u8, data, "ERROR");
    const warns = std.mem.count(u8, data, "WARN");
    try std.io.getStdOut().writer().print("{d} {d} {d}\n", .{ lines, errors, warns });
}
