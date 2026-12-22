const std = @import("std");
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    _ = b.addModule("hegel", .{ .root_source_file = b.path("src/hegel.zig"), .target = target, .optimize = optimize });
    const worker = b.addExecutable(.{ .name = "worker", .root_source_file = b.path("src/worker.zig"), .target = target, .optimize = optimize });
    b.installArtifact(worker);
    const tests = b.addTest(.{ .root_source_file = b.path("src/hegel.zig"), .target = target, .optimize = optimize });
    b.step("test", "Run native properties and replay checks").dependOn(&b.addRunArtifact(tests).step);
}
