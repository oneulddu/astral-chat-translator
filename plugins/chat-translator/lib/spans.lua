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

local BOLD, UNDERLINE, STRIKE = text.BOLD, text.UNDERLINE, text.STRIKE
local markers = text.markers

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

local fn shared_color(original, first, last)
	local color
	for i=first,last do
		local span = original[i]
		if not span._raw then
			if not span.color or color and span.color != color then return nil end
			color = span.color
		end
	end
	return color
end

local fn collect(steps, original, first)
	local styles, tokens, index = {}, {}, first
	for _, step in ipairs(steps) do
		if step.style then
			if not step.hidden then styles[style_key(step.style, step.link)] = original[index] end
		else
			local ranges = tokens[step.value] or {next=1}
			ranges[#ranges+1] = {index, step.after-1, hidden=step.hidden}
			tokens[step.value] = ranges
		end
		index = step.after
	end
	return styles, tokens, first, index-1
end

-- Reserve the rest of the transform budget for layout, collection and projection.
local MAX_STEP_CHECKS <const> = 2 * MAX_SPANS

local fn align(source, original)
	local count = #original
	if count == 0 or count > MAX_SPANS then return end
	local chunks, prefix, starting, limit, prev_jump = {}, {}, {}, {}, {}
	local bytes, prev_link = 0, nil
	for i=1,count do
		local span = original[i]
		local value, link = span.text or "", span.link
		chunks[i] = value
		prev_jump[i] = link and link == prev_link and prev_jump[i-1] or i-1
		if value == "" then
			limit[i] = i+1
		else
			starting[bytes] = i
			limit[i] = link == prev_link and limit[i-1] or i
			bytes += #value
		end
		prefix[i], prev_link = bytes, link
	end
	prev_jump[count+1] = count
	local body = table.concat(chunks)
	local steps, minimum_bytes = {}, 0
	local fn prose(value, style, hidden, link)
		minimum_bytes += #value
		if minimum_bytes > bytes or not body:find(value, 1, true) then return false end
		steps[#steps+1] = {value=value, style=style, hidden=hidden, link=link}
		return true
	end
	local fn native(value, hidden)
		steps[#steps+1] = {value=value, hidden=hidden}
		return true
	end
	if not walk(source, prose, native) or #steps == 0 then return end
	-- Earlier revisions can contain the same text as the current message.
	local checks = MAX_STEP_CHECKS
	for finish=count,#steps,-1 do
		if prefix[finish] < minimum_bytes then break end
		if prev_jump[finish+1] != finish then continue end
		local index = finish
		for j=#steps,1,-1 do
			if checks == 0 then return end
			checks -= 1
			local step = steps[j]
			step.after = index+1
			if step.style then
				local offset = prefix[index]-#step.value
				local first = starting[offset]
				if not first or first < limit[index] or original[index].link and not step.link then break end
				if body:find(step.value, offset+1, true) != offset+1 then break end
				index = first-1
			else
				if prev_jump[index+1] != index then break end
				index = prev_jump[index]
			end
			if index < j-1 then break end
			if j == 1 and prev_jump[index+1] == index then return collect(steps, original, index+1) end
		end
	end
end

local fn project(translated, original, styles, tokens, first, last)
	local result = {}
	local color
	if original then
		table.move(original, 1, first-1, 1, result)
		color = shared_color(original, first, last)
	end
	local fn mask()
		result[#result+1] = {text="▰▰▰", color=color}
	end
	local fn styled(value, style, template)
		local span = {color=color}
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
	if not walk(translated, append, reuse, mask) then return end
	if original then table.move(original, last+1, #original, #result+1, result) end
	return result
end

local fn fits(result)
	if #result > MAX_SPANS then return false end
	for _, span in ipairs(result) do
		if span.text and #span.text > SPAN_BYTES then return false end
	end
	return true
end

local fn plain(value)
	local result = {}
	for i, chunk in ipairs(text.byte_chunks(value, SPAN_BYTES)) do result[i] = {text=chunk} end
	return result
end

fn spans.render(row, original)
	local view, collapsed = row.view, row.long and not row.expanded
	local value = collapsed and view.short or view.full
	local translated = view.translated and runs_of(row.result.text, view.translated, collapsed and view.stop) or {value}
	local styles, tokens, first, last = align(runs_of(row.content, view.source), original)
	if styles then
		local rendered = project(translated, original, styles, tokens, first, last)
		if rendered and fits(rendered) then return rendered end
	end
	-- No raw-token offsets are exposed. Never attach an uncertain link to translated prose.
	local result = project(translated)
	if fits(result) then return result end
	local chunks = {}
	for i, span in ipairs(result) do chunks[i] = span.text end
	return plain(table.concat(chunks))
end
return spans
