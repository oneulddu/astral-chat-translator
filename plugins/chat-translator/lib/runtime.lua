local cache = require("lib.cache")
local queue = require("lib.queue")
local i18n = require("lib.i18n")
local providers = require("lib.providers")
local settings = require("lib.settings")
local text = require("lib.text")
local runtime = {}

local fn duplicate(source)
	local copy = {}
	for k, v in pairs(source) do copy[k] = v end
	return copy
end

fn runtime.new()
	local guilds = astral.cache.lru(4096)
	local rt = { generation = 0, overrides = {}, reset = {}, config = astral.settings.values,
		once = astral.cache.lru(256), queue = queue.new(), cache = cache.new(|| -> i18n.notify("storage_error")) }
	local fn invalidate(switched)
		rt.generation += 1
		rt.queue.invalidate()
		for _, callback in ipairs(rt.reset) do callback(switched) end
		if not rt.stopped then astral.ui.refresh() end
	end
	fn rt.stop()
		rt.stopped = true
		queue.cancel_timers()
		invalidate(true)
		rt.cache.flush()
	end
	fn rt.configure(switched)
		rt.cache.configure(rt.account, rt.config.max_entries, rt.config.ttl_days)
		invalidate(switched)
		rt.queue.set_concurrency(rt.config.concurrency)
	end
	local fn apply_overrides(rules)
		rt.overrides, rt.guild_rules, rt.guild_outgoing = rules, false, false
		for key, rule in pairs(rules) do
			if key:match("^guild:") then
				rt.guild_rules = true
				if rule.outgoing == true then rt.guild_outgoing = true; break end
			end
		end
	end
	local fn identify(id)
		if id == rt.account and (rt.ready or not id and rt.ready == false) then return end
		local switched = id != rt.account
		if switched then
			rt.active = nil
			guilds:clear()
			rt.once:clear()
		end
		rt.account, rt.ready = id, false
		local rules = {}
		if id then
			local ok, saved = pcall(astral.storage.get, "ct:overrides:" .. id)
			if ok and (not saved or type(saved) == "table") then
				rt.ready, rules = true, saved or {}
			else
				i18n.notify("storage_error")
			end
		end
		apply_overrides(rules)
		rt.configure(switched)
	end
	fn rt.observe()
		if rt.stopped then return false end
		local previous = rt.account
		identify(astral.discord.me())
		return previous == rt.account
	end
	fn rt.guild(channel, known)
		if not channel then return nil end
		local guild = known or astral.discord.channel_guild(channel) or guilds:get(channel)
		if not guild and astral.discord.stored("channels", "0:" .. channel) then guild = "0" end
		if guild then
			guild = tostring(guild)
			guilds:set(channel, guild)
			if guild != "0" then return guild end
		end
	end
	fn rt.unresolved(channel)
		return rt.guild_rules and not rt.guild(channel) and guilds:peek(channel) != "0"
	end
	fn rt.track(node)
		rt.observe()
		if node.channel_id then
			rt.active = node.channel_id
			rt.guild(node.channel_id, node.guild_id)
		end
		return rt.active
	end
	fn rt.preferences(channel, guild)
		return text.resolve(rt.config, rt.overrides, channel, guild or rt.guild(channel))
	end
	fn rt.ignored(channel, user)
		return text.ignored(rt.overrides, channel, rt.guild(channel), user)
	end
	local fn save(updated)
		if not rt.ready then i18n.notify(rt.account and "storage_error" or "no_account"); return false end
		local ok, saved = pcall(astral.storage.set, "ct:overrides:" .. rt.account, updated)
		if not ok or saved == false then i18n.notify("storage_error"); return false end
		apply_overrides(updated)
		invalidate(false)
		return true
	end
	fn rt.set(scope, id, field, value)
		local key = scope .. ":" .. id
		local updated = duplicate(rt.overrides)
		local rule = duplicate(updated[key] or {})
		if field then rule[field] = value else rule = { ignored = rule.ignored } end
		updated[key] = next(rule) and rule or nil
		return save(updated)
	end
	fn rt.clear_ignores()
		local updated = {}
		for key, rule in pairs(rt.overrides) do
			local prefs = duplicate(rule)
			prefs.ignored = nil
			if next(prefs) then updated[key] = prefs end
		end
		return save(updated)
	end
	fn rt.request(channel, value, prepared, from, to, interactive, refresh, callback)
		if not rt.observe() then callback(nil,"cancelled"); return end
		if not rt.ready then callback(nil, rt.account and "storage_error" or "no_account"); return end
		if rt.unresolved(channel) then callback(nil,"no_guild"); return end
		local provider = settings.provider()
		local ok, id = pcall(cache.identity, provider, rt.account, channel, from, to, value)
		if not ok then callback(nil, id); return end
		local hit = not refresh and rt.cache.get(id)
		if hit and providers.redact(hit.text, provider) == hit.text and providers.redact(hit.detected, provider) == hit.detected then
			callback(hit)
			return
		end
		return rt.queue.request(id.key, interactive and "interactive" or "background", fn(job)
			job.observe = rt.observe
			local result = providers.translate(job, provider, prepared.body, from, to)
			result.text = prepared.restore(result.text)
			if result.text != providers.redact(result.text, provider) or result.detected != providers.redact(result.detected, provider) then
				error("response", 0)
			end
			if provider.service != result.service then i18n.notify("fallback_used") end
			if interactive or not text.result_reason(result, value, to, rt.config) then rt.cache.put(id, result, provider) end
			return result
		end, callback)
	end
	fn rt.start(open)
		settings.register(open, || -> rt.configure(false))
		identify(astral.discord.me())
		astral.events.on(astral.Event.AppBackground, rt.cache.flush)
		astral.events.on(astral.Event.AppForeground, rt.observe)
		local dispatch = astral.DispatchType
		astral.events.on(astral.Event.Gateway, fn(event)
			local data = event.data
			if event.type == dispatch.Ready then
				identify(data.user?.id)
				for _, channel in ipairs(data.private_channels or {}) do guilds:set(channel.id, "0") end
			elseif event.type == dispatch.UserUpdate then identify(data.id)
			elseif event.type == dispatch.GuildCreate then
				rt.observe()
				for _index, group in ipairs({data.channels or {}, data.threads or {}}) do
					for _, channel in ipairs(group) do guilds:set(channel.id, data.id) end
				end
			end
		end, {dispatch.Ready, dispatch.UserUpdate, dispatch.GuildCreate})
	end
	return rt
end
return runtime
