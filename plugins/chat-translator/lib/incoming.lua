local text = require("lib.text")
local spans = require("lib.spans")
local queue = require("lib.queue")
local providers = require("lib.providers")
local languages = require("lib.languages")
local i18n = require("lib.i18n")
local label = i18n.label
local incoming = {}
local RETAINED, EDIT_MS, OVERLAY_BYTES = 512, 350, 8000
local DELETE_MS <const> = 275
local INSERT_BYTES <const> = 639
local INSERT_NODES <const> = 32
local MUTED <const> = "#B5BAC1"

fn incoming.register(rt, panels)
	local config = rt.config
	local rows, deleted = astral.cache.lru(RETAINED), astral.cache.lru(RETAINED)
	-- Coalesced requests deliver the same result object to every matching row.
	local views = setmetatable({}, {__mode = "k"})
	local order = {}
	local pending, cancel_drain = {}, nil
	local confirming = {}
	local fn clear_pending()
		if cancel_drain then cancel_drain(); cancel_drain = nil end
		pending = {}
	end
	local fn dequeue(row)
		for i, item in ipairs(pending) do
			if item == row then table.remove(pending, i); break end
		end
		row.queued = nil
		if #pending == 0 then clear_pending() end
	end
	local fn drop(id, newest)
		local row = rows:peek(id)
		if not row then return end
		rows:delete(id)
		if row.queued and not newest then dequeue(row) end
		if newest then table.remove(order)
		else
			for i, key in ipairs(order) do if key == id then table.remove(order,i); break end end
		end
		if row.cancel then row.cancel() end
		if row.edit then row.edit() end
		if not newest and row.shown and row.replaced then astral.ui.refresh() end
	end
	rt.reset[#rt.reset+1] = fn(switched)
		for _, cancel in pairs(confirming) do cancel() end
		confirming = {}
		clear_pending()
		while #order > 0 do drop(order[#order], true) end
		if switched then deleted:clear() end
	end
	local fn pair(row)
		local locale = i18n.locale()
		local metadata = languages.name(row.result.detected, locale) .. " → " .. languages.name(row.target, locale)
		return #metadata <= INSERT_BYTES and metadata or label("translated")
	end
	astral.ui.text_transform(fn(original, ctx)
		local row = rows:peek(ctx.message_id)
		if not row or not row.shown or not row.replaced then return end
		return spans.render(row, original)
	end)
	local fn flip(row)
		row.shown = not row.shown
		astral.ui.refresh()
	end
	local fn expand(row)
		row.expanded = not row.expanded
		row.page = 1
		astral.ui.refresh()
	end
	local fn explain(row, reason, manual)
		if manual then i18n.notify(reason) end
		if config.show_failure_reasons then row.reason = reason; astral.ui.refresh() end
	end
	local fn run(row, manual, refresh)
		if not rt.observe() or rows:peek(row.id) != row then return end
		if not manual and (not rt.ready or row.attempted or row.edit) then return end
		if not manual and confirming[row.id] then row.deferred = true; return end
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
			row.cancel = nil
			if not manual and result then reason = text.result_reason(result, row.content, row.target, config) end
			if reason then return explain(row, reason, manual) end
			row.result, row.shown, row.expanded, row.page = result, manual or config.display != "toggle", false, 1
			local view = views[result]
			if not view then
				local formatted = text.prepare(result.text)
				local short, long, stop = formatted.display(config.collapse_at)
				view = {short = short, long = long, stop = stop, full = long and formatted.display(0) or short}
				-- Astral replaces one text node, not the surrounding list markers or quote views.
				view.replace = config.replace_message_content and config.display != "dual" and not prepared.has_block
					and #result.text <= OVERLAY_BYTES
				if view.replace then
					view.source = prepared.layout()
					view.translated = formatted.layout()
					if config.show_original then view.original = prepared.display(0) end
				end
				views[result] = view
			end
			row.view, row.long, row.replaced = view, view.long, view.replace
			astral.ui.refresh()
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
	local fn history(messages, channel)
		for _, data in ipairs(messages or {}) do remember(data, channel) end
	end
	local fn cancel_delete(id)
		if confirming[id] then confirming[id](); confirming[id] = nil end
	end
	local fn resume(row)
		if row?.deferred then row.deferred = nil; run(row, false) end
	end
	local fn remove(id, channel)
		cancel_delete(id)
		local row = rows:peek(id)
		channel ??= row?.channel
		if row?.queued then dequeue(row); row.deferred = true end
		-- Later gateway subscribers can keep the message in Discord's store.
		confirming[id] = queue.after(DELETE_MS, fn()
			confirming[id] = nil
			local current = rows:peek(id)
			channel ??= current?.channel
			if channel and astral.discord.message(channel, id) then
				resume(current)
			else
				drop(id)
				deleted:set(id, true)
			end
		end)
	end
	local dispatch = astral.DispatchType
	astral.events.on(astral.Event.Gateway, fn(event)
		rt.observe()
		local data = event.data
		if event.type == dispatch.MessageCreate then
			local row = remember(data)
			if row and not row.queued then run(row, false) end
		elseif event.type == dispatch.MessageUpdate then
			cancel_delete(data.id)
			remember(data, nil, true)
			resume(rows:peek(data.id))
		elseif event.type == dispatch.MessageDelete then remove(data.id, data.channel_id)
		elseif event.type == dispatch.MessageDeleteBulk then
			for _, id in ipairs(data.ids) do remove(id, data.channel_id) end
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
	local fn line(value, size, action, title)
		return {type = "text", text = value, size = size, color = action and "#8EA1E1" or size <= 12 and MUTED or "text",
			action = action, label = action and (title or value) or nil, bold = action != nil,
			padding = action and {6,3,6,3} or nil}
	end
	local fn language_icon()
		return {type="image", icon="res://ic_mana_language", width=14, height=14, color=MUTED, margin={0,0,4,0}}
	end
	local fn bar(children)
		return {type="view", row=true, align="center", children=children}
	end
	local fn nodes(items)
		local count = #items
		for _, item in ipairs(items) do
			if item.children then count += nodes(item.children) end
		end
		return count
	end
	local fn lines(items, value, size, page)
		local chunks = text.byte_chunks(value, INSERT_BYTES, "�")
		local capacity = INSERT_NODES - 1 - nodes(items)
		local pager
		if #chunks > capacity then
			-- Reserve the row and all three controls even on the first and last pages.
			capacity -= 4
			local pages = math.ceil(#chunks / capacity)
			local controls = {}
			if page > 1 then controls[1] = line("←", 16, "page-" .. (page-1), label("previous")) end
			controls[#controls+1] = line(page .. "/" .. pages, 12)
			if page < pages then controls[#controls+1] = line("→", 16, "page-" .. (page+1), label("next_page")) end
			pager = bar(controls)
			pager.justify = "center"
		end
		for i = (page-1)*capacity+1, math.min(page*capacity,#chunks) do
			items[#items+1] = line(chunks[i], size)
		end
		if pager then items[#items+1] = pager end
	end
	local fn drain()
		local row = table.remove(pending)
		row.queued = nil
		cancel_drain = #pending > 0 and queue.after(0, drain) or nil
		run(row, false)
	end
	local fn enqueue(row)
		local id = tostring(row.id)
		-- Compare decimal snowflakes without rounding them to floating point.
		local digits = id:match("^%d+$") and #id or 0
		row.queued = {digits = digits, id = id}
		local i = #pending + 1
		while i > 1 do
			local prev = pending[i-1].queued
			if prev.digits < digits or prev.digits == digits and prev.id <= id then break end
			i -= 1
		end
		table.insert(pending, i, row)
		cancel_drain ??= queue.after(0, drain)
	end
	astral.ui.insert({ id = "message.content:" }, fn(node)
		local row = lookup(node)
		if not row then return nil end
		if not row.attempted and not row.edit and not row.queued then
			if confirming[row.id] then row.deferred = true else enqueue(row) end
		end
		if row.reason and config.show_failure_reasons then return line(i18n.reason(row.reason), 12) end
		if not row.result then return nil end
		local compact = config.display == "compact"
		local minimal = compact or config.simple_mode
		if not row.shown then
			local show = line(label("show"), 13, "flip")
			return minimal and show or bar({language_icon(), show})
		end
		local items, controls = {}, {}
		if not minimal then controls = {language_icon(), line(pair(row),12)} end
		if not row.replaced or config.display == "toggle" or not minimal then
			local restores = row.replaced and not config.show_original
			controls[#controls+1] = line(label(restores and "original" or "hide"),13,"flip")
		end
		if row.long then controls[#controls+1] = line(label(row.expanded and "collapse" or "expand"), 13, "expand") end
		if #controls > 0 then items[1] = bar(controls) end
		if not row.replaced then
			lines(items, row.expanded and row.view.full or row.view.short, compact and 13 or 16, row.page)
		elseif config.show_original and not compact then
			items[#items+1] = line(label("original"), 12)
			lines(items, row.view.original, 14, row.page)
		else
			return items[1]
		end
		if items[1].row then items[1].margin = {0,0,0,4} end
		return {type = "view", padding = compact and 2 or 10, radius = 10,
			background = config.display == "dual" and 0x305865F2 or "surface", children = items}
	end, fn(node, action)
		rt.observe()
		local row = rows:get(node.message_id)
		if not row or not row.result then return end
		if action == "expand" then expand(row)
		elseif action == "flip" then flip(row)
		else
			local page = action:match("^page%-(%d+)$")
			if page then row.page = tonumber(page); astral.ui.refresh() end
		end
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
