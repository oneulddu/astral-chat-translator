local sheet = {}
local style = astral.ButtonStyle
fn sheet.card(items, accent)
	return {type="column", items=items, spacing=8, padding=12, radius=12,
		background=accent and 0x145865F2 or 0x10808090, border=accent and 0x505865F2 or 0x26808090, border_width=1}
end
fn sheet.row(title, value, action, selected, stacked)
	local items = {{type="text", text=title, grow=not stacked, size=15, bold=selected,
		color=selected and "link" or "primary"}}
	if value then
		items[#items+1] = {type="text", text=value, size=13, color=selected and "link" or "muted", align=stacked and "start" or "end"}
	elseif action then
		items[#items+1] = {type="icon", name="chevron_right", size=16, color="muted"}
	end
	return {type=stacked and "column" or "row", items=items, spacing=stacked and 4 or 8, padding=action and 9 or 0, action=action,
		label=action and (value and title .. " · " .. value or title) or nil,
		background=selected and 0x185865F2 or nil, radius=8}
end
fn sheet.button(title, action, kind)
	return {label=title, action=action, style=kind or style.Secondary}
end
fn sheet.buttons(entries)
	return {type="buttons", direction="row", buttons=entries}
end
return sheet
