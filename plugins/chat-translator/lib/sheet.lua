local i18n = require("lib.i18n")
local label = i18n.label
local sheet = {ACCENT = 0x5865F2, DANGER = 0xED4245}
local style = astral.ButtonStyle
local fn chevron()
	return {type="icon", name="chevron_right", size=16, color="muted"}
end
fn sheet.card(items, rgb)
	return {type="column", items=items, spacing=8, padding=12, radius=12,
		background=rgb and 0x14000000 | rgb or 0x10808090, border=rgb and 0x50000000 | rgb or 0x26808090, border_width=1}
end
-- look.selected and look.active are nil for rows that are neither a choice nor a switch.
fn sheet.row(title, value, action, look)
	local selected, stacked = look?.selected, look?.stacked
	local command = action and not look?.opens and selected == nil and look?.active == nil
	local items = {{type="text", text=title, grow=not stacked, size=15, bold=selected,
		color=(selected or command) and "link" or "primary"}}
	if value then
		items[#items+1] = {type="text", text=value, size=13, color=(selected or look?.active) and "link" or "muted", align=stacked and "start" or "end"}
	end
	if look?.opens and not stacked then items[#items+1] = chevron() end
	return {type=stacked and "column" or "row", items=items, spacing=stacked and 4 or 8, padding=look and 9 or 0, action=action,
		label=action and (value and title .. " · " .. value or title) or nil,
		background=selected and 0x185865F2 or look?.filled and 0x18808090 or nil, radius=8}
end
fn sheet.entry(title, detail, verb, action)
	return {type="row", spacing=8, padding=9, radius=8, action=action, label=title .. " · " .. detail .. " · " .. verb, items={
		{type="column", grow=true, spacing=2, items={{type="text", text=title, size=15}, {type="text", text=detail, size=12, color="muted"}}},
		{type="text", text=verb, size=13, color="link", align="end"}
	}}
end
fn sheet.banner(title, verb, action)
	local node = sheet.card({{type="text", text=title, size=14, bold=true, color="danger"},
		{type="text", text=verb, size=14, color="link"}}, sheet.DANGER)
	node.action, node.label = action, title .. " · " .. verb
	return node
end
fn sheet.button(title, action, kind, disabled)
	return {label=title, action=action, style=kind or style.Secondary, disabled=disabled}
end
fn sheet.buttons(entries)
	return {type="buttons", direction="row", buttons=entries}
end
fn sheet.paging(page, pages)
	return {{type="text", text=page .. " / " .. pages, size=12, color="muted", align="center"},
		sheet.buttons({sheet.button(label("previous"), "previous", nil, page == 1), sheet.button(label("next_page"), "next", nil, page == pages)})}
end
return sheet
