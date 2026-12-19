local languages = require("lib.languages")
local i18n = require("lib.i18n")
local providers = require("lib.providers")
local settings = require("lib.settings")
local text = require("lib.text")
local label = i18n.label
local ui = require("lib.sheet")
local style = astral.ButtonStyle
local controls = {}
local ICON <const> = "res://ic_mana_language"
local GREEN, SKY_BLUE, PURPLE, GOLD = "#23A559", "#38BDF8", "#A855F7", "#F0B232"
local PAGE_SIZE = 20

local fn state(value)
	return label(value and "on" or "off")
end
local fn language(code)
	return languages.name(code, i18n.locale())
end
local fn option(title, run, value, section)
	return { title = title, run = run, value = value, section = section }
end
local fn button(title, run, kind)
	return { title = title, run = run, style = kind }
end
local fn summary(data)
	local fn quota(count, limit)
		local value = (count or "—") .. " / " .. (limit or "—")
		if count and limit then
			if limit > 0 then value = value .. string.format(" (%.1f%%)", 100*count/limit) end
			return value .. "\n" .. label("remaining") .. ": " .. math.max(0,limit-count)
		end
		return value
	end
	local lines = {quota(data.character_count, data.character_limit)}
	if data.api_key_character_count or data.api_key_character_limit then
		lines[#lines+1] = label("deep_key") .. "\n" .. quota(data.api_key_character_count, data.api_key_character_limit)
	end
	if data.start_time or data.end_time then
		lines[#lines+1] = label("billing") .. "\n" .. (data.start_time or "—") .. " → " .. (data.end_time or "—")
	end
	return table.concat(lines, "\n\n")
end

fn controls.new(rt, send)
	local panels = {}
	local config = rt.config
	local fn display_name(scope, id, include_id)
		local record
		if scope == "user" then record = astral.discord.user(id)
		elseif scope == "guild" then record = astral.discord.guild(id) end
		local key = scope == "channel" and (rt.guild(id) or "0") .. ":" .. id or id
		record ??= astral.discord.stored(scope .. "s", key)
		local name = record?.global_name or record?.username or record?.name
		if not name or name == "" then return id end
		if include_id then return name .. " · " .. id end
		return scope == "channel" and "#" .. name or name
	end
	local fn menu(title, options, info, input)
		local epoch, sheet, closed, typed = rt.generation, nil, false, ""
		local items, header, footer, actions = {}, {}, {}, {}
		local group, subtitle
		if type(info) == "table" then items[1] = info
		elseif input then subtitle = info
		elseif info then items[1] = ui.card({{type="text", text=info}}) end
		if input then header[1] = {type = "input", key = "value", value = input, action = "1", change_action = "edit"} end
		for i, choice in ipairs(options) do
			local action = tostring(i)
			if choice.style then
				local entry = ui.button(choice.title,action,choice.style)
				if choice.style == style.Danger then footer[#footer+1] = ui.buttons({entry})
				else actions[#actions+1] = entry end
			else
				if not group or choice.section then
					if choice.section then items[#items+1] = {type="heading", text=label(choice.section), size=14} end
					group = {}
					items[#items+1] = ui.card(group)
				else group[#group+1] = {type="divider"} end
				group[#group+1] = ui.row(choice.title, choice.value, action, choice.selected, choice.stacked)
			end
		end
		if #actions > 0 then
			if input then header[#header+1] = ui.buttons(actions)
			else table.insert(items, info and 2 or 1, ui.buttons(actions)) end
		end
		sheet = astral.ui.sheet({ title = title, subtitle=subtitle, items = items, header=header, footer=footer, expanded = #options > 8 }, fn(action, value)
			if closed then return end
			if action == "edit" then typed = value; return end
			closed = true
			if action == "closed" then typed = ""; return end
			sheet:close()
			local choice = options[tonumber(action)]
			if choice and rt.observe() and epoch == rt.generation then choice.run(value != nil and value != "" and value or typed) end
			typed = ""
		end)
	end
	local fn prefs(scope, id)
		if scope == "channel" then return rt.preferences(id) end
		if scope == "guild" then return rt.preferences(nil,id) end
		return config
	end
	local fn write(scope, id, key, value)
		if scope then return rt.set(scope, id, key, value) end
		astral.settings.set(key,value)
		return true
	end
	local fn toggle(scope, id, key)
		local enabled = not prefs(scope,id)[key]
		if write(scope,id,key,enabled) then astral.ui.toast(label(key), state(enabled)) end
	end
	local fn switch_button(key, enabled, run)
		return button(label(key) .. " · " .. state(enabled), run, enabled and style.Primary or style.Secondary)
	end
	local fn toggle_option(scope, id, key)
		return switch_button(key == "incoming" and "in_short" or "out_short", prefs(scope,id)[key], || -> toggle(scope,id,key))
	end
	local fn once(channel)
		if not channel then return i18n.notify("no_channel") end
		if rt.once:has(channel) then rt.once:delete(channel) else rt.once:set(channel,true) end
		astral.ui.refresh()
		astral.ui.toast(label("once"), state(rt.once:has(channel)))
	end
	local fn ignore(scope, id, enabled)
		if not id or not id:match("^%d+$") or #id > 20 or not (scope == "channel" or scope == "user" or scope == "guild") then
			return i18n.notify("ignore_help")
		end
		if rt.set(scope,id,"ignored",enabled or nil) then i18n.notify(enabled and "ignore" or "unignore") end
	end
	local fn ignore_option(scope,id)
		local enabled = not rt.overrides[scope .. ":" .. id]?.ignored
		return option(label(enabled and "ignore" or "unignore") .. " · " .. label(scope), || -> ignore(scope,id,enabled))
	end
	local fn ignore_list(page)
		local options = {button(label("ignore"), fn(value)
			local scope, id = value:lower():match("^%s*(%a+)%s+(%d+)%s*$")
			ignore(scope,id,true)
		end,style.Primary)}
		local entries = {}
		for key, rule in pairs(rt.overrides) do if rule.ignored then entries[#entries+1] = key end end
		table.sort(entries)
		for i = page+1, math.min(#entries,page+PAGE_SIZE) do
			local scope, id = entries[i]:match("^(%a+):(%d+)$")
			local title = label("unignore") .. " · " .. label(scope) .. " · " .. display_name(scope,id,true)
			options[#options+1] = option(title, || -> ignore(scope,id,false))
		end
		if #entries > page+PAGE_SIZE then options[#options+1] = option(label("next_page"), || -> ignore_list(page+PAGE_SIZE)) end
		if #entries > 0 then options[#options+1] = button(label("clear_all"), rt.clear_ignores,style.Danger) end
		menu(label("ignore_list"), options, label("ignore_help"), "")
	end
	local fn picker(scope, id, field)
		local epoch, sheet, query, page = rt.generation, nil, "", 0
		local choices = languages.options(i18n.locale(), config.service, field:match("_from$") != nil)
		local current = prefs(scope,id)[field]
		local fn render()
			local shortcuts = {ui.button(label("default"), "reset")}
			if field == "in_to" then
				local code = languages.language_option_code("ko",config.service)
				shortcuts[2] = ui.button(language(code),code)
			end
			local header = {
				{type = "input", key = field, value = query, placeholder = label("search"), change_action = "search", action = "search", label = label("search")},
				ui.buttons(shortcuts)
			}
			local items, paging = {}, {}
			if page > 0 then paging[1] = ui.button(label("previous"),"previous") end
			local found = 0
			for _, entry in ipairs(choices) do
				local names = entry.title .. " " .. entry.value .. " " .. languages.name(entry.value,"en") .. " " .. languages.name(entry.value,"ko")
				if names:lower():find(query:lower(),1,true) then
					found += 1
					if found > page+PAGE_SIZE then
						paging[#paging+1] = ui.button(label("next_page"),"next")
						break
					elseif found > page then
						local selected = entry.value == current
						items[#items+1] = ui.row(entry.title, (selected and "✓  " or "") .. entry.value, entry.value, selected)
					end
				end
			end
			if found == 0 then items[1] = {type="text",text=label("empty"), color="muted"} end
			return {title = label(field) .. " · " .. label("search"), expanded = true, items = items, header=header,
				footer=#paging > 0 and {ui.buttons(paging)} or nil}
		end
		sheet = astral.ui.sheet(render(), fn(action,value)
			if action == "closed" then return end
			if not rt.observe() or rt.generation != epoch then sheet:close(); return end
			if action == "search" then query, page = value, 0; sheet:update(render()); return end
			if action == "next" then page += PAGE_SIZE; sheet:update(render()); return end
			if action == "previous" then page -= PAGE_SIZE; sheet:update(render()); return end
			sheet:close()
			if action == "reset" then
				action = nil
				if not scope then
					for _, row in ipairs(settings.rows) do
						if field == row[1] then action = languages.language_option_code(row[2],config.service) end
					end
				end
			end
			write(scope,id,field,action)
		end)
	end
	local fn korean(channel)
		return option(label("korean"), || -> rt.set("channel",channel,"in_to",languages.language_option_code("ko",config.service)))
	end
	local fn choose_languages(scope,id)
		local options, values = {}, prefs(scope,id)
		for _, key in ipairs(settings.fields) do
			options[#options+1] = option(label(key), || -> picker(scope,id,key), language(values[key]))
		end
		if scope == "channel" then options[#options+1] = korean(id) end
		menu(label("languages"),options)
	end
	local fn scoped(scope,id)
		local options = {toggle_option(scope,id,"incoming"), toggle_option(scope,id,"outgoing"),
			option(label("languages"), || -> choose_languages(scope,id),nil,scope or "general")}
		if scope then
			options[#options+1] = ignore_option(scope,id)
			options[#options+1] = option(label("reset"), || -> rt.set(scope,id))
		end
		return options
	end
	fn panels.message(row, retranslate, expand)
		local channel = row.channel
		local options = {button(label("retranslate"), retranslate,style.Primary), toggle_option("channel", channel, "incoming"),
			option(label("languages"), || -> choose_languages("channel",channel)), korean(channel), ignore_option("channel",channel)}
		if row.long then options[#options+1] = option(label(row.expanded and "collapse" or "expand"), expand) end
		if row.author then options[#options+1] = ignore_option("user",row.author.id) end
		local guild = rt.guild(channel)
		if guild then options[#options+1] = ignore_option("guild",guild) end
		menu(label("menu"), options)
	end
	local fn stats()
		local lines, data = {}, rt.cache.stats()
		for _, key in ipairs({"entries","expired","hits","misses"}) do lines[#lines+1] = label(key) .. " " .. data[key] end
		return table.concat(lines, " · ")
	end
	local fn manage_cache()
		local options, channel = {}, rt.active
		local target = languages.google_code(rt.preferences(channel).in_to)
		for _, scope in ipairs({"channel","language","expired","account","all"}) do
			local title = label(scope == "language" and "target" or scope)
			local fn clear()
				if scope == "channel" and not channel then return i18n.notify("no_channel") end
				if rt.cache.clear(scope,scope == "language" and target or channel) then rt.configure(false); i18n.notify("cleared") end
			end
			options[#options+1] = scope == "all" and button(label("clear_all") .. " · " .. title,clear,style.Danger)
				or option(title, clear,scope == "language" and language(target) or nil)
		end
		menu(label("cache"), options, stats())
	end
	local fn credentials(key)
		local fn change(value)
			if value and (not value:find("%S") or value:find("[%c]") or #value > 8192) then return i18n.notify("auth") end
			local ok, saved
			if value then ok, saved = pcall(astral.secrets.set,key,text.trim(value))
			else ok, saved = pcall(astral.secrets.delete,key) end
			if ok and saved then rt.configure(false) else i18n.notify("storage_error") end
		end
		menu(label(key), {button(label("save"),change,style.Primary), button(label("delete_key"), || -> change(nil),style.Danger),
			button(label("cancel"),fn() end,style.Secondary)},label("key_hint"),"")
	end
	local fn check(key)
		local provider = settings.provider()
		provider.fallback = false
		rt.queue.request(nil, "interactive", fn(job)
			if key == "usage" then return summary(providers.usage(job,provider)) end
			return providers.translate(job,provider,"Hello","en","ko")
		end, fn(result, reason)
			if reason == "cancelled" then return end
			if reason then return i18n.notify(reason) end
			if key == "connection" then return i18n.notify("success") end
			menu(label("usage"), {button(label("copy"), || -> i18n.copy(result),style.Secondary)},result)
		end)
	end
	local fn edit(row)
		local key, default, kind = row[1], row[2], row[3]
		if type(default) == "boolean" then return toggle(nil,nil,key) end
		if kind == "language" then return picker(nil,nil,key) end
		local options = {}
		if type(kind) == "table" then
			for _, choice in ipairs(settings.options(row)) do
				local selected = config[key] == choice.value
				local entry = option(choice.title, || -> astral.settings.set(key, choice.value), selected and "✓" or nil)
				entry.selected = selected
				options[#options+1] = entry
			end
			return menu(label(key), options)
		end
		options[1] = option(label("save"), fn(value)
			if type(default) == "number" then
				value = tonumber(value)
				if not value or value < row[3] or value > row[4] or key != "confidence" and value % 1 != 0 then return i18n.notify("invalid") end
			end
			astral.settings.set(key,value)
		end)
		options[2] = option(label("reset"), || -> astral.settings.set(key, default))
		menu(label(key),options,tostring(config[key]),"")
	end
	local fn tool(key,section)
		return option(label(key), || -> panels.open(key),nil,section)
	end
	local fn all_settings()
		local options = {}
		for _, row in ipairs(settings.rows) do
			local key = row[1]
			local value = config[key]
			local title = type(value) == "boolean" and state(value) or row[3] == "language" and language(value)
				or type(row[3]) == "table" and settings.choice(value) or value == "" and label("unset") or tostring(value)
			local entry = option(label(key), || -> edit(row),title,settings.sections[key])
			entry.stacked = key == "endpoint" or key == "region"
			options[#options+1] = entry
		end
		for i, key in ipairs(settings.buttons) do options[#options+1] = tool(key,i == 1 and "tools" or nil) end
		menu(label("all_settings"), options)
	end
	local fn server(id)
		menu(label("guild"), scoped("guild",id), display_name("guild",id))
	end
	local fn quick(channel)
		local values = rt.preferences(channel)
		local options = scoped(channel and "channel" or nil,channel)
		local context = channel and display_name("channel",channel) or label("general")
		if channel then
			options[#options+1] = switch_button("next_send",rt.once:has(channel), || -> once(channel))
			options[#options+1] = korean(channel)
			local guild = rt.guild(channel)
			if guild then
				local name = display_name("guild",guild)
				context = context .. "\n" .. name
				options[#options+1] = option(label("guild"), || -> server(guild), name, "guild")
			end
		end
		for i, key in ipairs({"all_settings","connection","cache","ignore_list","usage"}) do
			options[#options+1] = tool(key,i == 1 and "tools" or nil)
		end
		local info = ui.card({
			{type="row",spacing=6,items={{type="icon",name="info",size=16,color="link"},
				{type="text",bold=true,text=languages.services[config.service]}}},
			{type="text",text=context,color="muted",size=13},
			{type="divider"},
			ui.row(label("receive"), language(values.in_from) .. " → " .. language(values.in_to)),
			ui.row(label("send"), language(values.out_from) .. " → " .. language(values.out_to)),
			{type="text",text=stats(),color="muted",size=12}
		},true)
		menu(label("status"),options,info)
	end
	fn panels.open(key)
		rt.observe()
		if key == "status" then quick(rt.active)
		elseif key == "all_settings" then all_settings()
		elseif key == "ignore_list" then ignore_list(0)
		elseif key == "cache" then manage_cache()
		elseif key == "export" then i18n.copy(settings.export())
		elseif key == "deep_key" or key == "azure_key" then credentials(key)
		else check(key) end
	end
	local fn command(args, context)
		local channel = rt.track(context)
		local input = text.trim(args.text or "")
		local verb = input:match("^%S+")
		if not verb or verb == "status" then return quick(channel) end
		if verb == "usage" then return check("usage") end
		if verb == "ignore" or verb == "unignore" then
			local scope,id = input:match("^%S+%s+(%a+)%s+(%d+)$")
			return ignore(scope,id,verb == "ignore")
		end
		if not channel then return i18n.notify("no_channel") end
		if verb == "toggle" then return toggle("channel",channel,"incoming") end
		if verb == "lang" then return choose_languages("channel",channel) end
		if verb == "send" or verb == "preview" then input = text.trim(input:sub(#verb+1)) end
		if not context.channel_id then return i18n.notify("no_channel") end
		send(channel,input)
	end
	local fn icon_color(channel)
		if channel and rt.once:has(channel) then return GOLD end
		local guild = rt.guild(channel)
		local channel_rule = channel and rt.overrides["channel:" .. channel]
		local guild_rule = guild and rt.overrides["guild:" .. guild]
		local incoming = channel_rule?.incoming ?? guild_rule?.incoming ?? config.incoming
		local outgoing = channel_rule?.outgoing ?? guild_rule?.outgoing ?? config.outgoing
		if incoming then return outgoing and PURPLE or GREEN end
		return outgoing and SKY_BLUE or "text"
	end
	fn panels.register()
		astral.ui.insert({ id = "search.entry", path = "^" }, fn(node)
			local channel = rt.track(node)
			if not channel then return nil end
			return {type = "image", icon = ICON, width = 24, height = 24, margin = 6, label = label("incoming"),
				color = icon_color(channel), position = astral.InsertPosition.Start, action = "toggle"}
		end, fn(node)
			local channel = rt.track(node)
			if channel then toggle("channel",channel,"incoming") end
		end)
		local composer = { label = label("status"), icon = ICON }
		composer.visible = fn(node)
			local channel = rt.track(node)
			composer.color = icon_color(channel)
			composer.label = label("status")
			return true
		end
		astral.ui.composer_button("quick", composer, |node| -> quick(rt.track(node)))
		astral.ui.menu_action(label("menu"), fn(node)
			rt.observe()
			if node.channel_id then quick(rt.track(node)) elseif node.guild_id then server(node.guild_id) end
		end, {icon = ICON, when = |node| -> node.guild_id != nil or node.channel_id != nil})
		local description = astral.i18n.t("COMMAND")
		astral.commands.register({name = "ct", description = description, options = {
			{name = "text", description = description, type = "string", required = false}
		}, execute = command})
	end
	fn panels.shortcut(single)
		rt.observe()
		if not config.shortcuts then return end
		if not rt.active then return i18n.notify("no_channel") end
		if single then once(rt.active) else toggle("channel",rt.active,"incoming") end
	end
	return panels
end
return controls
