const std = @import("std");

pub fn main() !void {
    const stdin = std.io.getStdIn();
    var buf: [65536]u8 = undefined;
    var lines: u64 = 0;
    var words: u64 = 0;
    var bytes: u64 = 0;
    var last: u8 = 0;
    var in_word = false;
    while (true) {
        const got = stdin.read(&buf) catch return;
        if (got == 0) break;
        for (buf[0..got]) |c| {
            bytes += 1;
            last = c;
            if (c == '\n') lines += 1;
            const space = c == ' ' or c == '\t' or c == '\n' or c == '\r';
            if (space) {
                in_word = false;
            } else if (!in_word) {
                words += 1;
                in_word = true;
            }
        }
    }
    if (bytes > 0 and last != '\n') lines += 1;
    try std.io.getStdOut().writer().print("{d} {d} {d}\n", .{ lines, words, bytes });
}
