local providers = require("lib.providers")
local text = require("lib.text")
local queue = require("lib.queue")
local i18n = require("lib.i18n")
local label = i18n.label
local ui = require("lib.sheet")
local languages = require("lib.languages")
local outgoing = {}
local MESSAGES_PATH <const> = "^/api/v%d+/channels/%d+/messages$"
local REPLAY_MS, REPLAY_COUNT = 600000, 256
local HOLD_MS, RELEASE_MARGIN_MS = 600000, 10000
local now = astral.time.now_ms

local fn dismiss(item)
	local body = { id = item.nonce, nonce = item.nonce, channel_id = item.channel, content = item.content,
		type = 0, flags = 0, author = { id = item.account }, timestamp = astral.time.iso(now()),
		attachments = astral.json.array(), embeds = astral.json.array(), mentions = astral.json.array(), mention_roles = astral.json.array() }
	astral.net.respond(item.id, { status = 200, headers = { ["content-type"] = "application/json" }, body = astral.json.encode(body) })
	if item.nonce and item.nonce:match("^%d+$") and item.nonce:find("[1-9]") then
		astral.messages.delete_local(item.channel, item.nonce)
	end
end

fn outgoing.register(rt)
	local lanes, pending, bypass, rejecting = {}, {}, {}, {}
	local completed = astral.cache.lru(REPLAY_COUNT)
	local sequence = 0
	local start
	local fn finish(item)
		if item.done then return end
		item.done = true
		if item.deadline then item.deadline() end
		if item.cancel then item.cancel() end
		if item.sheet then item.sheet:close() end
		if item.key then
			pending[item.key] = nil
			completed:set(item.key, now() + REPLAY_MS)
		end
		local lane = lanes[item.channel]
		if not lane then return end
		for index, job in ipairs(lane) do
			if job == item then table.remove(lane, index); break end
		end
		if #lane == 0 then lanes[item.channel] = nil
		elseif not lane[1].started then start(lane[1]) end
	end
	local fn cancel(item)
		if item.done then return end
		if item.id then dismiss(item) end
		finish(item)
	end
	local fn reject(item, reason)
		i18n.notify(reason)
		if not item.id then return end
		rejecting[item] = queue.after(0, fn()
			rejecting[item] = nil
			dismiss(item)
		end)
		return astral.net.HOLD
	end
	rt.reset[#rt.reset+1] = fn(switched)
		local previous = lanes
		lanes = {}
		for item, stop in pairs(rejecting) do
			stop()
			dismiss(item)
		end
		rejecting = {}
		for _channel, lane in pairs(previous) do
			for _, item in ipairs(lane) do cancel(item) end
		end
		if switched then completed:clear(); bypass = {} end
	end
	local fn send(item, translated)
		if item.id then
			local changes = {body = item.original}
			if translated then
				item.payload.content = translated
				changes.body = astral.json.encode(item.payload)
			end
			astral.net.release(item.id, changes)
			finish(item)
		else
			sequence += 1
			local nonce = tostring(now()) .. sequence
			local key = item.channel .. ":" .. nonce
			local content = translated or item.content
			bypass[key] = content
			local fn sent(response)
				bypass[key] = nil
				if item.done then return end
				if not response?.ok then i18n.notify("send_failed") end
				finish(item)
			end
			local ok = pcall(astral.discord.request, {
				method = "POST", path = "/channels/" .. item.channel .. "/messages", body = { content = content, nonce = nonce }
			}, sent)
			if not ok then sent(nil) end
		end
	end
	local fn attempt(item, retry)
		local prefs = rt.preferences(item.channel)
		item.cancel = rt.request(item.channel, item.content, item.prepared, prefs.out_from, prefs.out_to, true, retry, fn(result, reason)
			if item.done or item.generation != rt.generation then return end
			if result and item.id and not rt.config.preview then return send(item, result.text) end
			local primary = result and "send_translation" or "retry"
			local copy = result and "copy_translation" or "copy_original"
			local locale = i18n.locale()
			local source = result?.detected ?? ""
			if source == "" or source == "auto" then source = prefs.out_from end
			local pair = languages.name(source, locale) .. " → " .. languages.name(prefs.out_to, locale)
			local original = ui.card({
				{type="text", text=label("original"), size=13, bold=true, color="muted"},
				{type="text", text=item.content, color=result and "muted" or "primary"}
			})
			local items = {result and ui.card({
				{type="text", text=pair, size=13, bold=true, color="link"},
				{type="text", text=result.text, size=16, color="primary"}
			}, ui.ACCENT) or ui.card({
				{type="text", text=pair, size=13, color="muted"},
				{type="text", text=i18n.reason(reason), size=16, bold=true, color="danger"},
				{type="text", text=label("unsent"), size=13, color="muted"}
			}, ui.DANGER), original}
			local footer = {
				ui.buttons({ui.button(label(primary), primary, astral.ButtonStyle.Primary)}),
				ui.buttons({ui.button(label("send_original"), "send_original")}),
				ui.buttons({ui.button(label(copy), copy), ui.button(label("cancel"), "cancel")})
			}
			local handled = false
			item.sheet = astral.ui.sheet({title = label(result and "preview" or "failed"), items = items, footer = footer}, fn(action)
				if handled or item.done or not rt.observe() then return end
				handled = true
				local sheet = item.sheet
				item.sheet = nil
				if action != "closed" then sheet:close() end
				if action == "retry" then attempt(item,true)
				elseif action == "send_translation" then send(item, result.text)
				elseif action == "send_original" then send(item)
				else
					if action == copy then i18n.copy(result and result.text or item.content) end
					cancel(item)
				end
			end)
		end)
	end
	start = fn(item)
		item.started = true
		-- The host registers the hold only after the request callback returns.
		queue.after(0, fn()
			if item.done or not rt.observe() then return end
			if item.prepared then attempt(item,false) else send(item) end
		end)
	end
	local fn enqueue(item)
		local channel, value, key, request_id = item.channel, item.content, item.key, item.id
		if key and bypass[key] == value then bypass[key] = nil; return end
		if key and (pending[key] or (completed:peek(key) or 0) > now()) then
			return reject(item,"duplicate")
		end
		local once = rt.once:has(channel)
		local explicit = not request_id or once
		if rt.unresolved(channel) then
			local rule = rt.overrides["channel:" .. channel]
			local possible = rule?.outgoing ?? (rt.config.outgoing or rt.guild_outgoing)
			if explicit or possible and not rule?.ignored then return reject(item,"no_guild") end
			return
		end
		local prefs = rt.preferences(channel)
		local enabled = explicit or prefs.outgoing and not rt.ignored(channel)
		if enabled and not rt.ready then
			return reject(item,rt.account and "storage_error" or "no_account")
		end
		if enabled then
			local prepared = text.prepare(value)
			local reason = text.skip_reason(value, prepared, prefs.out_to, rt.config, not request_id)
			if not reason then
				item.prepared = prepared
				if once then rt.once:delete(channel); astral.ui.refresh() end
			elseif not request_id then i18n.notify(reason); return
			elseif rt.config.show_failure_reasons then i18n.notify(reason) end
		end
		if not item.prepared and not lanes[channel] then return end
		if key then pending[key] = true end
		local lane = lanes[channel] or {}
		lanes[channel] = lane
		lane[#lane+1] = item
		if request_id then
			item.deadline = queue.after(HOLD_MS - RELEASE_MARGIN_MS, fn()
				cancel(item)
				i18n.notify("timeout")
			end)
		end
		if #lane == 1 then start(item) end
		return astral.net.HOLD
	end
	-- The host discards HOLD outcomes on plugin-generation changes. Strip the body
	-- before the hold, while the two matching hooks still run under the same lock.
	local staged
	astral.net.intercept({ method = "POST", path = MESSAGES_PATH, request = fn(req)
		local channel = req.path:match("/channels/(%d+)/messages$")
		if not channel or type(req.body) != "string" or not req.body:match("^%s*{") then return nil end
		local payload = providers.decode(req.body)
		if not payload or type(payload.content) != "string" then return nil end
		rt.observe()
		local nonce = payload.nonce and tostring(payload.nonce)
		local item = {id = req.id, account = rt.account, generation = rt.generation, channel = channel, nonce = nonce,
			key = nonce and nonce != "" and channel .. ":" .. nonce or nil, content = payload.content, payload = payload, original = req.body}
		if enqueue(item) == astral.net.HOLD then
			staged = item
			return {body = "{}"}
		end
	end })
	astral.net.intercept({ method = "POST", path = MESSAGES_PATH, request = fn(req)
		if not staged then return nil end
		staged.id = req.id
		staged = nil
		return astral.net.HOLD
	end })
	return fn(channel, value)
		enqueue({channel = channel, content = value, generation = rt.generation})
	end
end
return outgoing
