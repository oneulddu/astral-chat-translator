local languages = require("lib.languages")
local providers = require("lib.providers")
local translations = require("lib.cache")
local i18n = require("lib.i18n")
local label = i18n.label
local settings = {}
settings.sections = {locale="general",incoming="receive",outgoing="send",replace_message_content="appearance",skip_code="advanced"}
settings.fields = {"in_from", "in_to", "out_from", "out_to"}
settings.buttons = {"status", "deep_key", "azure_key", "usage", "connection", "ignore_list", "cache", "export"}
settings.rows = {
	{"locale","auto",{"auto","ko","en"}}, {"service","google",{"google","bing","deepl","deepl-pro","azure"}},
	{"fallback",false}, {"region",""}, {"endpoint",providers.azure_default},
	{"incoming",false}, {"in_from","auto","language"}, {"in_to","ko","language"},
	{"outgoing",false}, {"out_from","auto","language"}, {"out_to","en","language"},
	{"preview",true}, {"replace_message_content",true}, {"show_original",false},
	{"display","translated",{"translated","dual","toggle","compact"}}, {"shortcuts",true},
	{"simple_mode",false}, {"skip_code",true}, {"skip_bots",true}, {"skip_own",true}, {"skip_same",true},
	{"skip_translated",true}, {"show_failure_reasons",false}, {"max_chars",2000,0,8000,100},
	{"max_lines",20,0,200,1}, {"collapse_at",480,0,4000,10}, {"confidence",0,0,1,0.1},
	{"concurrency",4,1,8,1}, {"max_entries",translations.max_entries,0,translations.max_entries,100}, {"ttl_days",30,0,365,1}
}
fn settings.choice(value)
	if value == "auto" then return label("device") end
	if value == "ko" then return "한국어" end
	if value == "en" then return "English" end
	return languages.services[value] or label(value)
end
fn settings.options(row)
	if row[3] == "language" then
		return languages.options(i18n.locale(), astral.settings.get("service","google"), row[1]:match("_from$") != nil)
	end
	local options = {}
	for i, value in ipairs(row[3]) do
		options[i] = {value = value, title = settings.choice(value)}
	end
	return options
end
fn settings.provider()
	local values = astral.settings.values
	return { service = values.service, endpoint = values.endpoint, region = values.region, fallback = values.fallback,
		deep_key = astral.secrets.get("deep_key") or "", azure_key = astral.secrets.get("azure_key") or "" }
end
fn settings.export()
	local config, provider = {}, settings.provider()
	for _, row in ipairs(settings.rows) do
		local value = astral.settings.values[row[1]]
		config[row[1]] = type(value) == "string" and providers.redact(value, provider) or value
	end
	return astral.json.encode(config, { indent = 2 })
end
fn settings.register(open, changed)
	local updating = false
	local fn define()
		updating = true
		local section = label("general")
		astral.settings.notice("privacy", section, { subtitle = astral.i18n.t("PRIVACY") })
		for _, row in ipairs(settings.rows) do
			local key, default, kind = row[1], row[2], row[3]
			if settings.sections[key] then section = label(settings.sections[key]) end
			local title = label(key)
			if type(default) == "boolean" then
				astral.settings.switch(key, title, default, { section = section,
					subtitle = key == "preview" and astral.i18n.t("PREVIEW_HINT") or nil })
			elseif type(default) == "number" then
				astral.settings.number(key, title, { section = section, default = default, min = row[3], max = row[4], step = row[5] })
			elseif kind then
				local selected
				if kind == "language" then
					local service = astral.settings.values.service
					default = languages.language_option_code(default, service)
					selected = languages.language_option_code(astral.settings.get(key, default), service)
					if not selected then selected = default; i18n.notify("language") end
				end
				local value = astral.settings.choice(key, title, settings.options(row), default,
					{ section = section, searchable = kind == "language" })
				if selected and value != selected then astral.settings.set(key, selected) end
			else
				astral.settings.text(key, title, default, { section = section })
			end
		end
		for _, key in ipairs(settings.buttons) do
			astral.settings.button(key, label(key), || -> open(key), {section = label("tools"),
				subtitle = key == "status" and astral.i18n.t("STATUS_HINT") or nil})
		end
		updating = false
	end
	define()
	for _, row in ipairs(settings.rows) do
		local key = row[1]
		astral.settings.on_change(key, fn()
			if updating then return end
			if key == "locale" or key == "service" then define() end
			changed()
		end)
	end
end
return settings
