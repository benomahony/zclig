//! What --format and --output accept, and what each writes.
const std = @import("std");
const cli = @import("root.zig");
const shared = @import("tests.zig");
const Capture = shared.Capture;
const Options = shared.Options;
const Row = shared.Row;
const greeter = shared.app;

const Formats = struct {
    fn list(_: *cli.Context, options: Options) ![]const Row {
        if (options.count == 9) return error.Unexpected;
        return if (options.count == 1) &.{.{ .name = "a", .count = 1 }} else &.{ .{ .name = "a", .count = 1 }, .{ .name = "b", .count = 2 } };
    }
    fn human(ctx: *cli.Context, rows: []const Row) !void {
        const out = ctx.runtime.out;
        for (rows) |row| try out.writer.print("* {s}\n", .{row.name});
        if (ctx.rendering_file == null) try ctx.diagnostic("listed");
    }
    fn wrapped(_: *cli.Context, rows: []const Row, out: *std.Io.Writer) !void {
        try std.json.Stringify.value(.{ .rows = rows }, .{}, out);
        try out.writeByte('\n');
    }
    fn names(_: *cli.Context, rows: []const Row, out: *std.Io.Writer) !void {
        for (rows) |row| try out.print("{s};", .{row.name});
    }
    fn broken(_: *cli.Context, _: []const Row, out: *std.Io.Writer) !void {
        try out.writeAll("partial");
        return error.Unexpected;
    }
    const described = &[_]cli.OptionInfo{ .{ .name = "name", .help = "Name" }, .{ .name = "count", .help = "Count" } };
    const app: cli.App = .{ .name = "formats", .version = "1", .description = "Formats", .commands = &.{
        cli.command(Options, Row, .{ .name = "list", .description = "List", .options = described }, .{ .run = list, .human = human, .json = wrapped, .formats = &.{
            .{ .info = .{ .name = "names", .help = "Names alone.", .shorthand = true }, .render = names },
            .{ .info = .{ .name = "broken", .help = "Always fails." }, .render = broken },
        } }),
        cli.command(Options, Row, .{ .name = "bare", .description = "Bare", .options = described }, .{ .run = list }),
    } };
};
test "--format selects what the default, --plain and --json give" {
    const forms = [_]struct { shorthand: []const []const u8, format: []const []const u8 }{
        .{ .shorthand = &.{ "greet", "--name=Ada", "--json" }, .format = &.{ "greet", "--name=Ada", "--format", "json" } },
        .{ .shorthand = &.{ "greet", "--name=Ada", "--plain" }, .format = &.{ "--format=plain", "greet", "--name=Ada" } },
        .{ .shorthand = &.{ "greet", "--name=Ada" }, .format = &.{ "greet", "--name=Ada", "--format=human" } },
    };
    for (forms) |form| for ([_]bool{ false, true }) |interactive| {
        var expected = Capture.init();
        defer expected.deinit();
        var actual = Capture.init();
        defer actual.deinit();
        for ([_]*Capture{ &expected, &actual }, [_][]const []const u8{ form.shorthand, form.format }) |capture, args| {
            var runtime = capture.runtime();
            // Without a format, only a terminal gets human output.
            runtime.out.capabilities = .{ .color = interactive, .interactive = interactive or form.shorthand.len == 2 };
            try std.testing.expectEqual(.success, greeter.run(std.testing.allocator, args, runtime));
        }
        try std.testing.expectEqualStrings(expected.out.written(), actual.out.written());
    };
}
test "a format a command declares works on that command alone" {
    try cli.conformance.check(std.testing.allocator, Formats.app, &.{
        .{ .args = &.{ "list", "--name=x", "--count=2", "--format", "names" }, .stdout_contains = "a;b;", .stderr_empty = true },
        .{ .args = &.{ "list", "--name=x", "--names" }, .stdout_contains = "a;" },
        .{ .args = &.{ "list", "--name=x", "--json" }, .stdout_contains = "{\"rows\":[{\"name\":\"a\",\"count\":1}]}\n" },
        .{ .args = &.{ "bare", "--name=x", "--json" }, .json = true },
        .{ .args = &.{ "bare", "--name=x", "--format", "names" }, .exit = .usage, .stdout_empty = true, .stderr_contains = "bare has no output format 'names'.\nChoose one of: human, plain, json.\n" },
        .{ .args = &.{ "bare", "--name=x", "--names" }, .exit = .usage, .stdout_empty = true },
        .{ .args = &.{ "list", "--name=x", "--format", "broken" }, .exit = .internal, .stdout_empty = true },
        .{ .args = &.{ "list", "--help" }, .stdout_contains = "Output formats:\n  names  Names alone. [shorthand: --names]\n  broken  Always fails.\n" },
        .{ .args = &.{ "list", "--help" }, .stdout_contains = "[choices: human plain json names broken]" },
        .{ .args = &.{ "list", "--help" }, .redirected = false, .stdout_contains = "Names alone." },
        // A format's name before the command is not mistaken for the command.
        .{ .args = &.{ "--format", "json", "list", "--help" }, .stdout_contains = "Usage: formats list" },
    });
    var capture = Capture.init();
    defer capture.deinit();
    var runtime = capture.runtime();
    runtime.out.capabilities = .{ .color = true, .interactive = true };
    try std.testing.expectEqual(.success, Formats.app.run(std.testing.allocator, &.{ "list", "--name=x", "--names" }, runtime));
    try std.testing.expectEqualStrings("a;", capture.out.written());
}
test "conflicting formats and malformed --output are usage errors that say what to write" {
    try cli.conformance.check(std.testing.allocator, Formats.app, &.{
        .{ .args = &.{ "list", "--name=x", "--json", "--plain" }, .exit = .usage, .stdout_empty = true, .stderr_contains = "--json and --plain cannot be combined." },
        .{ .args = &.{ "--json", "list", "--name=x", "--format", "plain" }, .exit = .usage, .stderr_contains = "--json and --format plain cannot be combined." },
        .{ .args = &.{ "list", "--name=x", "--names", "--json" }, .exit = .usage, .stderr_contains = "--names and --json cannot be combined." },
        .{ .args = &.{ "list", "--name=x", "--json", "--format", "json", "--json" }, .stdout_contains = "rows" },
        .{ .args = &.{ "list", "--name=x", "--output", "report.json" }, .exit = .usage, .stdout_empty = true, .stderr_contains = "--output <format>:<path>" },
        .{ .args = &.{ "list", "--name=x", "--output", ":report.json" }, .exit = .usage, .stdout_empty = true },
        .{ .args = &.{ "list", "--name=x", "--output", "json:" }, .exit = .usage, .stdout_empty = true },
        .{ .args = &.{ "list", "--name=x", "--output", "xml:report.xml" }, .exit = .usage, .stdout_empty = true, .stderr_contains = "no output format 'xml'" },
        .{ .args = &.{ "list", "--name=x", "--output", "json:r", "--output", "names:r" }, .exit = .usage, .stdout_empty = true, .stderr_contains = "--output writes r more than once" },
        .{ .args = &.{ "list", "--name=x", "--output" }, .exit = .usage, .stderr_contains = "--output needs a value" },
    });
}
/// A temporary directory and one run of the formats app that may write into it.
const Reports = struct {
    tmp: std.testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    capture: Capture,

    fn init() Reports {
        return .{ .tmp = std.testing.tmpDir(.{ .iterate = true }), .arena = .init(std.testing.allocator), .capture = .init() };
    }
    fn deinit(self: *Reports) void {
        self.capture.deinit();
        self.arena.deinit();
        self.tmp.cleanup();
    }
    /// Lists one row at a terminal, writing each `<format>:<file>` into the directory.
    fn list(self: *Reports, outputs: []const [2][]const u8) !cli.Exit {
        const gpa = self.arena.allocator();
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(gpa, &.{ "list", "--name=x" });
        for (outputs) |output| try args.append(gpa, try std.fmt.allocPrint(gpa, "--output={s}:.zig-cache/tmp/{s}/{s}", .{ output[0], self.tmp.sub_path, output[1] }));
        var runtime = self.capture.runtime();
        runtime.io = std.testing.io;
        runtime.out.capabilities = .{ .color = true, .interactive = true };
        return Formats.app.run(std.testing.allocator, args.items, runtime);
    }
    fn expectFile(self: *Reports, name: []const u8, text: []const u8) !void {
        try std.testing.expectEqualStrings(text, try self.tmp.dir.readFileAlloc(std.testing.io, name, self.arena.allocator(), .limited(100)));
    }
};
test "--output writes each format to its file as well as stdout" {
    var reports: Reports = .init();
    defer reports.deinit();
    try std.testing.expectEqual(.success, try reports.list(&.{ .{ "names", "a:b" }, .{ "json", "json" }, .{ "human", "human" } }));
    try std.testing.expectEqualStrings("* a\n", reports.capture.out.written());
    // The human handler ran twice but reported to stderr once.
    try std.testing.expectEqualStrings("listed\n", reports.capture.err.written());
    try reports.expectFile("a:b", "a;");
    try reports.expectFile("json", "{\"rows\":[{\"name\":\"a\",\"count\":1}]}\n");
    try reports.expectFile("human", "* a\n");
}
test "an --output that fails to render leaves the old file and stdout alone" {
    var reports: Reports = .init();
    defer reports.deinit();
    try reports.tmp.dir.writeFile(std.testing.io, .{ .sub_path = "kept", .data = "before" });
    try std.testing.expectEqual(.internal, try reports.list(&.{.{ "broken", "kept" }}));
    try std.testing.expectEqualStrings("", reports.capture.out.written());
    try reports.expectFile("kept", "before");
}
test "an --output that cannot be written exits with 74 and names the path" {
    var reports: Reports = .init();
    defer reports.deinit();
    try std.testing.expectEqual(.io, try reports.list(&.{.{ "json", "missing/report" }}));
    try shared.contains(reports.capture.err.written(), "missing/report");
    var files = reports.tmp.dir.iterate();
    try std.testing.expectEqual(null, try files.next(std.testing.io));
}
