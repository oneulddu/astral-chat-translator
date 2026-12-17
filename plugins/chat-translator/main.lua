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
if astral.platform == "ios" and astral.keys?.register then
	local label = require("lib.i18n").label
	local fn register(modifier, title, single)
		local ok, reason = pcall(astral.keys.register, {input = "t", modifiers = {"command",modifier}, title = label(title)},
			|| -> panels.shortcut(single))
		if not ok and not tostring(reason):find("unavailable",1,true) then
			error(reason,0)
		end
	end
	register("shift","incoming",false)
	register("option","once",true)
end
