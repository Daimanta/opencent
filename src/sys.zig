//! Operating-system services for the game, built on the Zig standard library: memory, files,
//! environment variables, the clock and console output. main() calls init() before anything
//! else (it hands over the std.Io instance and the environment from std.process.Init).

const std = @import("std");
const Io = std.Io;

var g_io: Io = undefined;
var g_env: *const std.process.Environ.Map = undefined;

/// Sets the Io implementation and the environment used by everything below.
pub fn init(io: Io, env: *const std.process.Environ.Map) void {
    g_io = io;
    g_env = env;
}

// ---- memory ----

const gpa = std.heap.smp_allocator; // thread-safe; the SDL audio thread may run at the same time

/// A new uninitialised array of n values of type T; null when out of memory.
pub fn alloc(comptime T: type, n: usize) ?[]T {
    return gpa.alloc(T, n) catch null;
}

/// A new zeroed array of n values of type T; null when out of memory.
pub fn allocZeroed(comptime T: type, n: usize) ?[]T {
    const m = alloc(T, n) orelse return null;
    @memset(std.mem.sliceAsBytes(m), 0);
    return m;
}

/// Frees an array from alloc/allocZeroed (a slice or an optional slice; empty and null are
/// ignored).
pub fn free(m: anytype) void {
    const slice = switch (@typeInfo(@TypeOf(m))) {
        .optional => m orelse return,
        .null => return,
        else => m,
    };
    if (slice.len != 0) gpa.free(slice);
}

// ---- files ----

pub const File = Io.File;

/// Opens a file for reading (path relative to the current folder, or absolute).
pub fn openRead(path: []const u8) ?File {
    return Io.Dir.cwd().openFile(g_io, path, .{}) catch null;
}

/// Creates (or truncates) a file for writing.
pub fn create(path: []const u8) ?File {
    return Io.Dir.cwd().createFile(g_io, path, .{}) catch null;
}

/// Closes a file.
pub fn close(f: File) void {
    f.close(g_io);
}

/// True if the file exists and can be opened.
pub fn exists(path: []const u8) bool {
    close(openRead(path) orelse return false);
    return true;
}

/// Reads up to buf.len bytes from the start of the file; the number of bytes read.
pub fn readStart(f: File, buf: []u8) usize {
    return f.readPositionalAll(g_io, buf, 0) catch 0;
}

/// Reads a whole file into a new buffer from alloc() (free with free()); null on error.
pub fn readWhole(f: File) ?[]u8 {
    const len: usize = std.math.cast(usize, f.length(g_io) catch return null) orelse return null;
    const buf = alloc(u8, len) orelse return null;
    if (readStart(f, buf) != len) {
        free(buf);
        return null;
    }
    return buf;
}

/// Writes all bytes; false on error.
pub fn write(f: File, bytes: []const u8) bool {
    f.writeStreamingAll(g_io, bytes) catch return false;
    return true;
}

// ---- environment, clock, console ----

/// An environment variable, or null if it is not set.
pub fn getenv(name: []const u8) ?[]const u8 {
    return g_env.get(name);
}

/// Seconds since 1970 (the C library's time()).
pub fn unixTime() i64 {
    return Io.Clock.real.now(g_io).toSeconds();
}

/// Writes a message to stdout, unbuffered.
pub fn out(msg: []const u8) void {
    _ = write(File.stdout(), msg);
}

/// Writes a message to stderr, unbuffered.
pub fn err(msg: []const u8) void {
    _ = write(File.stderr(), msg);
}
