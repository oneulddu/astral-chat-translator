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
local STATE_RGB = {incoming=0x23A559, outgoing=0x38BDF8, both=0xA855F7, once=0xF0B232}
local PAGE_SIZE = 20

local fn state(value)
	return label(value and "on" or "off")
end
local fn language(code)
	return languages.name(code, i18n.locale())
end
local fn paginate(total, page)
	local pages = math.max(1, math.ceil(total / PAGE_SIZE))
	return math.max(1, math.min(page, pages)), pages
end
-- A queued tap can arrive after its sheet re-rendered, so an id names one operation on one target, never a position.
local fn option(id, title, run, fields)
	local entry = fields or {}
	entry.id, entry.title, entry.run = id, title, run
	return entry
end
local fn button(id, title, run, kind, keep)
	return { id = id, title = title, run = run, style = kind, keep = keep }
end
local fn switch_id(key, enabled)
	return key .. (enabled and "_off" or "_on")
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
	local open = {}
	rt.reset[#rt.reset+1] = fn(switched)
		if switched then for close in pairs(open) do close() end end
	end
	-- Edits made inside a sheet bump rt.generation, so only a switched account or a stop closes it.
	local fn present(render, handler)
		local sheet, closed = nil, false
		local fn close()
			if closed then return end
			closed, open[close] = true, nil
			sheet:close()
			handler("closed")
		end
		local fn update()
			if not closed then sheet:update(render()) end
		end
		sheet = astral.ui.sheet(render(), fn(action, value)
			if closed then return end
			if action == "closed" then
				closed, open[close] = true, nil
				return handler(action)
			end
			if action != "edit" and not rt.observe() or closed then return end
			handler(action, value, close, update)
		end)
		open[close] = true
	end
	local fn display_name(scope, id)
		local record
		if scope == "user" then record = astral.discord.user(id)
		elseif scope == "guild" then record = astral.discord.guild(id) end
		local key = scope == "channel" and (rt.guild(id) or "0") .. ":" .. id or id
		record ??= astral.discord.stored(scope .. "s", key)
		local name = record?.global_name or record?.username or record?.name
		if not name or name == "" then return id end
		return scope == "channel" and "#" .. name or name
	end
	local fn menu(render)
		local view, choices, field, typed, expanded
		local fn layout()
			view, choices = render(), {}
			for id, link in pairs(view.links or {}) do choices[id] = link end
			local items, header, footer, actions = {view.card}, {}, view.footer or {}, {}
			local input, top, group = view.input, #items+1, nil
			if input then
				if input.key != field then field, typed = input.key, input.value end
				header[1] = {type="input", key=input.key, value=input.value, placeholder=input.placeholder, label=view.title,
					action=view.options[1].id, change_action="edit"}
			end
			for _, choice in ipairs(view.options) do
				local action = choice.id
				choices[action] = choice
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
					group[#group+1] = choice.verb and ui.entry(choice.title, choice.value, choice.verb, action)
						or ui.row(choice.title, choice.value, choice.run and action or nil, choice)
				end
			end
			if #actions > 0 then
				if input then header[2] = ui.buttons(actions) else table.insert(items, top, ui.buttons(actions)) end
			end
			expanded ??= #view.options > 8
			return {title=view.title, subtitle=view.subtitle, items=items, header=header, footer=footer, expanded=expanded}
		end
		present(layout, fn(action, value, close, update)
			if action == "closed" then typed = nil; return end
			if action == "edit" then typed = value; return end
			local choice = choices[action]
			if not choice?.run then return end
			local entry = value != nil and value != "" and value or typed
			local reason = choice.check and choice.check(entry)
			if reason then return i18n.notify(reason) end
			if view.live and choice.keep then
				choice.run(entry)
				return update()
			end
			close()
			choice.run(entry)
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
		return button(switch_id(key, enabled), label(key) .. " · " .. state(enabled), run, enabled and style.Primary or style.Secondary, true)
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
	local fn ignored(scope, id)
		return rt.overrides[scope .. ":" .. id]?.ignored
	end
	local fn ignore(scope, id, enabled)
		if not id or not id:match("^%d+$") or #id > 20 or not (scope == "channel" or scope == "user" or scope == "guild") then
			i18n.notify("ignore_help")
			return false
		end
		local saved = rt.set(scope,id,"ignored",enabled or nil)
		if saved then i18n.notify(enabled and "ignore" or "unignore") end
		return saved
	end
	local fn ignore_option(scope,id)
		local enabled = not ignored(scope,id)
		local verb = enabled and "ignore" or "unignore"
		return option(verb .. "_" .. scope, label(verb) .. " · " .. label(scope), || -> ignore(scope,id,enabled), {keep=true})
	end
	local fn ignore_list()
		local page, added = 1, 0
		menu(fn()
			local options = {button("ignore", label("ignore"), fn(value)
				local scope, id = value:lower():match("^%s*(%a+)%s+(%d+)%s*$")
				-- A new input key is what empties the field after a successful add.
				if ignore(scope,id,true) then added += 1 end
			end,style.Primary,true)}
			local entries = {}
			for key, rule in pairs(rt.overrides) do if rule.ignored then entries[#entries+1] = key end end
			table.sort(entries)
			local pages
			page, pages = paginate(#entries,page)
			for i = (page-1)*PAGE_SIZE+1, math.min(#entries,page*PAGE_SIZE) do
				local scope, id = entries[i]:match("^(%a+):(%d+)$")
				local name = display_name(scope,id)
				options[#options+1] = option(scope .. "-" .. id, name, || -> ignore(scope,id,false),
					{value=name == id and label(scope) or label(scope) .. " · " .. id, verb=label("unignore"), keep=true})
			end
			if #entries > 0 then options[#options+1] = button("clear_all", label("clear_all"), rt.clear_ignores,style.Danger,true) end
			return {title=label("ignore_list"), subtitle=label("ignore_hint"), options=options, live=true,
				input={key="ignore-" .. added, value="", placeholder=label("ignore_help")},
				card=#entries == 0 and ui.card({{type="text",text=label("ignore_empty"),bold=true},
					{type="text",text=label("ignore_how"),size=13,color="muted"}}) or nil,
				footer=pages > 1 and ui.paging(page,pages) or nil,
				links={previous={run=fn() page -= 1 end,keep=true}, next={run=fn() page += 1 end,keep=true}}}
		end)
	end
	local fn picker(scope, id, field)
		local epoch, query, page = rt.generation, "", 1
		local choices = languages.options(i18n.locale(), config.service, field:match("_from$") != nil)
		local current = prefs(scope,id)[field]
		local shortcut = field == "in_to" and "ko" or field == "out_to" and "en"
		local fn render()
			local shortcuts = {ui.button(label("default"), "reset")}
			if shortcut then
				local code = languages.language_option_code(shortcut,config.service)
				shortcuts[2] = ui.button(language(code),code,code == current and style.Primary)
			end
			local header = {
				{type = "input", key = field, value = query, placeholder = label("search"), change_action = "search", action = "search", label = label("search")},
				ui.buttons(shortcuts)
			}
			local matches, group, pages = {}, {}, nil
			for _, entry in ipairs(choices) do
				local names = entry.title .. " " .. entry.value .. " " .. languages.name(entry.value,"en") .. " " .. languages.name(entry.value,"ko")
				if names:lower():find(query:lower(),1,true) then matches[#matches+1] = entry end
			end
			page, pages = paginate(#matches,page)
			for i = (page-1)*PAGE_SIZE+1, math.min(#matches,page*PAGE_SIZE) do
				local entry = matches[i]
				local selected = entry.value == current
				if #group > 0 then group[#group+1] = {type="divider"} end
				group[#group+1] = ui.row(entry.title, (selected and "✓  " or "") .. entry.value, entry.value, {selected=selected})
			end
			if #matches == 0 then group[1] = {type="text",text=label("empty"), color="muted"} end
			return {title = label(field) .. " · " .. label("search"), expanded = true, items = {ui.card(group)}, header=header,
				footer=pages > 1 and ui.paging(page,pages) or nil}
		end
		present(render, fn(action,value,close,update)
			if action == "closed" then return end
			if rt.generation != epoch then return close() end
			if action == "search" then query, page = value, 1; return update() end
			if action == "next" then page += 1; return update() end
			if action == "previous" then page -= 1; return update() end
			close()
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
	local fn add_korean(options, channel)
		if languages.google_code(rt.preferences(channel).in_to) == "ko" then return end
		options[#options+1] = option("korean", label("korean"),
			|| -> rt.set("channel",channel,"in_to",languages.language_option_code("ko",config.service)), {keep=true})
	end
	local fn choose_languages(scope,id)
		menu(fn()
			local options, values = {}, prefs(scope,id)
			for _, key in ipairs(settings.fields) do
				options[#options+1] = option(key, label(key), || -> picker(scope,id,key), {value=language(values[key]), opens=true})
			end
			if scope == "channel" then add_korean(options,id) end
			return {title=label("languages"), options=options, live=true}
		end)
	end
	local fn scoped(scope,id)
		local options = {toggle_option(scope,id,"incoming"), toggle_option(scope,id,"outgoing"),
			option("languages", label("languages"), || -> choose_languages(scope,id), {section=scope or "general", opens=true})}
		if scope then
			options[#options+1] = ignore_option(scope,id)
			options[#options+1] = option("reset", label("reset"), || -> rt.set(scope,id), {keep=true})
		end
		return options
	end
	fn panels.message(row, retranslate, expand)
		menu(fn()
			local channel = row.channel
			local options = {button("retranslate", label("retranslate"), retranslate,style.Primary), toggle_option("channel", channel, "incoming"),
				option("languages", label("languages"), || -> choose_languages("channel",channel), {opens=true})}
			add_korean(options,channel)
			options[#options+1] = ignore_option("channel",channel)
			if row.long then options[#options+1] = option("expand", label(row.expanded and "collapse" or "expand"), expand) end
			if row.author then options[#options+1] = ignore_option("user",row.author.id) end
			local guild = rt.guild(channel)
			if guild then options[#options+1] = ignore_option("guild",guild) end
			return {title=label("menu"), options=options}
		end)
	end
	local fn stats()
		local lines, data = {}, rt.cache.stats()
		for _, key in ipairs({"entries","expired","hits","misses"}) do lines[#lines+1] = label(key) .. " " .. data[key] end
		return table.concat(lines, " · ")
	end
	local fn manage_cache()
		local channel = rt.active
		menu(fn()
			local options, data = {}, rt.cache.stats()
			local target = languages.google_code(rt.preferences(channel).in_to)
			local values = {channel=channel and display_name("channel",channel) or label("no_channel"), language=language(target)}
			for _, scope in ipairs({"channel","language","expired","account","all"}) do
				local title = label(scope == "language" and "target" or scope)
				local fn clear()
					if rt.cache.clear(scope,scope == "language" and target or channel) then rt.configure(false); i18n.notify("cleared") end
				end
				options[#options+1] = scope == "all" and button(scope, label("clear_all") .. " · " .. title,clear,style.Danger,true)
					or option(scope, title, (scope != "channel" or channel) and clear or nil,
						{value=values[scope], section=scope == "channel" and "clear" or nil, keep=true})
			end
			local lookups = data.hits + data.misses
			local rate = lookups > 0 and string.format("%.0f%% (%d / %d)", 100*data.hits/lookups, data.hits, lookups) or "—"
			return {title=label("cache"), options=options, live=true, card=ui.card({
				ui.row(label("entries"), tostring(data.entries)), {type="divider"},
				ui.row(label("expired"), tostring(data.expired)), {type="divider"},
				ui.row(label("hit_rate"), rate)
			})}
		end)
	end
	local fn credentials(key)
		local fn change(value)
			local ok, saved
			if value then ok, saved = pcall(astral.secrets.set,key,text.trim(value))
			else ok, saved = pcall(astral.secrets.delete,key) end
			if ok and saved then rt.configure(false) else i18n.notify("storage_error") end
		end
		local save = button("save", label("save"),change,style.Primary)
		save.check = fn(value)
			if not value:find("%S") or value:find("[%c]") or #value > 8192 then return "auth" end
		end
		local stored = (astral.secrets.get(key) or "") != ""
		local options = {save, button("cancel", label("cancel"),fn() end,style.Secondary)}
		if stored then options[3] = button("delete_key", label("delete_key"), || -> change(nil),style.Danger) end
		menu(|| -> {title=label(key), subtitle=label(stored and "key_set" or "unset") .. " · " .. label("key_hint"), options=options,
			input={key="value", value="", placeholder=label("key_placeholder")}})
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
			menu(|| -> {title=label("usage"), card=ui.card({{type="text", text=result}}),
				options={button("copy", label("copy"), || -> i18n.copy(result),style.Secondary)}})
		end)
	end
	local fn edit(row)
		local key, default, kind = row[1], row[2], row[3]
		if type(default) == "boolean" then return toggle(nil,nil,key) end
		if kind == "language" then return picker(nil,nil,key) end
		if type(kind) == "table" then
			local options = {}
			for _, choice in ipairs(settings.options(row)) do
				local selected = config[key] == choice.value
				options[#options+1] = option(choice.value, choice.title, || -> astral.settings.set(key, choice.value),
					{value=selected and "✓" or nil, selected=selected})
			end
			return menu(|| -> {title=label(key), subtitle=i18n.hint(key), options=options})
		end
		local number = type(default) == "number"
		local fallback = default == "" and label("unset") or tostring(default)
		local facts = (number and row[3] .. "–" .. row[4] .. " · " or "") .. label("default") .. ": " .. fallback
		local hint = i18n.hint(key)
		local save = button("save", label("save"), |value| -> astral.settings.set(key, number and tonumber(value) or value),style.Primary)
		if number then
			save.check = fn(value)
				value = tonumber(value)
				if not value or value < row[3] or value > row[4] or key != "confidence" and value % 1 != 0 then return "out_of_range" end
			end
		end
		menu(|| -> {title=label(key), subtitle=hint and hint .. "\n" .. facts or facts,
			options={save, button("reset", label("reset"), || -> astral.settings.set(key, default),style.Secondary)},
			input={key="value", value=tostring(config[key]), placeholder=fallback}})
	end
	local fn tool(key,section)
		return option(key, label(key), || -> panels.open(key), {section=section, opens=key != "connection" and key != "export"})
	end
	local fn all_settings()
		menu(fn()
			local options = {}
			for _, row in ipairs(settings.rows) do
				local key = row[1]
				local value = config[key]
				local switch = type(value) == "boolean"
				local shown = switch and state(value) or row[3] == "language" and language(value)
					or type(row[3]) == "table" and settings.choice(value) or value == "" and label("unset") or tostring(value)
				options[#options+1] = option(switch and switch_id(key,value) or key, label(key), || -> edit(row), {value=shown, section=settings.sections[key], keep=switch,
					active=switch and value, opens=not switch, stacked=key == "endpoint" or key == "region"})
			end
			for i, key in ipairs(settings.buttons) do options[#options+1] = tool(key,i == 1 and "tools" or nil) end
			return {title=label("all_settings"), options=options, live=true}
		end)
	end
	local fn server(id)
		menu(|| -> {title=label("guild"), card=ui.card({{type="text", text=display_name("guild",id)}}), options=scoped("guild",id), live=true})
	end
	local fn channel_state(channel)
		if channel and rt.once:has(channel) then return "once" end
		local guild = rt.guild(channel)
		local channel_rule = channel and rt.overrides["channel:" .. channel]
		local guild_rule = guild and rt.overrides["guild:" .. guild]
		local incoming = channel_rule?.incoming ?? guild_rule?.incoming ?? config.incoming
		local outgoing = channel_rule?.outgoing ?? guild_rule?.outgoing ?? config.outgoing
		if incoming then return outgoing and "both" or "incoming" end
		return outgoing and "outgoing" or "off"
	end
	local fn state_color(channel, off)
		local rgb = STATE_RGB[channel_state(channel)]
		return rgb and 0xFF000000 | rgb or off
	end
	local fn quick(channel)
		local scope = channel and "channel" or nil
		menu(fn()
			local values = rt.preferences(channel)
			local guild = rt.guild(channel)
			local options = scoped(scope,channel)
			local context = channel and display_name("channel",channel) or label("general")
			if channel then
				options[#options+1] = switch_button("next_send",rt.once:has(channel), || -> once(channel))
				add_korean(options,channel)
				if guild then
					local name = display_name("guild",guild)
					context = context .. "\n" .. name
					options[#options+1] = option("server", label("guild"), || -> server(guild), {value=name, section="guild", opens=true})
				end
			end
			for i, key in ipairs({"all_settings","connection","cache","ignore_list","usage"}) do
				options[#options+1] = tool(key,i == 1 and "tools" or nil)
			end
			local current = channel_state(channel)
			local color = state_color(channel,"muted")
			local links = {in_to={run=|| -> picker(scope,channel,"in_to")}, out_to={run=|| -> picker(scope,channel,"out_to")}}
			local items = {
				{type="row",spacing=6,items={{type="text",text="●",color=color},
					{type="text",bold=true,grow=true,text=label("state_" .. current),color=color}}},
				{type="text",text=context,color="muted",size=13}
			}
			for _, target in ipairs({"channel","guild"}) do
				local id = target == "channel" and channel or target == "guild" and guild
				if id and ignored(target,id) then
					local action = "unignore_" .. target
					items[#items+1] = ui.banner(label("ignored_" .. target), label("unignore"), action)
					links[action] = {run=|| -> ignore(target,id,false), keep=true}
				end
			end
			for _, item in ipairs({
				{type="divider"},
				ui.row(label("receive"), language(values.in_from) .. " → " .. language(values.in_to), "in_to", {opens=true,filled=true}),
				ui.row(label("send"), language(values.out_from) .. " → " .. language(values.out_to), "out_to", {opens=true,filled=true}),
				{type="text",text=languages.services[config.service] .. "\n" .. stats(),color="muted",size=12}
			}) do items[#items+1] = item end
			return {title=label("status"), options=options, card=ui.card(items,STATE_RGB[current] or ui.ACCENT), links=links, live=true}
		end)
	end
	fn panels.open(key)
		rt.observe()
		if key == "status" then quick(rt.active)
		elseif key == "all_settings" then all_settings()
		elseif key == "ignore_list" then ignore_list()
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
	fn panels.register()
		astral.ui.insert({ id = "search.entry", path = "^" }, fn(node)
			local channel = rt.track(node)
			if not channel then return nil end
			return {type = "image", icon = ICON, width = 24, height = 24, margin = 6, label = label("incoming"),
				color = state_color(channel,"text"), position = astral.InsertPosition.Start, action = "toggle"}
		end, fn(node)
			local channel = rt.track(node)
			if channel then toggle("channel",channel,"incoming") end
		end)
		local composer = { label = label("status"), icon = ICON }
		composer.visible = fn(node)
			local channel = rt.track(node)
			composer.color = state_color(channel,"text")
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
