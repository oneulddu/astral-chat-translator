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

local BOLD, ITALIC, UNDERLINE, STRIKE = 1, 2, 4, 8
local markers = {
	["*"]=ITALIC, ["**"]=BOLD, ["***"]=BOLD | ITALIC,
	["_"]=ITALIC, ["__"]=UNDERLINE, ["___"]=UNDERLINE | ITALIC, ["~~"]=STRIKE
}

-- Odd entries are prose, even entries are protected Discord syntax.
local fn walk(runs, prose, native, mask)
	local style, hidden, link = 0, false, nil
	for i, value in ipairs(runs) do
		if i % 2 == 1 then
			if value != "" and not prose(value, style, hidden, link) then return false end
		elseif value == "[" then
			for j=i+2,#runs,2 do
				if runs[j] == "[" then break end
				if runs[j]:sub(1,2) == "](" then link = runs[j]; break end
			end
		elseif value:sub(1,2) == "](" then
			link = nil
		elseif value == "||" then
			hidden = not hidden
			if hidden and mask then mask() end
		elseif markers[value] then
			style = style ~ markers[value]
		elseif not native(value, hidden, style) then return false end
	end
	return true
end

local fn style_key(style, link)
	return link and link .. style or style
end

local fn align(source, original)
	local styles, tokens, index = {}, {}, 1
	local fn prose(value, style, hidden, link)
		local first, offset = original[index], 1
		while offset <= #value do
			local span = original[index]
			if not span or not span.text or span.text == "" or span.link != first.link then return false end
			if span.link and not link then return false end
			if value:sub(offset,offset+#span.text-1) != span.text then return false end
			offset += #span.text
			index += 1
		end
		if not hidden then styles[style_key(style, link)] = first end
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
	return styles, tokens
end

local fn project(translated, original, styles, tokens)
	local result = {}
	local fn mask()
		result[#result+1] = {text="▰▰▰"}
	end
	local fn styled(value, style, template)
		local span = {}
		if template then
			for key, field in pairs(template) do span[key] = field end
		end
		if style & BOLD != 0 then span.bold = true end
		if style & UNDERLINE != 0 then span.underline = true end
		if style & STRIKE != 0 then span.strike = true end
		span.text = value
		result[#result+1] = span
	end
	local fn append(value, style, hidden, link)
		if not hidden then styled(value, style, styles and styles[style_key(style, link)]) end
		return true
	end
	local fn reuse(value, hidden, style)
		if not tokens then
			local ticks = value:match("^`+")
			if ticks and #ticks <= 2 then value = value:sub(#ticks+1,-#ticks-1) end
			return append(value, style, hidden)
		end
		local ranges = tokens[value]
		local range = ranges and ranges[ranges.next]
		if not range then return false end
		ranges.next += 1
		if hidden or range.hidden then return true end
		if style == 0 then
			table.move(original, range[1], range[2], #result+1, result)
		else
			for i=range[1],range[2] do styled(original[i].text, style, original[i]) end
		end
		return true
	end
	if walk(translated, append, reuse, mask) then return result end
end

local fn plain(value)
	local result = {}
	for i, chunk in ipairs(text.byte_chunks(value, SPAN_BYTES)) do result[i] = {text=chunk} end
	return result
end

fn spans.render(row, original)
	local view, collapsed = row.view, row.long and not row.expanded
	local value = collapsed and view.short or view.full
	if not view.translated then return plain(value) end
	local translated = runs_of(row.result.text, view.translated, collapsed and view.stop)
	local styles, tokens = align(runs_of(row.content, view.source), original)
	if styles then
		local rendered = project(translated, original, styles, tokens)
		if rendered and #rendered <= MAX_SPANS then
			local valid = true
			for _, span in ipairs(rendered) do
				if span.text and #span.text > SPAN_BYTES then valid = false; break end
			end
			if valid then return rendered end
		end
	end
	-- No raw-token offsets are exposed. Never attach an uncertain link to translated prose.
	local result = project(translated)
	if #result <= MAX_SPANS then return result end
	local chunks = {}
	for i, span in ipairs(result) do chunks[i] = span.text end
	return plain(table.concat(chunks))
end
return spans
