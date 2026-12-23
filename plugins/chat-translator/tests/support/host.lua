astral.platform = ASTRAL_TEST_PLATFORM
fn astral.mark_task(task)
	assert(coroutine.status(task) == "suspended")
end
local host = {
	now = 1000000, account = "111", requests = {}, cancelled = {}, timers = {}, max_timers = 0,
	files = {}, secrets = {}, storage = {}, settings = {}, buttons = {}, choices = {}, notices = {}, subtitles = {},
	toasts = {}, hooks = {}, actions = {}, inserts = {}, keys = {}, events = {}, held = {},
	released = {}, responded = {}, deleted = {}, posted = {}, messages = {}, guilds = {}, stored = {}
}
fn host.count(values)
	local n = 0
	for _ in pairs(values) do n += 1 end
	return n
end
local timer_id = 0
astral.time = {
	now_ms = || -> host.now,
	iso = || -> "2026-03-01T00:00:00Z",
	after = fn(ms, callback)
		timer_id += 1
		host.timers[timer_id] = { at = host.now + ms, run = callback }
		host.max_timers = math.max(host.max_timers, host.count(host.timers))
		assert(host.max_timers <= 64, "host timer limit")
		return timer_id
	end,
	cancel = fn(id) host.timers[id] = nil end
}
fn host.advance(ms)
	local until_ms = host.now + ms
	while true do
		local id, time
		for key, timer in pairs(host.timers) do
			if timer.at <= until_ms and (not id or timer.at < time) then id, time = key, timer.at end
		end
		if not id then break end
		local callback = host.timers[id].run
		host.now, host.timers[id] = time, nil
		callback()
	end
	host.now = until_ms
end

