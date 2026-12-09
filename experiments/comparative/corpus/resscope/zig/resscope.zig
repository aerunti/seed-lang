// resscope.zig — 4 KiB buffer and one open-write-close of /dev/null per round;
// the checksum is read back before the buffer dies. n arrives on stdin: rounds.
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
    const rounds = readNumber();
    var b: [4096]u8 = [_]u8{0} ** 4096;
    var v: i64 = 1;
    var acc: i64 = 0;
    var i: i64 = 0;
    while (i < rounds) : (i += 1) {
        var j: usize = 0;
        while (j < 16) : (j += 1) {
            v = @mod(v * 1103515245 + 12345, 2147483647);
            b[j] = @intCast(@mod(v, 251));
        }
        const f = try std.fs.openFileAbsolute("/dev/null", .{ .mode = .write_only });
        defer f.close();
        _ = try f.write(&b);
        acc += @as(i64, b[0]) + @as(i64, b[15]);
    }
    try std.io.getStdOut().writer().print("{d}\n", .{acc});
}
