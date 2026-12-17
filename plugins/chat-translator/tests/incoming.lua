local host = require("tests.support.host")
local dispatch = astral.DispatchType
host.settings.incoming = true
host.settings.show_original = true
host.settings.show_failure_reasons = true
host.start()
local node = {channel_id="1",message_id="2"}
host.inserts["search.entry"].build(node)
local card = host.inserts["message.content:"]
local fn card_text(size)
	local chunks = {}
	host.walk(card.build(node),fn(item)
		if item.type == "text" and not item.action and item.size == size then chunks[#chunks+1] = item.text end
	end)
	return table.concat(chunks)
end
local fn message(id,content,author)
	return {id=id,channel_id="1",content=content,author=author or {id="55"}}
end
host.gateway(dispatch.MessageCreate,message("2","hello"))
host.google("안녕")
assert(host.displayed["2"].text == "안녕")
local meta = card.build(node).children[1]
assert(meta.row and meta.children[1].icon == "res://ic_mana_language")
local footer = meta.children[2]
assert(footer.text == "English → Korean" and footer.size == 12 and footer.color == 0xFF949BA4)
assert(card.build(node).children[3].text == "hello")
host.action("Copy translation",node)
assert(host.copied == "안녕")
for _ = 1,3 do
	host.action("Hide translation",node)
	assert(not host.displayed["2"] and card.build(node).action == "flip")
	host.action("Show translation",node)
	assert(host.displayed["2"].text == "안녕")
end
host.gateway(dispatch.MessageUpdate,{id="2",channel_id="1",content="edit"})
assert(not host.displayed["2"])
host.advance(100)
host.gateway(dispatch.MessageUpdate,{id="2",channel_id="1",content="edited"})
host.advance(349)
assert(#host.requests == 1)
host.advance(1)
assert(host.requests[2].options.url:find("q=edited",1,true))
local mixed = "a"..("가"):rep(2667).."🦋"
host.google(mixed)
assert(not host.displayed["2"])
assert(card_text(16) == "a"..("가"):rep(479).."…")
local collapsed = card.build(node).children[1].children
assert(collapsed[#collapsed].text == "Expand")
card.press(node,"expand")
assert(card_text(16) == mixed)
host.gateway(dispatch.MessageDelete,{id="2"})
assert(not card.build(node))
astral.settings.set("display","dual")
host.hooks.GET.response({path="/api/v9/channels/1/messages"},{body=astral.json.encode({message("3","history")})})
host.google("기록")
node.message_id = "3"
assert(not host.displayed["3"] and card_text(16) == "기록")
node.message_id = "31"
host.gateway(dispatch.MessageCreate,message("31","two languages"))
host.google("a"..("가"):rep(510))
card.press(node,"expand")
assert(card_text(16) == "a"..("가"):rep(510))
node.message_id = "36"
host.gateway(dispatch.MessageCreate,message("36","oversized grapheme"))
local cluster = "e"..("\u{301}"):rep(320)
host.google(cluster.."end")
assert(card_text(16) == "�end")
host.action("Copy translation",node)
assert(host.copied == cluster.."end")
astral.settings.set("display","compact")
host.emit(astral.Event.MessagesAhead,{channel_id="1",messages={message("4","ahead")}})
host.google("다음")
assert(host.displayed["4"] and not card.build({channel_id="1",message_id="4"}))
host.gateway(dispatch.MessageDeleteBulk,{ids={"3","4"}})
assert(not host.displayed["4"])
host.gateway(dispatch.MessageCreate,message("5","bot",{id="6",bot=true}))
host.gateway(dispatch.MessageCreate,message("6","self",{id="111"}))
node.message_id = "5"
assert(card.build(node).text == "Bot message")
node.message_id = "6"
assert(card.build(node).text == "My message")
host.action("Translate",node)
host.google("내 메시지")
assert(host.displayed["6"])
astral.settings.set("replace_message_content",false)
assert(not host.displayed["6"])
astral.settings.set("confidence",0.8)
host.gateway(dispatch.MessageCreate,message("7","low"))
host.google("희박","en",0.2)
node.message_id = "7"
assert(card.build(node).text == "Low confidence")
host.gateway(dispatch.MessageCreate,message("8","erase"))
host.gateway(dispatch.MessageDelete,{id="8"})
assert(host.cancelled[#host.requests])

astral.settings.set("replace_message_content",true)
astral.settings.set("display","toggle")
node.message_id = "9"
local before = #host.requests
local newest = message("9","updated")
newest.edited_timestamp = "2026-11-01T01:00:00.123456+00:00"
host.gateway(dispatch.MessageUpdate,newest)
local stale = message("9","outdated")
stale.edited_timestamp = "2026-11-01T01:00:00.123Z"
host.hooks.GET.response({path="/api/v9/channels/1/messages"},{body=astral.json.encode({stale})})
host.gateway(dispatch.MessageUpdate,stale)
host.advance(350)
assert(#host.requests == before+1 and host.requests[#host.requests].options.url:find("&q=updated",1,true))
host.google("최신")
assert(not host.displayed["9"] and card.build(node).text == "Show translation")
host.action("Show translation",node)
assert(host.displayed["9"].text == "최신")
host.action("Hide translation",node)
assert(not host.displayed["9"] and #host.requests == before+1)
host.action("Translator options…",node)
host.choose("Retranslate")
host.google("수동")
assert(host.displayed["9"].text == "수동")
node.message_id = "35"
local paged = (("가"):rep(211).."👍🏽"..("가"):rep(209).."👩‍💻"):rep(31)
host.gateway(dispatch.MessageCreate,message("35","long translation"))
host.google(paged)
host.action("Show translation",node)
card.press(node,"expand")
local collected = {}
for page=1,3 do
	local tree = card.build(node)
	assert(tree.type == "view" and tree.background == "surface")
	local actions, has_footer = {}, false
	host.walk(tree,fn(child)
		if child.size == 16 and not child.action then
			assert(child.text:gsub("👍🏽",""):gsub("👩‍💻",""):gsub("가","") == "")
			collected[#collected+1] = child.text
		elseif child.action then
			actions[child.action] = child.text
		elseif child.text == "English → Korean" then has_footer = true end
	end)
	assert(has_footer and actions.expand == "Collapse" and actions.flip == "Hide translation")
	if page > 1 then assert(actions["page-"..(page-1)]) end
	if page < 3 then
		local next_action = "page-"..(page+1)
		assert(actions[next_action])
		card.press(node,next_action)
	end
end
assert(table.concat(collected) == paged)
card.press(node,"page-2")
local back_actions = {}
host.walk(card.build(node),fn(child)
	if child.action then back_actions[child.action] = child.text end
end)
assert(back_actions["page-1"] and back_actions["page-3"])
card.press(node,"expand")
assert(card_text(16):sub(-3) == "…")
card.press(node,"flip")
assert(card.build(node).text == "Show translation")
local start = #host.requests
local history = {message("10","first"),message("11","second"),message("12","third")}
host.hooks.GET.response({path="/api/v9/channels/1/messages"},{body=astral.json.encode(history)})
card.build({channel_id="1",message_id="12"})
host.advance(0)
assert(#host.requests == start+3)
for i, value in ipairs({"first","second","third"}) do
	assert(host.requests[start+i].options.url:find("&q=" .. value,1,true), "history order: " .. value)
end
astral.settings.set("display","translated")
node.message_id = "32"
local original = "ab"..("한글"):rep(180).."🦋"
host.gateway(dispatch.MessageCreate,message("32",original))
host.google("translated")
assert(card_text(14) == original)
astral.settings.set("show_original",false)
node.message_id = "13"
host.gateway(dispatch.MessageCreate,message("13","<@1> **hello** <#2> <:yay:3> [site](https://example.com) <@&4>"))
local fn token(n) return "\u{E000}" .. n .. "\u{E001}" end
host.google(token(3).." "..token(0).." "..token(1).."안녕"..token(2).." "..token(4).." "..token(5).."사이트"..token(6).." "..token(7))
local native = {{text="@Alice",link="0",bg=123},{text=" "},{text="hello",bold=true},{text=" "},
	{text="#chat",link="4"},{text=" "},{link="6",_raw="image",_raw_count=1},{text=" "},
	{text="site",link="8",underline=true},{text=" "},{text="@admin",link="10"}}
local rich = host.transform(native,{message_id="13"})
assert(rich[1].text == "#chat" and rich[1].link == "4" and rich[3].text == "@Alice" and rich[3].bg == 123)
assert(rich[5].text == "안녕" and rich[5].bold and rich[7]._raw == "image" and rich[7]._raw_count == 1)
assert(rich[9].text == "사이트" and rich[9].link == "8" and rich[9].underline and rich[11].text == "@admin")
local bar = card.build(node)
assert(bar.row and bar.children[2].text == "English → Korean")
assert(bar.children[3].text == "Original" and bar.children[3].action == "flip")
card.press(node,bar.children[3].action)
local restore = card.build(node)
assert(not host.transform(native,node) and restore.text == "Show translation")
card.press(node,restore.action)
assert(host.transform(native,node)[5].text == "안녕")
host.action("Hide translation",node)
assert(not host.transform(native,{message_id="13"}) and native[3].text == "hello")
host.action("Show translation",node)
assert(host.transform(native,{message_id="13"})[5].bold)
local unmatched = host.transform({{text="part one",link="0"}},{message_id="13"})
assert(unmatched[1].text == "part one" and not unmatched[2].link and unmatched[2].text:find("안녕"))
for count=511,512 do
	local input = {}
	for i=1,count do input[i] = {text="x"} end
	local output = host.transform(input,node)
	assert(#input == count and #output <= 512 and output[#output].text:find("안녕"))
	for _, span in ipairs(input) do assert(span.text == "x") end
end
node.message_id = "33"
host.gateway(dispatch.MessageCreate,message("33","Look ||`secret`<@9>||"))
host.google("봐 "..token(1)..token(0)..token(3)..token(2))
assert(not host.transform({{text="Look "},{text="secret"},{text="@User"}},node))
node.message_id = "34"
host.gateway(dispatch.MessageCreate,message("34","masked expansion"))
host.google(("||a||"):rep(60).."a"..("나"):rep(2566))
card.press(node,"expand")
local expanded = host.transform({{text="masked expansion"}},node)
local chunks = {}
for i, span in ipairs(expanded) do
	assert(#span.text <= 8192 and utf8.len(span.text))
	chunks[i] = span.text
end
assert(table.concat(chunks) == ("▰▰▰"):rep(60).."a"..("나"):rep(2566))
node.message_id = "15"
host.gateway(dispatch.MessageCreate,message("15","<@1> long"))
host.google(token(0).." "..("가"):rep(500))
local long = {{text="@Alice",link="0"},{text=" long"}}
local preview = host.transform(long,{message_id="15"})
assert(preview[1].link == "0" and preview[2].text == " "..("가"):rep(475).."…")
card.press(node,"expand")
assert(host.transform(long,{message_id="15"})[2].text == " "..("가"):rep(500))
astral.settings.set("simple_mode",true)
node.message_id = "14"
host.gateway(dispatch.MessageCreate,message("14","hello again"))
host.google("다시 안녕")
assert(host.displayed["14"].text == "다시 안녕" and not card.build(node))
host.action("Hide translation",node)
card.press(node,card.build(node).action)
assert(host.displayed["14"].text == "다시 안녕" and not card.build(node))
print("incoming ok")
