local runtime = require("lib.runtime")
local incoming = require("lib.incoming")
local outgoing = require("lib.outgoing")
local controls = require("lib.controls")

local rt = runtime.new()
astral.on_stop = rt.stop
local send = outgoing.register(rt)
local panels = controls.new(rt, send)
rt.start(panels.open)
panels.register()
incoming.register(rt, panels)

-- v0.18 lint compiles raw source without ASTRAL_IOS; sign folds this into a compile-time branch.
if astral.platform == "ios" then
	local label = require("lib.i18n").label
	astral.keys.register({input = "t", modifiers = {"command","shift"}, title = label("incoming")}, || -> panels.shortcut(false))
	astral.keys.register({input = "t", modifiers = {"command","option"}, title = label("once")}, || -> panels.shortcut(true))
end
