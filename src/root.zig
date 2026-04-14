const std = @import("std");
const builtin = @import("builtin");

pub const DragDrop = switch(builtin.target.os.tag) {
    .windows => @import("windows.zig"),
    else => @compileError("unsupported platform")
};

pub const DropDataResolver = switch(builtin.target.os.tag) {
    .windows => @import("windows.zig").DropDataResolver,
    else => @compileError("unsupported platform")
};

pub const VirtualFile = switch(builtin.target.os.tag) {
    .windows => @import("windows.zig").VirtualFile,
    else => @compileError("unsupported platform")
};

pub const DropEffect = enum { none, move, copy, link, scroll };

pub const DragKeyState = struct {
    left: bool = false,
    middle: bool = false,
    right: bool = false,
    x1: bool = false,
    x2: bool = false,
    control: bool = false,
    shift: bool = false,
};

pub const DragDropContext = extern struct {
    over: *anyopaque,
    drop: *anyopaque, // TODO: Add way for user to process the data
    enter: ?*anyopaque = null,
    leave: ?*anyopaque = null,

    pub fn onEnter(self: *const @This(), state: ?*anyopaque, point: [2]u32, key_state: DragKeyState) DropEffect {
        if (self.enter) |c| {
            const callback: OnEnter = @ptrCast(@alignCast(c));
            return callback(state, point, key_state) catch .none;
        }
        return .none;
    }

    pub fn onOver(self: *const @This(), state: ?*anyopaque, point: [2]u32, key_state: DragKeyState) DropEffect {
        const callback: OnOver = @ptrCast(@alignCast(self.over));
        return callback(state, point, key_state) catch .none;
    }

    pub fn onDrop(self: *const @This(), state: ?*anyopaque, point: [2]u32, key_state: DragKeyState, data: DropData) DropEffect {
        const callback: OnDrop = @ptrCast(@alignCast(self.drop));
        return callback(state, point, key_state, data) catch .none;
    }

    pub fn onLeave(self: *const @This(), state: ?*anyopaque) void {
        if (self.leave) |c| {
            const callback: OnLeave = @ptrCast(@alignCast(c));
            callback(state) catch {};
        }
    }

    pub const OnEnter = *const fn (?*anyopaque, [2]u32, DragKeyState) anyerror!DropEffect;
    pub const OnOver = *const fn (?*anyopaque, [2]u32, DragKeyState) anyerror!DropEffect;
    pub const OnDrop = *const fn (?*anyopaque, [2]u32, DragKeyState, DropData) anyerror!DropEffect;
    pub const OnLeave = *const fn (?*anyopaque) anyerror!void;
};

pub fn Ref(T: type) type {
    return struct {
        __a: std.mem.Allocator,
        value: T,

        pub fn deinit(self: @This()) void {
            switch (@typeInfo(T)) {
                .pointer => |ptr| {
                    switch (@typeInfo(ptr.child)) {
                        .@"struct", .@"enum", .@"union", .@"opaque" => {
                            if (@hasDecl(ptr.child, "deinit")) {
                                if (ptr.size == .slice or ptr.size == .many) {
                                    for (self.value) |item| item.deinit(self.__a);
                                } else {
                                    self.value.deinit(self.__a);
                                }
                            }
                        },
                        else => {},
                    }

                    if (ptr.size == .one) {
                        self.__a.destroy(self.value);
                    } else if (ptr.size == .slice) {
                        self.__a.free(self.value);
                    }
                },
                else => {
                    if (@hasDecl(self.value, "deinit")) {
                        self.value.deinit(self.__a);
                    }
                },
            }
        }
    };
}

