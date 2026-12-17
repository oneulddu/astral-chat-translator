local queue = require("lib.queue")
local providers = require("lib.providers")
local languages = require("lib.languages")
local text = require("lib.text")
local translations = { max_entries = 1500 }
local FILE_BYTES <const> = 512 * 1024
local DAY_MS, HIT_MS, IDLE_MS, MAX_WAIT_MS = 86400000, 60000, 3000, 15000
local now = astral.time.now_ms
local hash = astral.crypto.sha256

fn translations.identity(provider, account, channel, from, to, value)
	local service = provider.service
	local credentials = {}
	if service == "azure" then
		credentials = {hash(text.trim(provider.azure_key)), providers.azure_endpoint(provider.endpoint), text.trim(provider.region)}
	elseif service:match("^deepl") then
		credentials = {hash(text.trim(provider.deep_key)), provider.fallback}
	end
	local target = languages.normalize(to, service)
	local tuple = {account, service, credentials, languages.normalize(from, service, true), target, channel, hash(value)}
	return { key = hash(astral.json.encode(tuple)), channel = channel, language = languages.google_code(target) }
end

fn translations.new(storage_error)
	local api = {}
	local filename, limit, ttl_ms
	local entries, first, last, count, bytes = {}, nil, nil, 0, 0
	local hits, misses, written, dirty = 0, 0, 0, false
	local delayed, pending
	local fn expired(entry)
		return now() - entry.created >= ttl_ms
	end
	local fn unlink(node)
		if node.prev then node.prev.follow = node.follow else first = node.follow end
		if node.follow then node.follow.prev = node.prev else last = node.prev end
		entries[node.key] = nil
		count -= 1
		bytes -= #node.line + 2
		node.prev, node.follow = nil, nil
	end
	local fn append(node)
		node.prev = last
		if last then last.follow = node else first = node end
		last, entries[node.key] = node, node
		count += 1
		bytes += #node.line + 2
		-- Each record includes its separator; the outer brackets add two more bytes.
		while count > limit or bytes + 2 > FILE_BYTES do unlink(first) end
	end
	local fn persist(scope, value)
		local keep, drop = {}, {}
		local node = first
		while node do
			local matched = (scope == "channel" or scope == "language") and node[scope] == value
			if matched or scope == "all" or scope == "account" or scope == "expired" and expired(node) then
				drop[#drop+1] = node
			else
				keep[#keep+1] = node.line
			end
			node = node.follow
		end
		if filename then
			if #keep > 0 then
				assert(astral.files.write(filename, "[\n" .. table.concat(keep, ",\n") .. "\n]"), "storage_error")
			elseif astral.files.info(filename) then
				assert(astral.files.remove(filename), "storage_error")
			end
		end
		for _, item in ipairs(drop) do unlink(item) end
		if scope == "account" or scope == "all" then hits, misses = 0, 0 end
		delayed.cancel()
		if pending then pending(); pending = nil end
		written, dirty = now(), false
		if scope == "all" then
			for _, file in ipairs(astral.files.list()) do
				if file.name:match("^ct%-cache%-%d+%.json$") then assert(astral.files.remove(file.name), "storage_error") end
			end
		end
	end
	fn api.clear(scope, value)
		local ok = pcall(persist, scope, value)
		if not ok then storage_error() end
		return ok
	end
	fn api.flush()
		if dirty then return api.clear() end
		return true
	end
	delayed = queue.debounce(IDLE_MS, MAX_WAIT_MS, api.flush)
	local fn changed()
		dirty = true
		delayed.schedule()
	end
	fn api.configure(account, size, days)
		local name = account and "ct-cache-" .. account .. ".json" or nil
		local before = count
		limit, ttl_ms = math.min(size, translations.max_entries), days * DAY_MS
		if filename != name then
			api.flush()
			delayed.cancel()
			if pending then pending(); pending = nil end
			hits, misses, written, dirty = 0, 0, 0, false
			filename = name
			before = 0
			entries, first, last, count, bytes = {}, nil, nil, 0, 0
			local info = name and astral.files.info(name)
			if info and info.size > FILE_BYTES then
				changed()
			elseif info then
				local ok, raw = pcall(astral.files.read, name)
				if not ok or raw and (raw:sub(1,2) != "[\n" or raw:sub(-2) != "\n]") then
					storage_error()
				elseif raw then
					for line in raw:gmatch("\n([^\n]+)") do
						if line == "]" then break end
						local record = line:gsub(",$","")
						local entry = providers.decode(record)
						local valid = entry and type(entry.key) == "string" and not entries[entry.key] and type(entry.created) == "number"
							and type(entry.result) == "table" and type(entry.result.text) == "string" and type(entry.result.detected) == "string"
						if not valid then
							storage_error()
							break
						end
						entry.result, entry.line = nil, record
						before += 1
						append(entry)
					end
				end
			end
		end
		local node = first
		while node do
			local following = node.follow
			if expired(node) then unlink(node) end
			node = following
		end
		while count > limit do unlink(first) end
		if count != before then changed() end
	end
	fn api.get(id)
		local node = entries[id.key]
		if not node or expired(node) then
			if node then unlink(node); changed() end
			misses += 1
			return nil
		end
		hits += 1
		unlink(node)
		append(node)
		dirty = true
		pending ??= queue.after(math.max(IDLE_MS, written + HIT_MS - now()), fn()
			pending = nil
			api.flush()
		end)
		return astral.json.decode(node.line).result
	end
	fn api.put(id, result, provider)
		if not filename or limit == 0 or ttl_ms == 0 or provider.service != result.service then return end
		if #result.text + #result.detected > FILE_BYTES then return end
		if providers.redact(result.text, provider) != result.text or providers.redact(result.detected, provider) != result.detected then return end
		local entry = { key = id.key, channel = id.channel, language = id.language, created = now(), result = result }
		local line = astral.json.encode(entry)
		if #line + 4 > FILE_BYTES then return end
		entry.result, entry.line = nil, line
		if entries[id.key] then unlink(entries[id.key]) end
		append(entry)
		changed()
	end
	fn api.stats()
		local stale = 0
		for _, node in pairs(entries) do if expired(node) then stale += 1 end end
		return { entries = count, hits = hits, misses = misses, expired = stale }
	end
	return api
end
return translations
