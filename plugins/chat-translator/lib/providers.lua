local languages = require("lib.languages")
local queue = require("lib.queue")
local text = require("lib.text")
local providers = { azure_default = "https://api.cognitive.microsofttranslator.com" }
local SAFE_INTEGER = 9007199254740991
local URL_BYTES <const> = 4096
local BING_ORIGIN <const> = "https://www.bing.com"
local BING_PAGE = BING_ORIGIN .. "/translator"
local BING_AGENT <const> = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36"
local BING_CHUNK_UNITS, BING_BODY_BYTES = 2800, 128 * 1024
local BING_DEFAULT_MS, BING_MIN_MS, BING_MARGIN_MS = 600000, 60000, 30000
local BING_PACE_MS, BACKOFF_MS, MIN_HTTP_MS = 250, 1000, 1000
local session = { sequence = 0, lane = {}, next_at = 0 }
local now = astral.time.now_ms

local escape = {}
for byte = 0, 255 do
	escape[string.char(byte)] = string.format("%%%02X", byte)
end
local fn encode(value)
	return (value:gsub("[^%w_.~-]", escape))
end

fn providers.redact(value, provider)
	local variants = {}
	local fn collect(secret)
		if secret == "" then return end
		variants[#variants+1] = secret
		for _, pattern in ipairs({"[^%w_.!~*'()%-]", "[^%w_.~%-]", "[^%w_.*%-]", "[^%w_.%-]"}) do
			local encoded = secret:gsub(pattern, escape)
			variants[#variants+1] = encoded
			variants[#variants+1] = encoded:gsub("%%20", "+")
		end
	end
	for _, key in ipairs({"deep_key", "azure_key"}) do
		local raw = provider[key] or ""
		collect(raw)
		if text.trim(raw) != raw then collect(text.trim(raw)) end
	end
	table.sort(variants, |a,b| -> #a > #b)
	for _, variant in ipairs(variants) do
		local encoded = variant:find("%", 1, true)
		local source = encoded and value:lower() or value
		local needle = encoded and variant:lower() or variant
		local chunks, pos = {}, 1
		while true do
			local first, last = source:find(needle, pos, true)
			if not first then break end
			chunks[#chunks+1], chunks[#chunks+2] = value:sub(pos, first-1), "[redacted]"
			pos = last+1
		end
		if pos > 1 then
			chunks[#chunks+1] = value:sub(pos)
			value = table.concat(chunks)
		end
	end
	return value
end

fn providers.azure_endpoint(value)
	local raw = text.trim(value or ""):lower()
	if raw == "" then raw = providers.azure_default end
	local host, path = raw:match("^https://([a-z0-9.%-]+)(.*)$")
	if not host or #host > 253 then error("endpoint", 0) end
	path = path:gsub("/+$","")
	if path != "" and path != "/translate" and path != "/translator/text/v3.0" and path != "/translator/text/v3.0/translate" then
		error("endpoint", 0)
	end
	local custom = host:match("^(.+)%.cognitiveservices%.azure%.com$")
	local sub = custom or host:match("^(.+)%.api%.cognitive%.microsofttranslator%.com$")
	if sub then
		for label in (sub .. "."):gmatch("([^.]*)%.") do
			if #label == 0 or #label > 63 or label:match("^%-") or label:match("%-$") then error("endpoint", 0) end
		end
	elseif "https://" .. host != providers.azure_default then
		local region = host:match("^api%-(%a+)%.cognitive%.microsofttranslator%.com$")
		if region != "nam" and region != "eur" and region != "apc" then error("endpoint", 0) end
	end
	return "https://" .. host .. (custom and "/translator/text/v3.0" or "") .. "/translate"
end

local fn header(value)
	local clean = text.trim(value or "")
	if clean == "" or clean:find("[%c]") then error("auth", 0) end
	return clean
end

fn providers.decode(raw)
	if type(raw) != "string" then return nil end
	local ok, decoded = pcall(astral.json.decode, raw)
	if ok and type(decoded) == "table" then return decoded end
end

local status_errors = { [400] = "invalid", [401] = "auth", [403] = "auth", [429] = "rate", [456] = "quota" }
local fn retry_delay(headers)
	for name, value in pairs(headers or {}) do
		if name:lower() == "retry-after" then
			local seconds = tonumber(value)
			if seconds and seconds >= 0 then return math.ceil(seconds * 1000.0) end
		end
	end
	return BACKOFF_MS
end
local fn send(job, options, bing)
	if bing then queue.delay(job, session.next_at - now()) end
	if job.observe then job.observe() end
	if not job.active then error("cancelled", 0) end
	if job.deadline then
		options.timeout_ms = job.deadline - now()
		if options.timeout_ms < MIN_HTTP_MS then error("timeout", 0) end
	end
	local response = astral.await(fn(done)
		local ok, id = pcall(astral.net.request, options, done)
		if not ok or not id then error("network", 0) end
		job.request_id = id
	end)
	job.request_id = nil
	if bing then session.next_at = now() + BING_PACE_MS end
	if job.active and job.observe then job.observe() end
	if not job.active then error("cancelled", 0) end
	return response
end
local fn request(job, options, service, html)
	local bing = service == "bing"
	local response = send(job, options, bing)
	if response?.status == 429 and service and not html and not job.retried then
		local available = job.deadline - now() - MIN_HTTP_MS
		if available <= 0 then error("rate", 0) end
		job.retried = true
		queue.delay(job, math.min(available, retry_delay(response.headers)))
		response = send(job, options, bing)
	end
	if not response or not response.ok then
		local reason = status_errors[response?.status] or "network"
		error(bing and reason == "auth" and "bing_session" or reason, 0)
	end
	if html then return response.body end
	local data = response.json or providers.decode(response.body)
	if type(data) != "table" then error("response", 0) end
	if bing and not data[1] and data.statusCode == nil and response.body and response.body:match('^%s*{') and
		response.body:match('"statusCode"%s*:%s*null') then data.statusCode = false end
	return data
end

local fn translate_chunks(chunks, translate)
	local results, detected, confidence = {}, nil, nil
	for i, chunk in ipairs(chunks) do
		local content = text.trim(chunk)
		if content == "" then results[i] = chunk
		else
			local translated, code, score = translate(content)
			if type(translated) != "string" or not translated:find("%S") then error("response", 0) end
			if type(code) == "string" then detected ??= code end
			if type(score) == "number" and math.abs(score) < math.huge then confidence = math.min(confidence or score, score) end
			results[i] = chunk:match("^%s*") .. translated .. chunk:match("%s*$")
		end
	end
	return table.concat(results), detected, confidence
end

local fn google_piece(job, url)
	local data = request(job, {method = "GET", url = url}, "google")
	if type(data.sentences) != "table" then error("response", 0) end
	local segments = {}
	for _, entry in ipairs(data.sentences) do
		if type(entry) == "table" and type(entry.trans) == "string" then segments[#segments+1] = entry.trans end
	end
	local ld = type(data.ld_result) == "table" and data.ld_result or {}
	return table.concat(segments), data.src or ld.srclangs?[1], data.confidence or ld.srclangs_confidences?[1]
end

local fn google(job, value, source, target)
	local prefix = "https://translate.googleapis.com/translate_a/single?client=gtx&dt=t&dj=1&sl=" .. source .. "&tl=" .. target .. "&q="
	local limit = URL_BYTES - #prefix
	local encoded = encode(value)
	if #encoded <= limit then return google_piece(job, prefix .. encoded) end
	local chunks = text.message_chunks(value, limit, |unit| -> #encode(unit))
	return translate_chunks(chunks, fn(content) return google_piece(job, prefix .. encode(content)) end)
end

local fn bing_config(html)
	if type(html) != "string" or #html > 2 * 1024 * 1024 then error("response", 0) end
	local ig = html:match('IG:%s*"([^"]+)"')
	local iid = html:match('data%-iid="([^"]+)"')
	local raw = html:match("params_AbusePreventionHelper%s*=%s*(%[[^%]]+%])")
	if not ig or #ig > 1024 or not iid or #iid > 1024 or not raw or #raw > 8192
		or not raw:match("^%[%s*[1-9]%d*%s*,") or raw:match(",%s*null%s*%]") then error("response", 0) end
	local tuple = providers.decode(raw)
	if not tuple or #tuple < 2 or #tuple > 3 or type(tuple[1]) != "number" or tuple[1] > SAFE_INTEGER
		or type(tuple[2]) != "string" or #tuple[2] == 0 or #tuple[2] > 4096 then error("response", 0) end
	local lifetime = tuple[3] ?? BING_DEFAULT_MS
	if type(lifetime) != "number" or not (lifetime >= 0 and lifetime < math.huge) then error("response", 0) end
	return { ig = encode(ig), iid = encode(iid), token = encode(tuple[2]),
		key = math.tointeger(tuple[1]), expires = astral.time.now_ms() + math.max(BING_MIN_MS, lifetime) - BING_MARGIN_MS }
end

local fn fresh()
	return session.config and session.config.expires > astral.time.now_ms()
end
local fn extract(root)
	local item = root[1]
	if type(item) != "table" or type(item.translations) != "table" or type(item.translations[1]) != "table" then
		error("response", 0)
	end
	return item.translations[1].text, type(item.detectedLanguage) == "table" and item.detectedLanguage.language or nil
end
local fn bing_piece(job, content, source, target)
	for attempt = 1, 2 do
		if not fresh() then
			local html = request(job, { url = BING_PAGE, method = "GET",
				headers = { Accept = "text/html", ["User-Agent"] = BING_AGENT } }, "bing", true)
			session.config = bing_config(html)
		end
		local config = session.config
		local body = "fromLang=" .. encode(source) .. "&text=" .. encode(content) .. "&token=" .. config.token
			.. "&key=" .. config.key .. "&to=" .. encode(target) .. "&tryFetchingGenderDebiasedTranslations=false"
		if #body > BING_BODY_BYTES then error("too_long", 0) end
		session.sequence += 1
		local root = request(job, {
			url = BING_ORIGIN .. "/ttranslatev3?isVertical=1&&IG=" .. config.ig .. "&IID=" .. config.iid
				.. "&SFX=" .. session.sequence .. "&ref=TThis&edgepdftranslator=1",
			method = "POST", body = body, headers = { ["Content-Type"] = "application/x-www-form-urlencoded;charset=UTF-8",
				Accept = "application/json", Origin = BING_ORIGIN, Referer = BING_PAGE, ["User-Agent"] = BING_AGENT }
		}, "bing")
		if root[1] or root.statusCode == nil then
			local result, detected = extract(root)
			if type(result) != "string" or not result:find("%S") or astral.text.length(result) > 128000 then error("response", 0) end
			return result, detected
		end
		session.config = nil
		if attempt == 2 then error("bing_session", 0) end
	end
end

local fn bing(job, value, source, target)
	queue.acquire(job, session.lane)
	local chunks = text.message_chunks(value, BING_CHUNK_UNITS)
	local from = source == "auto" and "auto-detect" or source
	local translated, detected = translate_chunks(chunks, fn(content) return bing_piece(job, content, from, target) end)
	return (translated:gsub("\r\n?", "\n")), detected
end

local fn deep(job, provider, body)
	local domain = provider.service == "deepl-pro" and "api" or "api-free"
	return request(job, {
		url = "https://" .. domain .. ".deepl.com/v2/" .. (body and "translate" or "usage"),
		method = body and "POST" or "GET", body = body and astral.json.encode(body),
		headers = { Authorization = "DeepL-Auth-Key " .. header(provider.deep_key), ["Content-Type"] = "application/json" }
	})
end

local fn iso_time(value)
	if type(value) != "string" then return false end
	local y,m,d,h,minute,s,tail = value:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)(.*)$")
	if not y then return false end
	local leap = y % 4 == 0 and (y % 100 != 0 or y % 400 == 0)
	local days = {31, leap and 29 or 28,31,30,31,30,31,31,30,31,30,31}
	local zone = tail:gsub("^%.%d+", "")
	local zh, zm = zone:match("^[+-](%d%d):(%d%d)$")
	return (zone == "Z" or zh and tonumber(zh) < 24 and tonumber(zm) < 60)
		and tonumber(d) >= 1 and tonumber(d) <= (days[tonumber(m)] or 0)
		and tonumber(h) < 24 and tonumber(minute) < 60 and tonumber(s) < 60
end

fn providers.usage(job, provider)
	if not provider.service:match("^deepl") then error("deep_only", 0) end
	local data, result = deep(job, provider), {}
	for _, field in ipairs({"character_count","character_limit","api_key_character_count","api_key_character_limit"}) do
		local n = data[field]
		if type(n) == "number" and n >= 0 and n <= SAFE_INTEGER and n % 1 == 0 then result[field] = n end
	end
	if not result.character_count or not result.character_limit then error("response", 0) end
	for _, field in ipairs({"start_time","end_time"}) do
		if iso_time(data[field]) then result[field] = data[field] end
	end
	return result
end

fn providers.translate(job, provider, value, from, to)
	local service = provider.service
	local source = languages.normalize(from, service, true)
	local target = languages.normalize(to, service)
	local translated, detected, confidence
	if service == "google" then
		translated, detected, confidence = google(job, value, source, target)
	elseif service == "bing" then
		translated, detected = bing(job, value, source, target)
	elseif service == "azure" then
		local endpoint = providers.azure_endpoint(provider.endpoint)
		local headers = { ["Content-Type"] = "application/json", ["Ocp-Apim-Subscription-Key"] = header(provider.azure_key) }
		if text.trim(provider.region or "") != "" then headers["Ocp-Apim-Subscription-Region"] = header(provider.region) end
		translated, detected = extract(request(job, { method = "POST", headers = headers,
			url = endpoint .. "?api-version=3.0&to=" .. target .. (source == "auto" and "" or "&from=" .. source),
			body = astral.json.encode({ { ["Text"] = value } }) }))
	else
		local ok, data = pcall(deep, job, provider, { text = { value }, target_lang = target, source_lang = source != "auto" and source or nil })
		if not ok then
			if provider.fallback == true and data == "quota" and job.active then
				return providers.translate(job, { service = "google" }, value, from, to)
			end
			error(data, 0)
		end
		local item = type(data.translations) == "table" and data.translations[1]
		if type(item) != "table" then error("response", 0) end
		translated, detected = item.text, item.detected_source_language
	end
	if type(translated) != "string" or not translated:find("%S") then error("response", 0) end
	return { text = translated, service = service, detected = type(detected) == "string" and detected or source,
		confidence = type(confidence) == "number" and math.abs(confidence) < math.huge and confidence or nil }
end
return providers
