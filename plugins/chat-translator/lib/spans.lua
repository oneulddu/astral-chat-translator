local text = require("lib.text")
local spans = {}
local MAX_SPANS <const> = 512
local SPAN_BYTES <const> = 8192

local fn runs_of(value, lengths, stop)
	if not lengths then return {value} end
	local runs, start = {}, 1
	for _, width in utf8.codes(lengths) do
		if stop and start+width-1 > stop then
			if #runs % 2 == 0 then runs[#runs+1] = value:sub(start, stop) .. "…"
			else runs[#runs] = runs[#runs] .. "…" end
			break
		end
		runs[#runs+1] = value:sub(start, start+width-1)
		start += width
	end
	return runs
end

-- Odd entries are prose, even entries are protected Discord syntax.
local fn walk(runs, prose, native)
	local style, hidden = "", false
	for i, value in ipairs(runs) do
		if i % 2 == 1 then
			if value != "" and not prose(value, style, hidden) then return false end
		elseif value == "[" then
			style = runs[i+2]
		elseif value:sub(1,2) == "](" then
			style = ""
		elseif value == "||" then
			hidden = not hidden
		elseif value:match("^[*_~]+$") then
			if style:sub(-#value) == value then style = style:sub(1,-#value-1)
			else style = style .. value end
		elseif not native(value, hidden) then return false end
	end
	return true
end

local fn project(source, translated, original)
	local styles, tokens, index = {}, {}, 1
	local fn prose(value, style, hidden)
		local span = original[index]
		if not span or span.text != value or span.link and style:sub(1,2) != "](" then return false end
		if not hidden then styles[style] = span end
		index += 1
		return true
	end
	local fn native(value, hidden)
		local first = original[index]
		if not first then return false end
		local start = index
		index += 1
		while first.link and original[index]?.link == first.link do index += 1 end
		local ranges = tokens[value] or {next=1}
		ranges[#ranges+1] = {start, index-1, hidden=hidden}
		tokens[value] = ranges
		return true
	end
	if not walk(source, prose, native) or index != #original+1 then return end

	local result, masked = {}, false
	local fn append(value, style, hidden)
		if hidden then
			if not masked then result[#result+1] = {text="▰▰▰"} end
		else
			local span = {}
			local template = styles[style]
			if template then for key, field in pairs(template) do span[key] = field end end
			span.text = value
			result[#result+1] = span
		end
		masked = hidden
		return true
	end
	local fn reuse(value, hidden)
		local ranges = tokens[value]
		local range = ranges and ranges[ranges.next]
		if not range then return false end
		ranges.next += 1
		if hidden or range.hidden then return append(value, "", true) end
		masked = false
		table.move(original, range[1], range[2], #result+1, result)
		return true
	end
	if walk(translated, append, reuse) and #result <= MAX_SPANS then return result end
end

local fn plain(value)
	local result = {}
	for i, chunk in ipairs(text.byte_chunks(value, SPAN_BYTES)) do result[i] = {text=chunk} end
	return result
end

fn spans.render(row, original)
	local view, collapsed = row.view, row.long and not row.expanded
	local value = collapsed and view.short or view.full
	if not view.source then return plain(value) end
	for _, span in ipairs(original) do
		if span.text and #span.text > SPAN_BYTES then return plain(value) end
	end
	local source = runs_of(row.content, view.source)
	local translated = view.translated and runs_of(row.result.text, view.translated, collapsed and view.stop) or {value}
	local rendered = project(source, translated, original)
	if rendered then return rendered end
	-- No raw-token offsets are exposed. Never attach an uncertain link to translated prose.
	local extra = plain("\n" .. value)
	if #original + #extra > MAX_SPANS then return plain(value) end
	local result = table.move(original, 1, #original, 1, {})
	return table.move(extra, 1, #extra, #result+1, result)
end
return spans
