//! Thin process adapter; the core opens no files of its own accord and installs no signal handlers.
const std = @import("std");
const cli = @import("root.zig");

/// Caller owns buffering and flushing. Each stream is detected independently.
pub fn runtime(init: std.process.Init, out: *std.Io.Writer, err: *std.Io.Writer) cli.Runtime {
    return .{
        .out = .{ .writer = out, .capabilities = cli.zrich.Options.detect(init.io, .stdout(), init.environ_map) catch .{} },
        .err = .{ .writer = err, .capabilities = cli.zrich.Options.detect(init.io, .stderr(), init.environ_map) catch .{} },
        .io = init.io,
        .stdin_tty = std.Io.File.stdin().isTty(init.io) catch false,
        .environment = .{ .map = init.environ_map },
    };
}

/// Writes the file beside its target and renames it into place, so a reader never sees part of it.
pub fn replaceFile(io: std.Io, path: []const u8, bytes: []const u8) !void {
    var file = try std.Io.Dir.cwd().createFileAtomic(io, path, .{ .replace = true });
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, bytes);
    try file.replace(io);
}