pub const DropData = struct {
    _state: ?*anyopaque,
    _allocator: std.mem.Allocator,
    mime_to_format: std.StringArrayHashMapUnmanaged(u16),

    pub fn init(allocator: std.mem.Allocator, instance: ?*anyopaque) @This() {
        if (instance) |data| {
            return .{
                ._allocator = allocator,
                ._state = instance,
                .mime_to_format = DropDataResolver.collectFormats(allocator, data) catch .empty,
            };
        } else {
            return .{
                ._allocator = allocator,
                ._state = instance,
                .mime_to_format = .empty,
            };
        }
    }

    pub fn deinit(self: *@This(), allocator: std.mem.Allocator) void {
        self.mime_to_format.deinit(allocator);
    }

    pub fn contains(self: *const @This(), mime: []const u8) bool {
        return self.mime_to_format.contains(mime);
    }

    pub fn mime_types(self: *const @This()) []const []const u8 {
        return self.mime_to_format.keys();
    }

    pub fn streamBytes(self: *const @This(), mime: []const u8, writer: *std.io.Writer) void {
        if (self._state) |state| {
            DropDataResolver.streamBytes(
                writer,
                self._allocator,
                state,
                self.mime_to_format.get(mime) orelse 0,
            );
            writer.flush() catch {};
        }
    }

    pub fn getBytes(self: *const @This(), mime: []const u8) ?Ref([]const u8) {
        if (self._state) |state| {
            return DropDataResolver.getBytes(
                self._allocator,
                state,
                self.mime_to_format.get(mime) orelse 0,
            );
        }
        return null;
    }

    pub fn getText(self: *const @This()) ?Ref([]const u8) {
        if (self._state) |state| {
            return DropDataResolver.getText(self._allocator, state);
        }
        return null;
    }

    pub fn getVirtualFiles(self: *const @This()) ?Ref([]const VirtualFile) {
        if (self._state) |state| {
            return DropDataResolver.getVirtualFiles(self._allocator, state);
        }
        return null;
    }

    pub fn getUrlList(self: *const @This()) ?Ref([]const u8) {
        if (self._state) |state| {
            return DropDataResolver.getUrlList(self._allocator, state);
        }
        return null;
    }

    pub fn getHtml(self: *const @This()) ?Ref([]const u8) {
        if (self._state) |state| {
            return DropDataResolver.getHtml(self._allocator, state);
        }
        return null;
    }
};

pub const DropTarget = struct {
    allocator: std.mem.Allocator,
    context: DragDropContext,
    state: ?*anyopaque = null,

    pub fn init(allocator: std.mem.Allocator, context: Context) !*@This() {
        const this = try allocator.create(@This());
        this.* = .{
            .allocator = allocator,
            .context = .{
                .enter = @ptrCast(@constCast(context.enter)),
                .over = @ptrCast(@constCast(context.over)),
                .drop = @ptrCast(@constCast(context.drop)),
                .leave = @ptrCast(@constCast(context.leave)),
            },
        };
        return this;
    }

    pub fn initWithState(allocator: std.mem.Allocator, context: Context, state: anytype) !*@This() {
        const this = try allocator.create(@This());
        this.* = .{
            .allocator = allocator,
            .state = @ptrCast(state),
            .context = .{
                .enter = @ptrCast(@constCast(context.enter)),
                .over = @ptrCast(@constCast(context.over)),
                .drop = @ptrCast(@constCast(context.drop)),
                .leave = @ptrCast(@constCast(context.leave)),
            },
        };
        return this;
    }

    pub fn deinit(self: *@This()) void {
        const allocator = self.allocator;
        allocator.destroy(self);

    }

    pub const Context = struct {
        /// fn(state: ?*anyopaque, point: [2]u32, ks: DragKeyState) !DropEffect
        enter: ?DragDropContext.OnEnter = null,
        /// fn(state: ?*anyopaque, point: [2]u32, ks: DragKeyState) !DropEffect
        over: ?DragDropContext.OnOver = null,
        /// fn(state: ?*anyopaque, point: [2]u32, ks: DragKeyState, data: DropData) !DropEffect
        drop: ?DragDropContext.OnDrop = null,
        /// fn(state: ?*anyopaque) !void
        leave: ?DragDropContext.OnLeave = null,
    };
};