local fn encode(value)
	if type(value) == "string" then return string.format("%q",value) end
	if type(value) != "table" then return tostring(value) end
	local parts = {}
	if #value > 0 then
		for i, item in ipairs(value) do parts[i] = encode(item) end
		return "[" .. table.concat(parts,",") .. "]"
	end
	for key,item in pairs(value) do parts[#parts+1] = encode(key) .. ":" .. encode(item) end
	table.sort(parts)
	return "{" .. table.concat(parts,",") .. "}"
end
local fn decode(source)
	assert(#source <= 4 * 1024 * 1024, "astral.json.decode: text exceeds 4 MB")
	local pos = 1
	local fn take(pattern)
		local a,b = source:find("^" .. pattern, pos)
		if a then pos = b+1; return source:sub(a,b) end
	end
	local fn parse()
		take("%s*")
		if take('"') then
			local chars = {}
			while not take('"') do
				take("\\")
				chars[#chars+1] = assert(take("."))
			end
			return table.concat(chars)
		end
		if take("true") then return true end
		if take("false") then return false end
		if take("null") then return nil end
		local number = take("[-0-9.eE+]+")
		if number then return assert(tonumber(number)) end
		local object = take("{")
		if not object then assert(take("%[")) end
		local result = {}
		take("%s*")
		while not take(object and "}" or "%]") do
			local key = #result+1
			if object then key = parse(); assert(take("%s*:")) end
			result[key] = parse()
			take("%s*,?%s*")
		end
		return result
	end
	local result = parse()
	assert(pos > #source)
	return result
end
astral.json = {encode = encode, decode = decode, array = || -> {}}
astral.crypto = {sha256 = crypto.sha256}
astral.storage = {
	get = |key| -> host.storage[key],
	set = fn(key, value)
		if host.storage_failed then error("quota") end
		host.storage[key] = value
	end
}
astral.secrets = {
	get = |key| -> host.secrets[key],
	set = fn(key, value) host.secrets[key] = value; return true end,
	delete = fn(key) host.secrets[key] = nil; return true end
}
astral.files = {
	read = |key| -> host.files[key], info = |key| -> host.files[key] and {name = key, size = #host.files[key]},
	write = fn(key, value)
		if host.files_failed then return false end
		host.files[key], host.last_write = value, host.now
		return true
	end,
	remove = fn(key) host.files[key] = nil; return true end,
	list = fn()
		local entries = {}
		for key in pairs(host.files) do entries[#entries+1] = { name = key } end
		return entries
	end
}
local fn describe(key, title, options)
	assert(#title <= 64 and #key <= 48,key)
	assert(options?.subtitle == nil or type(options.subtitle) == "string" and options.subtitle != "",key)
	host.subtitles[key] = options?.subtitle
end
local fn declare(key, title, default, options)
	describe(key,title,options)
	host.settings[key] ??= default
	return host.settings[key]
end
astral.settings = {
	get = |key| -> host.settings[key],
	set = fn(key,value) host.settings[key] = value end,
	switch = declare, text = declare, number = |key,title,options| -> declare(key,title,options.default,options),
	choice = fn(key,title,options,default,flags)
		assert(#options <= (flags.searchable and 256 or 64))
		host.choices[key] = options
		return declare(key,title,default,flags)
	end,
	button = fn(key,title,callback,options) describe(key,title,options); host.buttons[key] = callback end,
	notice = fn(key,title,options) describe(key,title,options); host.notices[key] = title end
}
astral.i18n = {locale = "en-US", t = |key| -> key}
astral.discord = {
	permission = {}, me = || -> host.account, user = |id| -> {username = "user#" .. id},
	guild = |id| -> {name = "guild#" .. id}, channel_guild = |id| -> host.guilds[id],
	message = |_channel,id| -> host.messages[id],
	stored = fn(kind,id)
		if kind == "channels" and not id:match("^%d+:%d+$") then return nil end
		local padded = id:gsub("[^:]+",fn(segment)
			if #segment < 20 and segment:match("^%d+$") then return ("0"):rep(20-#segment) .. segment end
			return segment
		end)
		return host.stored[kind .. ":" .. padded]
	end,
	request = fn(req,callback) host.posted[#host.posted+1] = {request = req, reply = callback}; return #host.posted end
}
astral.events = {on = fn(event, handler, types)
	host.events[event] ??= {}
	local filter = {}
	for _, kind in ipairs(types or {}) do filter[kind] = true end
	table.insert(host.events[event], fn(value)
		if not types or filter[value.type] then handler(value) end
	end)
end}
fn host.emit(event,value)
	for _, callback in ipairs(host.events[event]) do callback(value) end
end
fn host.gateway(kind,data)
	host.emit(astral.Event.Gateway,{type = kind, data = data})
end
astral.net = {
	HOLD = "hold",
	intercept = fn(spec)
		if not spec.request then host.hooks[spec.method] = spec; return end
		local hooks = host.hooks[spec.method] or {}
		host.hooks[spec.method] = hooks
		hooks[#hooks+1] = spec
		hooks.request = fn(req)
			for _, hook in ipairs(hooks) do
				if req.path:match(hook.path) then
					local decision = hook.request(req)
					if decision == astral.net.HOLD then host.held[req.id] = req.body; return decision end
					if decision and decision.status then return decision end
					if decision and decision.body then req.body = decision.body end
				end
			end
		end
	end,
	request = fn(options,callback)
		assert(#options.url <= 4096,"astral.net.request: URL exceeds 4096 bytes")
		host.requests[#host.requests+1] = {options = options, reply = callback, running = true}
		return #host.requests
	end,
	cancel = fn(id) host.cancelled[id] = true; return true end,
	respond = fn(id,response) host.responded[id],host.held[id] = response,nil end,
	release = fn(id,changes) host.released[id],host.held[id] = changes or true,nil end
}
fn host.reply(response, id)
	id = id or #host.requests
	local request = host.requests[id]
	request.running = false
	if not host.cancelled[id] then request.reply(response) end
end
fn host.google(value, detected, confidence)
	host.reply({ok = true, json = {sentences = {{trans = value}}, src = detected or "en", confidence = confidence}})
end
astral.commands = {register = fn(spec) host.command = spec end}
astral.keys = {register = fn(spec,callback) host.keys[spec.modifiers[2]] = callback end}
astral.messages = {
	delete_local = fn(_channel,id) host.deleted[id] = true end
}
host.displayed = setmetatable({}, {__index=fn(_, id)
	local spans = host.transform({}, {message_id=id})
	return spans and spans[1]
end})
local fn valid_action(action)
	if action != nil then
		assert(type(action) == "string" and #action > 0 and #action < 32 and not action:find("[|:]"),"invalid insert action")
	end
end
local fn count_tree(node)
	valid_action(node.action)
	valid_action(node.long_action)
	if node.type == "text" then assert(#node.text <= 639 and utf8.len(node.text)) end
	local count = 1
	for _, child in ipairs(node.children or {}) do count += count_tree(child) end
	return count
end
fn host.walk(tree,visit)
	visit(tree)
	for _, child in ipairs(tree.children or {}) do host.walk(child,visit) end
end
fn host.find(tree,key,value)
	local found
	host.walk(tree,fn(node) if node[key] == value then found ??= node end end)
	return found
end
local fn find_option(items,title)
	for _, item in ipairs(items or {}) do
		if item.action and (item.label or item.text) == title then return item end
		local found = find_option(item.items or item.buttons,title)
		if found then return found end
	end
end
fn host.has_option(title)
	local spec = host.sheet.spec
	return find_option(spec.header,title) or find_option(spec.items,title) or find_option(spec.footer,title)
end
fn host.option(title)
	return host.has_option(title) or error("No option: " .. title)
end
local fn render_sheet(sheet, spec)
	sheet.spec = spec
	for _, item in ipairs(spec.header or {}) do
		if item.type == "input" then
			sheet.input = sheet.kept[item.key] or item.value or ""
			sheet.hint = item.placeholder or ""
			sheet.edit = fn(value)
				sheet.kept[item.key] = value
				sheet.input = value
				sheet.press(item.change_action,value)
			end
		end
	end
end
astral.ui = {
	text_transform = fn(callback) host.transform = callback end,
	refresh = fn() end,
	toast = fn(title) host.toasts[#host.toasts+1] = title end,
	copy = fn(value) host.copied = value end,
	message_action = fn(title,callback,options)
		assert(#host.actions < 4,"astral.ui.message_action: at most 4 actions per plugin")
		host.actions[#host.actions+1] = {title = title, run = callback, when = options.when}
	end,
	menu_action = fn(_title,callback,options) host.menu = {run = callback, when = options.when} end,
	register_composer_button = fn() end, composer_in_pill = || -> false,
	insert = fn(id,path,build,press)
		host.inserts[id] = {build = fn(node)
			local tree = build(node)
			if tree then assert(count_tree(tree) <= 32, "insert node limit") end
			return tree
		end, press = press, path = path}
	end,
	sheet = fn(spec,callback)
		host.sheet = {kept = {}, press = callback}
		render_sheet(host.sheet,spec)
		return host.sheet
	end,
	sheet_update = fn(sheet,spec)
		assert(not sheet.closed,"update after close")
		render_sheet(sheet,spec)
	end,
	sheet_close = fn(sheet) sheet.closed = true; sheet.press("closed") end
}
fn host.action(title,node)
	for _, entry in ipairs(host.actions) do
		local visible = entry.when(node)
		if visible == title or visible == true and entry.title == title then return entry.run(node) end
	end
	error("No message action: " .. title)
end
fn host.choose(title)
	local item = host.option(title)
	assert(not item.disabled)
	return host.sheet.press(item.action)
end
dofile(arg[2])
fn host.start()
	dofile(arg[1])
end
return host
