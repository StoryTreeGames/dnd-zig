const std = @import("std");

const zinit = @import("zinit");
const EventLoop = zinit.event.EventLoop;
const Window = zinit.window.Window;
const Event = zinit.event.Event;
const WindowEvent = zinit.event.WindowEvent;

const dnd_zig = @import("dnd_zig");
const DragDrop = dnd_zig.DragDrop;
const DropData = dnd_zig.DropData;
const DropEffect = dnd_zig.DropEffect;
const DragKeyState = dnd_zig.DragKeyState;

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}).init;
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var event_loop = try EventLoop.init(allocator);
    defer event_loop.deinit();

    const window = try event_loop.createWindow(.{
        .title = "Drag & Drop",
        .width = 800,
        .height = 600,
    });

    const dnd = try DragDrop.init(allocator, window.id(), .{
        .over = &onDrag,
        .drop = &onDrop
    });
    defer dnd.deinit();

    while (event_loop.isActive()) {
        try event_loop.wait();

        while (event_loop.pop()) |evt| {
            switch (evt) {
                .window => |we| {
                    handleWindowEvent(event_loop, we.target, we.event);
                },
                else => {},
            }
        }
    }
}

fn handleWindowEvent(el: *EventLoop, window: *Window, evt: WindowEvent) void {
    switch (evt) {
        .close => el.closeWindow(window.id()),
        else => {}
    }
}

fn onDrag(state: ?*anyopaque, point: [2]u32, key_state: DragKeyState) !DropEffect {
    _ = state;
    _ = point;

    if (key_state.control and key_state.shift) return .link;
    if (key_state.shift) return .move;
    return .copy;
}

fn onDrop(state: ?*anyopaque, pos: [2]u32, key_state: DragKeyState, data: DropData) !DropEffect {
    _ = state;

    std.debug.print("{any}\n", .{ pos });
    std.debug.print("{any}\n", .{ key_state });

    std.debug.print("MIME: ", .{});
    for (data.mime_types()) |mime| {
        std.debug.print("'{s}', ", .{ mime });
    }
    std.debug.print("\n", .{});

    return .copy;
}
