local languages = require("lib.languages")
local text = {}
text.BOLD, text.ITALIC, text.UNDERLINE, text.STRIKE = 1, 2, 4, 8
text.markers = {
	["*"]=text.ITALIC, ["**"]=text.BOLD, ["***"]=text.BOLD | text.ITALIC,
	["_"]=text.ITALIC, ["__"]=text.UNDERLINE, ["___"]=text.UNDERLINE | text.ITALIC, ["~~"]=text.STRIKE
}
local OPEN, CLOSE = "\u{E000}", "\u{E001}"
local token_run = regex.new("/" .. OPEN .. "+(?:[0-9]+" .. CLOSE .. ")?/u")
local letters = regex.new([[/\p{L}/u]])
local nonletters = regex.new([[/\P{L}+/gu]])
local markup = regex.new([=[/\\[\\`*_~|\[\]()<>#]|`+|<https?:\/\/[^\s>]+>|(?:\]\()?https?:\/\/[^\s<>()`|]+(?:\([^\s<>()`|]*\)[^\s<>()`|]*)*|<a?:[\w~]+:\d+>|<@[!&]?\d+>|<#\d+>|<\/[^:>\r\n]+:\d+>|<t:-?\d+(?::[tTdDfFRsS])?>|<id:(?:customize|browse|guide|linked-roles|home)>|@(?:everyone|here)\b|\[|\*+|_+|~~|\|\||[]+/iu]=])
local heading = regex.new([=[/^\s*(?:>{1,3}|#{1,3}|-#)[ \t]+/]=])
local list_item = regex.new([=[/^[ \t]*(?:[-*]|[0-9]{1,9}\.)[ \t]+/]=])
local marker = regex.new([=[/(?:^|\n)\s*(?:-#\s*)?(?:\*?\((?:translated|번역됨)\)\*?|translated from\s+[^\n]+|translated by chattranslator|번역됨)\s*$|`\([^`\n]+\s→\s[^`\n]+\)`\s*$/iu]=])
local scripts = {
	ko = regex.new([[/^\p{Hangul}+$/u]]),
	ja = regex.new([[/^[\p{Han}\p{Hiragana}\p{Katakana}ー]+$/u]]),
	th = regex.new([[/^\p{Thai}+$/u]]),
	el = regex.new([[/^\p{Greek}+$/u]])
}
local kana = regex.new([[/[\p{Hiragana}\p{Katakana}]/u]])

fn text.trim(value)
	return value:match("^%s*(.-)%s*$")
end

fn text.byte_chunks(value, limit, oversized)
	local chunks, first = {}, 1
	while #value-first+1 > limit do
		local boundary = utf8.offset(value, 0, first+limit)
		if boundary == first then error("too_long", 0) end
		-- Include the first overflowing codepoint so the final grapheme is never cut short.
		local window = value:sub(first,utf8.offset(value,2,boundary)-1)
		local count = astral.text.length(window)
		local chunk
		if count == 1 then
			chunk = oversized and astral.text.truncate(value:sub(first),1,"") or value:sub(first,boundary-1)
		else
			chunk = astral.text.truncate(window,count-1,"")
		end
		chunks[#chunks+1] = count == 1 and oversized or chunk
		first += #chunk
	end
	chunks[#chunks+1] = value:sub(first)
	return chunks
end

local fn inline(line, literal, protect)
	local head_end = select(2, heading:search(line))
	if head_end then protect(line:sub(1, head_end)) end
	local cursor = (head_end or 0) + 1
	local matches, pending = {}, {}
	local pos = cursor
	while pos <= #line do
		local first, last = markup:search(line, pos)
		if not first then break end
		local part = line:sub(first, last)
		local item = { first = first, last = last }
		if part:sub(1, 1) == "`" then
			item.tick = part
		elseif part == "[" then
			item.skip = true
			pending.link = item
		elseif part:sub(1, 2) == "](" then
			local closed = line:sub(last+1, last+1) == ")"
			if closed then item.last += 1 end
			if pending.link and closed then pending.link.skip = false
			else item.unpaired = true end
			pending.link = nil
		elseif part == "_" or part == "*" or part == "***" or part == "___" then
			local delimiter = part:sub(1,1)
			local before, after = first > 1 and line:sub(first-1, first-1) or "", line:sub(last+1, last+1)
			item.skip = #part == 1
			if pending[delimiter] and before:match("%S") and (delimiter == "*" or not after:match("%w")) then
				pending[delimiter].skip = false
				pending[delimiter], item.skip = nil, false
			elseif after:match("%S") and (delimiter == "*" or not before:match("%w")) then
				pending[delimiter] = item
			end
		end
		matches[#matches+1] = item
		pos = item.last + 1
	end
	local runs = {}
	for i = #matches, 1, -1 do
		local item = matches[i]
		if item.tick then
			local closer = runs[item.tick]
			if closer then item.last = closer else item.skip = true end
			runs[item.tick] = item.first + #item.tick - 1
		end
	end
	for _, item in ipairs(matches) do
		if item.first >= cursor and not item.skip then
			literal(line:sub(cursor, item.first-1))
			protect(line:sub(item.first, item.last), item.unpaired, line, item.first, item.last)
			cursor = item.last + 1
		end
	end
	literal(line:sub(cursor))
	return head_end != nil or list_item:search(line) != nil
end

local fn fence(line)
	local start = line:match("^[ \t>]*()")
	local run = line:match("^```+", start) or line:match("^~~~+", start)
	if run then return run, start + #run end
end

local fn display_token(value)
	if text.markers[value] or value == "[" or value:sub(1,2) == "](" then return "" end
	local first = value:sub(1,1)
	if first == "\\" then return value:sub(2) end
	if first == "`" then
		local ticks = value:match("^`+")
		if #ticks <= 2 then return value:sub(#ticks+1,-#ticks-1) end
	end
	local run, start = fence(value)
	if run then
		local body = value:sub(start)
		local newline = body:find("[\r\n]")
		if newline then
			return (body:sub(newline):gsub("^\r?\n?", ""):gsub("[\r\n]+[ \t>]*" .. run .. run:sub(1,1) .. "*[ \t]*$", ""))
		end
		return (body:gsub(run .. "$", ""))
	end
	if heading:search(value) then return "" end
	return value
end

fn text.prepare(input)
	local width, offset = 1, 1
	while true do
		local first, last = token_run:search(input, offset)
		if not first then break end
		local run = input:sub(first, last):match("^[^0-9]+")
		width = math.max(width, #run // #OPEN + 1)
		offset = last + 1
	end
	local prefix = OPEN:rep(width)
	local body, plain, parts = {}, {}, {}
	local hidden, inside, has_spoiler, emphasis, unpaired = {}, false, false, {}, {}
	local fn literal(fragment)
		body[#body+1], plain[#plain+1] = fragment, fragment
	end
	local fn token(fragment)
		body[#body+1] = prefix .. #parts .. CLOSE
		if fragment == "||" then inside, has_spoiler = not inside, true
		elseif inside then hidden[#parts+1] = true end
		plain[#plain+1], parts[#parts+1] = " ", fragment
	end
	local fn close_marker(delimiter)
		unpaired[emphasis[delimiter]], emphasis[delimiter] = nil, nil
	end
	local fn protect(fragment, unmatched, line, first, last)
		if unmatched then unpaired[#parts+1] = true
		elseif fragment == "**" or fragment == "__" or fragment == "~~" or fragment == "***" or fragment == "___" then
			local delimiter = fragment:sub(1,2)
			local before = first > 1 and line:sub(first-1, first-1) or ""
			local after = line:sub(last+1, last+1)
			if emphasis[delimiter] and before:match("%S") and (delimiter != "__" or not after:match("%w")) then
				close_marker(delimiter)
			else
				unpaired[#parts+1] = true
				if after:match("%S") and (delimiter != "__" or not before:match("%w")) then
					emphasis[delimiter] = #parts+1
				end
			end
		elseif #fragment > 2 and fragment:match("^[Hh][Tt][Tt][Pp][Ss]?://") then
			local trimmed, punct = fragment:match("^(.-)([.,:;!?]+)$")
			local base, closers = trimmed or fragment, {}
			while #base > 2 and emphasis[base:sub(-2)] do
				local suffix = base:sub(-2)
				close_marker(suffix)
				closers[#closers+1] = suffix
				base = base:sub(1, -3)
			end
			if #closers > 0 then
				token(base)
				for i = #closers, 1, -1 do token(closers[i]) end
				if punct then literal(punct) end
				return
			end
		end
		token(fragment)
	end
	local cursor, opened, block_start, has_fence = 1, nil, nil, false
	local has_block = false
	while cursor <= #input do
		local eol, tail = input:find("[\r\n]", cursor)
		eol ??= #input + 1
		tail ??= #input
		if input:sub(eol, eol+1) == "\r\n" then tail += 1 end
		local line = input:sub(cursor, eol-1)
		local run, start = fence(line)
		if opened then
			if run and run:sub(1, #opened) == opened then
				protect(input:sub(block_start, cursor+start-2))
				opened = nil
				inline(line:sub(start), literal, protect)
			end
		elseif run then
			has_block = true
			local _, finish = line:find(run, start, true)
			if finish then
				protect(line:sub(1, finish))
				inline(line:sub(finish+1), literal, protect)
			else
				opened, block_start, has_fence = run, cursor, true
			end
		else
			has_block = inline(line, literal, protect) or has_block
		end
		if not opened then literal(input:sub(eol, tail)) end
		cursor = tail + 1
	end
	if opened then protect(input:sub(block_start)) end
	local fn restore(output)
		local seen, count, result, at = {}, 0, {}, 1
		local masked = false
		if has_spoiler and (output:find("||",1,true) or output:find("`",1,true) or output:find("~~~",1,true)) then
			error("integrity", 0)
		end
		while true do
			local first = output:find(OPEN, at, true)
			local end_tag = output:find(CLOSE, at, true)
			if not first and not end_tag then break end
			if not first or not end_tag or output:sub(first,first+#prefix-1) != prefix then
				error("integrity", 0)
			end
			local digits = output:sub(first+#prefix,end_tag-1):match("^%s*([0-9]+)%s*$")
			local index = digits and tonumber(digits)
			if not index or tostring(index) != digits or not parts[index+1] or seen[index] then error("integrity", 0) end
			local part = parts[index+1]
			if part == "||" then
				if output:sub(first-1,first-1) == "\\" then error("integrity", 0) end
				masked = not masked
			elseif masked != (hidden[index+1] or false) then error("integrity", 0) end
			seen[index], count = true, count+1
			result[#result+1] = output:sub(at, first-1)
			result[#result+1] = part
			at = end_tag + #CLOSE
		end
		if count != #parts then error("integrity", 0) end
		result[#result+1] = output:sub(at)
		return table.concat(result)
	end
	local fn display(limit)
		if #parts == 0 and (limit == 0 or astral.text.length(input) <= limit) then return input, false end
		local visible_parts, masked, part_index, length, bytes = {}, false, 0, 0, 0
		for i, fragment in ipairs(body) do
			local protected = fragment:sub(1,#prefix) == prefix
			if protected then
				part_index += 1
				fragment = parts[part_index]
				if unpaired[part_index] then protected = false end
			end
			local raw_bytes = #fragment
			if fragment == "||" then
				masked = not masked
				fragment = masked and "▰▰▰" or ""
			elseif masked then fragment = ""
			elseif protected then fragment = display_token(fragment) end
			local size = limit > 0 and astral.text.length(fragment) or 0
			if limit > 0 and length + size > limit then
				if not protected then visible_parts[i] = astral.text.truncate(fragment, limit-length, "") end
				return table.concat(visible_parts) .. "…", true, bytes + #(visible_parts[i] or "")
			end
			bytes += raw_bytes
			length += size
			visible_parts[i] = fragment
		end
		return table.concat(visible_parts), false
	end
	-- Keep only alternating prose/token byte lengths, not three run tables per retained row.
	local fn layout()
		if #parts == 0 then return end
		local lengths, part, prose = {}, 0, 0
		for _, fragment in ipairs(body) do
			if fragment:sub(1,#prefix) == prefix then
				part += 1
				if unpaired[part] then prose += #parts[part]
				else
					lengths[#lengths+1] = utf8.char(prose, #parts[part])
					prose = 0
				end
			else
				prose += #fragment
			end
		end
		if #lengths == 0 then return end
		lengths[#lengths+1] = utf8.char(prose)
		return table.concat(lengths)
	end
	local visible = table.concat(plain)
	return { body = table.concat(body), plain = visible, restore = restore, display = display, layout = layout,
		has_fence = has_fence, has_block = has_block, meaningful = letters:search(visible) != nil }
end

-- Bing counts UTF-16 units, not bytes or graphemes.
local fn units(value)
	local _, supplementary = value:gsub("[\240-\244]", "")
	return utf8.len(value) + supplementary
end
fn text.message_chunks(value, limit, measure)
	measure ??= units
	if value == "" then return {} end
	if measure(value) <= limit then return {value} end
	local chunks, pieces = {}, {}
	local at = 1
	while at <= #value do
		local first, last = token_run:search(value, at)
		if first != at then
			local segment = astral.text.graphemes(value:sub(at, first and first-1 or #value))
			table.move(segment, 1, #segment, #pieces+1, pieces)
		end
		if not first then break end
		pieces[#pieces+1] = value:sub(first, last)
		at = last + 1
	end
	at = 1
	while at <= #pieces do
		local low, high = at-1, math.min(#pieces, at+limit-1)
		while low < high do
			local mid = (low+high+1)//2
			if measure(table.concat(pieces,"",at,mid)) <= limit then low = mid else high = mid-1 end
		end
		if low < at then error("too_long", 0) end
		if low < #pieces then
			for i = low, at, -1 do
				if pieces[i]:match("^%s") then
					if measure(table.concat(pieces,"",i+1,low+1)) <= limit then low = i end
					break
				end
			end
		end
		chunks[#chunks+1] = table.concat(pieces,"",at,low)
		at = low+1
	end
	return chunks
end

local fn same_script(plain, target)
	local code = languages.google_code(target)
	if not scripts[code] then return false end
	local word = nonletters:replace(plain, "")
	return scripts[code]:search(word) and (code != "ja" or kana:search(word))
end

fn text.skip_reason(input, prepared, target, rules, manual)
	if not manual and rules.skip_code and prepared.has_fence then return "code_block" end
	if not prepared.meaningful then return "nothing" end
	if manual then return end
	if input:match("^%s*/") or rules.skip_translated and marker:search(input) then return "nothing" end
	if rules.skip_same and same_script(prepared.plain, target) then return "same" end
	if rules.max_chars > 0 and astral.text.length(input) > rules.max_chars then return "too_long" end
	local _, breaks = input:gsub("\r\n", "\n"):gsub("[\r\n]", "")
	if rules.max_lines > 0 and breaks >= rules.max_lines then return "too_many_lines" end
end

fn text.result_reason(result, input, target, rules)
	if rules.skip_same and (languages.google_code(result.detected) == languages.google_code(target)
		or text.trim(input) == text.trim(result.text)) then return "same" end
	if result.service == "google" and result.confidence and result.confidence < rules.confidence then return "low_confidence" end
end

fn text.resolve(base, overrides, channel, guild)
	local prefs = {}
	for _, layer in ipairs({ base, overrides["guild:" .. (guild or "")] or {}, overrides["channel:" .. (channel or "")] or {} }) do
		for key, value in pairs(layer) do prefs[key] = value end
	end
	return prefs
end

fn text.ignored(overrides, channel, guild, user)
	return overrides["channel:" .. (channel or "")]?.ignored or overrides["guild:" .. (guild or "")]?.ignored
		or overrides["user:" .. (user or "")]?.ignored or false
end
return text
