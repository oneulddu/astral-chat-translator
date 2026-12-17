local text = require("lib.text")
local queue = require("lib.queue")
local providers = require("lib.providers")
local languages = require("lib.languages")
local i18n = require("lib.i18n")
local label = i18n.label
local incoming = {}
local RETAINED, EDIT_MS, OVERLAY_BYTES = 512, 350, 8000

fn incoming.register(rt, panels)
	local config = rt.config
	local rows, deleted = astral.cache.lru(RETAINED), astral.cache.lru(RETAINED)
	-- Coalesced requests deliver the same result object to every matching row.
	local views = setmetatable({}, {__mode = "k"})
	local order = {}
	local fn restore(row)
		if row.replaced then
			astral.messages.set_text(row.channel, row.id, nil)
			row.replaced = false
		end
	end
	local fn drop(id, newest)
		local row = rows:peek(id)
		if not row then return end
		rows:delete(id)
		if newest then table.remove(order)
		else
			for i, key in ipairs(order) do if key == id then table.remove(order,i); break end end
		end
		if row.cancel then row.cancel() end
		if row.edit then row.edit() end
		restore(row)
	end
	rt.reset[#rt.reset+1] = fn(switched)
		while #order > 0 do drop(order[#order], true) end
		if switched then deleted:clear() end
	end
	local fn pair(row)
		local locale = i18n.locale()
		return languages.name(row.result.detected, locale) .. " → " .. languages.name(row.target, locale)
	end
	local fn present(row)
		local compact = config.display == "compact"
		if row.shown and config.replace_message_content and config.display != "dual" and #row.result.text <= OVERLAY_BYTES then
			local note = not compact and not config.simple_mode and pair(row) or nil
			local value = (row.expanded or not row.long) and row.result.text or row.short
			if #value <= OVERLAY_BYTES then
				astral.messages.set_text(row.channel, row.id, value, { note = note })
				row.replaced = true
			else restore(row) end
		else restore(row) end
		astral.ui.refresh()
	end
	local fn flip(row)
		row.shown = not row.shown
		present(row)
	end
	local fn expand(row)
		row.expanded = not row.expanded
		present(row)
	end
	local fn explain(row, reason, manual)
		if manual then i18n.notify(reason) end
		if config.show_failure_reasons then row.reason = reason; astral.ui.refresh() end
	end
	local fn run(row, manual, refresh)
		if not rt.observe() or rows:peek(row.id) != row then return end
		if not manual and (not rt.ready or row.attempted or row.edit) then return end
		if rt.unresolved(row.channel) then return end
		local prefs = rt.preferences(row.channel)
		if not manual then
			if not prefs.incoming or rt.ignored(row.channel, row.author?.id) then return end
			if not row.author then return end
			local explicit = rt.overrides["channel:" .. row.channel]?.incoming ?? rt.overrides["guild:" .. (rt.guild(row.channel) or "")]?.incoming
			if explicit == nil and row.channel != rt.active then return end
			row.attempted = true
			if config.skip_bots and row.author.bot then return explain(row, "bot") end
			if config.skip_own and row.author.id == rt.account then return explain(row, "own") end
		end
		local prepared = text.prepare(row.content)
		local skip = text.skip_reason(row.content, prepared, prefs.in_to, config, manual)
		if skip then return explain(row, skip, manual) end
		if row.edit then row.edit(); row.edit = nil end
		local previous, generation = row.cancel, rt.generation
		row.attempted, row.target, row.reason = true, prefs.in_to, nil
		row.cancel = rt.request(row.channel, row.content, prepared, prefs.in_from, row.target, manual, refresh, fn(result, reason)
			if reason == "cancelled" or generation != rt.generation or rows:peek(row.id) != row then return end
			if not manual and result then reason = text.result_reason(result, row.content, row.target, config) end
			if reason then return explain(row, reason, manual) end
			row.result, row.shown, row.expanded = result, manual or config.display != "toggle", false
			local view = views[result]
			if not view then
				local formatted = text.prepare(result.text)
				local short, long = formatted.display(config.collapse_at)
				view = {short = short, long = long, full = formatted.display(0), original = prepared.display(0)}
				views[result] = view
			end
			row.short, row.long, row.full, row.original = view.short, view.long, view.full, view.original
			present(row)
		end)
		if previous then previous() end
	end
	local fn remember(data, channel, edited)
		local id = data.id
		channel = data.channel_id or channel
		if not id or not channel or deleted:has(id) or type(data.content) != "string" then return end
		rt.guild(channel, data.guild_id)
		local old = rows:get(id)
		-- Discord UTC revisions may have different fractional precision or a Z suffix.
		local revision = data.edited_timestamp and data.edited_timestamp:gsub("Z$",""):gsub("%+00:00$",""):gsub("(%..-)0+$","%1"):gsub("%.$","")
		if old and old.revision and (not revision or revision < old.revision) then return old end
		if old and old.content == data.content then
			old.revision = revision
			old.author ??= data.author
			return old
		end
		local author = data.author or old?.author or astral.discord.message(channel, id)?.author
		drop(id)
		if #order == RETAINED then drop(order[1]) end
		local row = {id = id, channel = channel, content = data.content, author = author, revision = revision}
		rows:set(id, row)
		order[#order+1] = id
		if edited then
			row.edit = queue.after(EDIT_MS, fn()
				row.edit = nil
				run(row, false)
			end)
			astral.ui.refresh()
		end
		return row
	end
	local fn accept(data, channel)
		local row = remember(data, channel)
		if row and not row.queued then run(row, false) end
	end
	local fn history(messages, channel)
		if not messages or #messages == 0 then return end
		if #messages == 1 then return accept(messages[1], channel) end
		local pending = {}
		for _, data in ipairs(messages) do
			local row = remember(data, channel)
			if row and not row.attempted and not row.queued then
				row.queued = true
				pending[#pending+1] = row
			end
		end
		-- Remember edits and deletes synchronously, but give each translation its own host budget.
		local index, generation = 1, rt.generation
		local fn process()
			if generation != rt.generation then return end
			local row = pending[index]
			row.queued = nil
			run(row, false)
			index += 1
			if pending[index] then queue.after(0, process) end
		end
		if pending[1] then queue.after(0, process) end
	end
	local fn remove(id)
		drop(id)
		deleted:set(id, true)
	end
	local dispatch = astral.DispatchType
	astral.events.on(astral.Event.Gateway, fn(event)
		rt.observe()
		local data = event.data
		if event.type == dispatch.MessageCreate then accept(data)
		elseif event.type == dispatch.MessageUpdate then remember(data, nil, true)
		elseif event.type == dispatch.MessageDelete then remove(data.id)
		elseif event.type == dispatch.MessageDeleteBulk then
			for _, id in ipairs(data.ids) do remove(id) end
		end
	end, {dispatch.MessageCreate,dispatch.MessageUpdate,dispatch.MessageDelete,dispatch.MessageDeleteBulk})
	astral.events.on(astral.Event.MessagesAhead, fn(event)
		rt.track(event)
		history(event.messages, event.channel_id)
	end)
	astral.net.intercept({ method = "GET", path = "^/api/v%d+/channels/%d+/messages", response = fn(req, response)
		rt.observe()
		local channel = req.path:match("/channels/(%d+)/messages$")
		if not channel then return end
		history(providers.decode(response.body), channel)
	end })

	local fn lookup(node)
		rt.observe()
		if not node.message_id or not node.channel_id or deleted:has(node.message_id) then return end
		local row = rows:get(node.message_id)
		if row then return row end
		local message = astral.discord.message(node.channel_id, node.message_id)
		if message then return remember(message, node.channel_id) end
	end
	local fn line(value, size, action)
		return {type = "text", text = value, size = size, color = action and "#5865F2" or size <= 12 and "#949BA4" or "text",
			action = action, label = action and value or nil}
	end
	astral.ui.insert({ id = "message.content:" }, fn(node)
		local row = lookup(node)
		if not row then return nil end
		if not row.attempted and not row.edit and not row.queued then
			row.queued = true
			queue.after(0, fn()
				row.queued = nil
				if rows:peek(row.id) == row then run(row, false) end
			end)
		end
		if row.reason and config.show_failure_reasons then return line(i18n.reason(row.reason), 12) end
		if not row.result then return nil end
		if not row.shown then return config.display == "toggle" and line(label("show"), 13, "flip") or nil end
		local items = {}
		local compact = config.display == "compact"
		if not row.replaced then
			items[#items+1] = line(row.expanded and row.full or row.short, compact and 13 or 16)
			if not compact and not config.simple_mode then items[#items+1] = line(pair(row),12) end
		elseif config.show_original and not compact and config.display != "dual" then
			items[#items+1] = line(label("original"), 12)
			items[#items+1] = line(row.original, 14)
		end
		if row.long then items[#items+1] = line(label(row.expanded and "collapse" or "expand"), 13, "expand") end
		if config.display == "toggle" then items[#items+1] = line(label("hide"),13,"flip") end
		if #items == 0 then return nil end
		return {type = "view", padding = compact and 2 or 8, radius = 8, background = not compact and "surface" or nil, children = items}
	end, fn(node, action)
		rt.observe()
		local row = rows:get(node.message_id)
		if not row or not row.result then return end
		if action == "expand" then expand(row) elseif action == "flip" then flip(row) end
	end)
	local fn action(key, icon, title, callback)
		astral.ui.message_action(label(key), fn(node)
			local row = lookup(node)
			if row and title(row) then callback(row) end
		end, { icon = icon, when = fn(node)
			local row = lookup(node)
			return row and title(row) or false
		end })
	end
	action("translate","res://ic_mana_language", |row| -> not row.result and label("translate"), |row| -> run(row,true))
	action("copy_translation","res://ic_mana_copy", |row| -> row.shown and label("copy_translation"), |row| -> i18n.copy(row.result.text))
	action("show","res://ic_mana_eye", |row| -> row.result and label(row.shown and "hide" or "show"), flip)
	action("menu","res://ic_mana_settings", || -> label("menu"), fn(row)
		panels.message(row, || -> run(row,true,true), || -> expand(row))
	end)
end
return incoming
