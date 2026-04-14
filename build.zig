const std = @import("std");
const Tag = std.Target.Os.Tag;
const builtin = @import("builtin");

const NAME = "dnd_zig";
const EXAMPLES = "examples";

const ExampleDef = struct {
    name: []const u8,
    path: []const u8,
};

const examples = [_]ExampleDef{
    .{ .name = "main", .path = EXAMPLES ++ "/main.zig" },
};

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    var deps: std.ArrayList(std.Build.Module.Import) = .empty;
    defer deps.deinit(b.allocator);

    const mod = b.addModule(NAME, .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize
    });

    try deps.append(b.allocator, .{ .name = "dnd_zig", .module = mod });

    switch (@import("builtin").target.os.tag) {
        .windows => {
            const windows_zig = b.dependency("windows", .{});
            mod.addImport("windows", windows_zig.module("windows"));
            try deps.append(b.allocator, .{ .name = "windows", .module = windows_zig.module("windows") });
        },
        else => {}
    }

    const zinit_lazy_dep = b.lazyDependency("zinit", .{ .target = target, .optimize = optimize });
    inline for (examples) |example| {
        try addExample(b, .{
            .target=target,
            .optimize=optimize,
            .def=example,
            .imports=deps.items,
            .lazy_imports=&.{
                .{ .name="zinit", .dep=zinit_lazy_dep, .module="zinit" }
            },
            .lib_c = .platform(.linux),
        });
    }
}

const Example = struct {
    def: ExampleDef,
    target: ?std.Build.ResolvedTarget = null,
    optimize: ?std.builtin.OptimizeMode = null,
    imports: []const std.Build.Module.Import,
    lazy_imports: []const LazyImport,
    lib_c: LibC = .Skip,
    system_libraries: SystemLibraries = .{},
    asset_dir: ?[]const u8 = null,

    pub const SystemLibraries = SystemLibrariesBuilder();
    pub const LibC = union(enum) {
        _platform: std.Target.Os.Tag,
        _skip: void,
        _always: void,

        pub fn platform(p: std.Target.Os.Tag) @This() {
            return .{ ._platform = p };
        }

        pub const Skip: @This() = .{ ._skip = {} };
        pub const Always: @This() = .{ ._always = {} };
    };

    pub const LazyImport = struct {
        dep: ?*std.Build.Dependency,
        name: []const u8,
        module: []const u8,
    };

    const DEFAULT_SYSTEM_LIBRARIES: []const []const u8 = &.{};
    fn SystemLibrariesBuilder() type {
        const Fields = std.meta.fields(std.Target.Os.Tag);

        var fields: [Fields.len]std.builtin.Type.StructField = undefined;
        for (Fields, 0..) |field, i| {
            fields[i] = .{
                .name = field.name,
                .type = []const []const u8,
                .default_value_ptr = @ptrCast(&DEFAULT_SYSTEM_LIBRARIES),
                .is_comptime = false,
                .alignment = @alignOf([]const []const u8),
            };
        }

        return @Type(.{
            .@"struct" = .{
                .layout = .auto,
                .fields = &fields,
                .decls = &[_]std.builtin.Type.Declaration{},
                .is_tuple = false,
            }
        });
    }
};

pub fn addExample(
    b: *std.Build,
    example: Example,
) !void {
    const exe = b.addExecutable(.{
        .name = example.def.name,
        .root_module = b.createModule(.{
            .root_source_file = b.path(example.def.path),
            .target = example.target,
            .optimize = example.optimize,
            .imports = example.imports,
        })
    });

    for (example.lazy_imports) |i| {
        if (i.dep) |d| exe.root_module.addImport(i.name, d.module(i.module));
    }

    if (example.asset_dir) |asset_dir| {
        const assets = b.addInstallDirectory(.{
            .source_dir = b.path(asset_dir),      // Your local assets folder
            .install_dir = .prefix,              // Relative to zig-out/
            .install_subdir = asset_dir,      // Result: zig-out/bin/assets/
        });

        exe.step.dependOn(&assets.step);
    }

    b.installArtifact(exe);

    switch (example.lib_c) {
        ._always => exe.linkLibC(),
        ._platform => |p| if (builtin.target.os.tag == p) {
            exe.linkLibC();
        },
        ._skip => {}
    }

    if (@hasField(Example.SystemLibraries, @tagName(builtin.target.os.tag))) {
        for (@field(example.system_libraries, @tagName(builtin.target.os.tag))) |library| {
            exe.linkSystemLibrary(library);
        }
    }

    const ecmd = b.addRunArtifact(exe);
    ecmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        ecmd.addArgs(args);
    }

    const name = try std.fmt.allocPrint(b.allocator, "run-{s}", .{ example.def.name });
    defer b.allocator.free(name);
    const desc = try std.fmt.allocPrint(b.allocator, "Run example {s}", .{ example.def.name });
    defer b.allocator.free(desc);

    const estep = b.step(name, desc);
    estep.dependOn(&ecmd.step);
}
