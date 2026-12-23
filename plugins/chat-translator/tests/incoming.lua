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
do
	local history = {text="hello",strike=true,color=12}
	local marker = {text="rev\n",scale=0.8}
	local body = {text="hello",color=34}
	local attachment = {_raw="file"}
	local tail = {text="end",color=56}
	local decorated = {history,marker,body,attachment,tail}
	local output = host.transform(decorated,node)
	assert(#output == 5 and output[1] == history and output[2] == marker and output[4] == attachment and output[5] == tail)
	assert(output[3].text == "안녕" and output[3].color == 34 and not output[3].strike)
	assert(history.text == "hello" and history.strike and body.text == "hello" and body.color == 34)
	host.messages["2"] = message("2","hello")
	host.gateway(dispatch.MessageDelete,{id="2"})
	host.advance(300)
	assert(host.displayed["2"].text == "안녕" and #host.requests == 1)
	host.messages["2"] = nil
end
local meta = card.build(node).children[1]
assert(meta.row and meta.children[1].icon == "res://ic_mana_language")
local footer = meta.children[2]
assert(footer.text == "English → Korean" and footer.size == 12 and footer.color == 0xFFB5BAC1)
assert(card.build(node).children[3].text == "hello")
assert(host.find(card.build(node),"action","flip").text == "Hide translation")
assert(host.find(card.build(node),"text","Original").action == nil)
host.action("Copy translation",node)
assert(host.copied == "안녕")
for _ = 1,3 do
	host.action("Hide translation",node)
	assert(not host.displayed["2"] and host.find(card.build(node),"action","flip").text == "Show translation")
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
host.google("**"..mixed.."**")
assert(not host.displayed["2"])
assert(card_text(16) == "a"..("가"):rep(479).."…")
local collapsed = card.build(node).children[1].children
assert(collapsed[#collapsed].text == "Expand")
card.press(node,"expand")
assert(card_text(16) == mixed)
host.gateway(dispatch.MessageDelete,{id="2"})
assert(card.build(node))
host.advance(300)
assert(not card.build(node))
astral.settings.set("display","dual")
host.hooks.GET.response({path="/api/v9/channels/1/messages"},{body=astral.json.encode({message("3","history")})})
node.message_id = "3"
card.build(node)
host.advance(0)
host.google("**기록**")
assert(not host.displayed["3"] and card_text(16) == "기록")
host.action("Copy translation",node)
assert(host.copied == "**기록**")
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
card.build({channel_id="1",message_id="4"})
host.advance(0)
host.google("다음")
assert(host.displayed["4"] and not card.build({channel_id="1",message_id="4"}))
host.messages["4"] = message("4","ahead")
host.gateway(dispatch.MessageCreate,message("401","removed"))
host.google("삭제")
host.gateway(dispatch.MessageDeleteBulk,{channel_id="1",ids={"3","4","401"}})
host.advance(300)
assert(host.displayed["4"].text == "다음" and not host.displayed["401"])
host.messages["4"] = nil
host.gateway(dispatch.MessageDeleteBulk,{ids={"4"}})
host.advance(300)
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
node.message_id = "70"
host.gateway(dispatch.MessageCreate,message("70","plain card"))
host.google("# 제목\n`foo_bar` ||비밀||")
assert(card_text(13) == "제목\nfoo_bar ▰▰▰")
host.gateway(dispatch.MessageCreate,message("8","erase"))
host.gateway(dispatch.MessageDelete,{id="8"})
assert(not host.cancelled[#host.requests])
host.advance(300)
assert(host.cancelled[#host.requests])
do
	local count = #host.requests
	host.emit(astral.Event.MessagesAhead,{channel_id="1",messages={message("8","late")}})
	assert(not card.build({channel_id="1",message_id="8"}))
	host.advance(0)
	assert(#host.requests == count)
end

astral.settings.set("replace_message_content",true)
astral.settings.set("display","toggle")
node.message_id = "9"
local before = #host.requests
local newest = message("9","updated")
host.gateway(dispatch.MessageDelete,{id="9",channel_id="1"})
newest.edited_timestamp = "2026-11-01T01:00:00.123456+00:00"
host.gateway(dispatch.MessageUpdate,newest)
local stale = message("9","outdated")
stale.edited_timestamp = "2026-11-01T01:00:00.123Z"
host.hooks.GET.response({path="/api/v9/channels/1/messages"},{body=astral.json.encode({stale})})
host.gateway(dispatch.MessageUpdate,stale)
host.advance(350)
assert(#host.requests == before+1 and host.requests[#host.requests].options.url:find("&q=updated",1,true))
host.google("최신")
local hidden = card.build(node)
assert(not host.displayed["9"] and hidden.row and hidden.children[1].icon == "res://ic_mana_language")
assert(hidden.children[2].text == "Show translation" and hidden.children[2].action == "flip")
host.action("Show translation",node)
assert(host.displayed["9"].text == "최신")
host.action("Hide translation",node)
assert(not host.displayed["9"] and #host.requests == before+1)
host.action("Translator options",node)
assert(host.sheet.spec.title == "Translator options")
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
			if child.text == "←" then assert(child.label == "Previous") end
			if child.text == "→" then assert(child.label == "Next") end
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
assert(host.find(card.build(node),"text","Show translation"))
local start = #host.requests
for _, base in ipairs({100,200}) do
	local history = {}
	for i=1,100 do history[i] = message(tostring(base+i),"history"..(base+i)) end
	if base == 100 then
		host.hooks.GET.response({path="/api/v9/channels/1/messages"},{body=astral.json.encode(history)})
	else
		host.emit(astral.Event.MessagesAhead,{channel_id="1",messages=history})
	end
	host.advance(0)
	assert(#host.requests == start)
	host.gateway(dispatch.MessageDelete,{id=tostring(base+50)})
	card.build({channel_id="1",message_id=tostring(base+50)})
	for _index, offset in ipairs({84,1,100}) do
		node.message_id = tostring(base+offset)
		card.build(node)
		card.build(node)
		host.advance(0)
		start += 1
		assert(#host.requests == start and host.requests[start].options.url:find("&q=history"..node.message_id,1,true))
		host.google("기록"..node.message_id)
		assert(host.find(card.build(node),"text","Show translation"))
	end
end
local visible = {
	message("999999999999999999","older"),
	message("1000000000000000000","middle"),
	message("1000000000000000001","latest"),
	message("local","draft"),
	message("1000000000000000002","deleted"),
}
host.emit(astral.Event.MessagesAhead,{channel_id="1",messages=visible})
for _, item in ipairs(visible) do
	card.build({channel_id="1",message_id=item.id})
end
host.gateway(dispatch.MessageDelete,{id=visible[5].id})
assert(#host.requests == start)
require("lib.queue").after(0,fn() assert(#host.requests == start+1) end)
host.advance(0)
assert(#host.requests == start+4)
for i, content in ipairs({"latest","middle","older","draft"}) do
	assert(host.requests[start+i].options.url:find("&q="..content,1,true))
end
astral.settings.set("display","dual")
host.emit(astral.Event.MessagesAhead,{channel_id="1",messages={message("601","discard")}})
card.build({channel_id="1",message_id="601"})
host.gateway(dispatch.MessageDelete,{id="601"})
for _, timer in pairs(host.timers) do assert(timer.at > host.now) end
host.emit(astral.Event.MessagesAhead,{channel_id="1",messages={message("602","reset")}})
card.build({channel_id="1",message_id="602"})
astral.settings.set("display","translated")
for _, timer in pairs(host.timers) do assert(timer.at > host.now) end
host.advance(0)
assert(#host.requests == start+4)
node.message_id = "32"
local original = "ab"..("한글"):rep(180).."🦋"
host.gateway(dispatch.MessageCreate,message("32",original))
host.google("translated")
assert(card_text(14) == original)
node.message_id = "320"
host.gateway(dispatch.MessageCreate,message("320","**hello** ||secret||"))
host.google("\u{E000}0\u{E001}안녕\u{E000}1\u{E001} \u{E000}2\u{E001}비밀\u{E000}3\u{E001}")
assert(card_text(14) == "hello ▰▰▰")
astral.settings.set("show_original",false)
local fn token(n) return "\u{E000}" .. n .. "\u{E001}" end
do
	local url = "https://example.com/docs/audio-speech"
	node.message_id = "510"
	host.gateway(dispatch.MessageCreate,message("510","@everyone\nUpdate:\n- temperature, top_p, top_k\n- response_format: wav\nDetails: "..url))
	host.google(token(0).."\n업데이트:\n- temperature, top_p, top_k\n- response_format: wav\n세부 사항: "..token(1))
	local intro = {{text="@everyone",link="0"},{text="\n"},{text="Update:"}}
	assert(not host.transform(intro,node))
	assert(card_text(16) == "@everyone\n업데이트:\n- temperature, top_p, top_k\n- response_format: wav\n세부 사항: "..url)
	card.press(node,"flip")
	assert(card.build(node).children[2].action == "flip" and card_text(16) == "")
	node.message_id = "511"
	host.gateway(dispatch.MessageCreate,message("511","> **quote**\nDetails"))
	host.google(token(0)..token(1).."인용"..token(2).."\n세부 사항")
	assert(not host.transform({{text="quote",bold=true}},node) and card_text(16) == "인용\n세부 사항")
end
node.message_id = "13"
host.gateway(dispatch.MessageCreate,message("13","<@1> **hello** <#2> <:yay:3> [site](https://example.com) <@&4>"))
host.google(token(3).." "..token(0).." "..token(1).."안녕"..token(2).." "..token(4).." "..token(5).."사이트"..token(6).." "..token(7))
local native = {{text="@Alice",link="0",bg=123},{text=" "},{text="hello",bold=true},{text=" "},
	{text="#chat",link="4"},{text=" "},{link="6",_raw="image",_raw_count=1},{text=" "},
	{text="site",link="8",underline=true},{text=" "},{text="@admin",link="10"}}
local rich = host.transform(native,{message_id="13"})
assert(rich[1].text == "#chat" and rich[1].link == "4" and rich[3].text == "@Alice" and rich[3].bg == 123)
assert(rich[5].text == "안녕" and rich[5].bold and rich[7]._raw == "image" and rich[7]._raw_count == 1)
assert(rich[9].text == "사이트" and rich[9].link == "8" and rich[9].underline and rich[11].text == "@admin")
do
	local decorated = {{text="previous",strike=true}}
	table.move(native,1,#native,2,decorated)
	decorated[13] = {text="status"}
	local output = host.transform(decorated,node)
	assert(output[1] == decorated[1] and output[13] == decorated[13])
	assert(output[2] == native[5] and output[4] == native[1] and output[8] == native[7])
	assert(output[10].text == "사이트" and output[10].link == "8" and native[9].text == "site")
end
local bar = card.build(node)
assert(bar.row and bar.children[2].text == "English → Korean")
assert(bar.children[3].text == "Original" and bar.children[3].action == "flip")
card.press(node,bar.children[3].action)
local restore = host.find(card.build(node),"action","flip")
assert(not host.transform(native,node) and restore.text == "Show translation")
card.press(node,restore.action)
assert(host.transform(native,node)[5].text == "안녕")
host.action("Hide translation",node)
assert(not host.transform(native,{message_id="13"}) and native[3].text == "hello")
host.action("Show translation",node)
assert(host.transform(native,{message_id="13"})[5].bold)
local unmatched = host.transform({{text="part one",link="0"}},{message_id="13"})
assert(unmatched[1].text == "<#2>" and unmatched[5].text == "안녕" and unmatched[5].bold)
for _, span in ipairs(unmatched) do assert(not span.link) end
for count=511,512 do
	local input = {}
	for i=1,count do input[i] = {text="x"} end
	local output = host.transform(input,node)
	assert(#input == count and #output <= 512 and output[5].text == "안녕")
	for _, span in ipairs(input) do assert(span.text == "x") end
end
host.gateway(dispatch.MessageCreate,message("37","Hello **world**! 😊"))
host.google("안녕하세요 "..token(0).."world"..token(1).."! 😊")
local split = {{text="Hello "},{text="world",bold=true},{text="! "},{text="😊"}}
local greeting = host.transform(split,{message_id="37"})
assert(#greeting == 3 and greeting[1].text == "안녕하세요 " and greeting[2].bold
	and greeting[2].text == "world" and greeting[3].text == "! 😊")
assert(split[1].text == "Hello " and split[3].text == "! ")
host.gateway(dispatch.MessageCreate,message("38","**bold** *italic* ~~strike~~ __underline__"))
host.google(token(0).."굵게"..token(1).." "..token(2).."기울임"..token(3).." "..token(4).."취소"..token(5).." "..token(6).."밑줄"..token(7))
local styled = host.transform({{text="bold italic strike underline"}},{message_id="38"})
assert(#styled == 7 and styled[1].bold and styled[1].text == "굵게" and styled[3].text == "기울임"
	and styled[5].strike and styled[7].underline and styled[7].text == "밑줄")
local italic = host.transform({{text="bold"},{text=" "},{text="italic",font="Italic",_raw="native",_raw_count=1},
	{text=" "},{text="strike"},{text=" "},{text="underline"}},{message_id="38"})
assert(italic[3].text == "기울임" and italic[3].font == "Italic" and italic[3]._raw == "native" and italic[3]._raw_count == 1)
host.gateway(dispatch.MessageCreate,message("40","**before [site](https://example.com) after** normal"))
host.google(token(0).."앞 "..token(1).."사이트"..token(2).." 뒤"..token(3).." 보통")
local linked = host.transform({{text="before ",bold=true},{text="site",link="1",bold=true},
	{text=" after",bold=true},{text=" normal"}},{message_id="40"})
assert(linked[1].bold and linked[2].bold and linked[2].link == "1" and linked[3].bold
	and linked[3].text == " 뒤" and not linked[3].link and not linked[4].bold and not linked[4].link)
host.gateway(dispatch.MessageCreate,message("41","**bold *both*** ***combined*** __under ~~strike~~ end__ normal"))
host.google(token(0).."굵게 "..token(1).."둘"..token(2).." "..token(3).."조합"..token(4).." "..token(5).."밑줄 "..token(6).."취소"..token(7).." 끝"..token(8).." 보통")
local nested = host.transform({{text="merged"}},{message_id="41"})
assert(nested[1].bold and nested[2].bold and not nested[3].bold and nested[4].bold and not nested[5].bold)
assert(nested[6].underline and nested[7].underline and nested[7].strike and nested[8].underline
	and not nested[8].strike and not nested[9].underline)
host.gateway(dispatch.MessageCreate,message("42","Hello `code` **world**"))
host.google("안녕 "..token(0).." "..token(1).."세계"..token(2))
local code = host.transform({{text="merged",link="0"}},{message_id="42"})
assert(#code == 4 and code[2].text == "code" and not code[2].link and code[4].bold and code[4].text == "세계")
host.gateway(dispatch.MessageCreate,message("39","Hi 😊 <@1> **friend**"))
host.google("안녕 😊 "..token(0).." "..token(1).."친구"..token(2))
local mention = host.transform({{text="Hi "},{text="😊"},{text=" "},{text="@Alice",link="3"},{text=" "},{text="friend",bold=true}},{message_id="39"})
assert(mention[1].text == "안녕 😊 " and mention[2].link == "3" and mention[4].bold and mention[4].text == "친구")
node.message_id = "43"
host.gateway(dispatch.MessageCreate,message("43","Look ||`secret`||"))
host.google("봐 `"..token(0)..token(1)..token(2).."`")
assert(not host.transform({{text="merged"}},node) and card.build(node).text == "Formatting was changed")
node.message_id = "47"
host.gateway(dispatch.MessageCreate,message("47","Look ||secret||"))
host.google("봐 `"..token(0).."비밀"..token(1).."`")
assert(not host.transform({{text="merged"}},node) and card.build(node).text == "Formatting was changed")
local fn url_case(id, content, flag, intro, suffix)
	local url = "https://example.com"
	local tail = (suffix or "") .. " 보통"
	local src_tail = (suffix or "") .. " normal"
	host.gateway(dispatch.MessageCreate,message(id,content))
	host.google(token(0)..(intro and "봐 " or "")..token(1)..token(2)..tail)
	local url_spans = {{text=url,link="1"},{text=src_tail}}
	if intro then table.insert(url_spans,1,{text="see "}) end
	local at = intro and 2 or 1
	for _, aligned in ipairs({true,false}) do
		local result = host.transform(aligned and url_spans or {{text="merged",link="2"}},{message_id=id})
		if intro then assert(result[1].text == "봐 " and result[1].bold) end
		assert(#result == at+1 and result[at].text == url and result[at][flag])
		assert(result[at].link == (aligned and "1" or nil))
		assert(result[at+1].text == tail and not result[at+1][flag] and not result[at+1].link)
	end
	assert(not url_spans[at][flag])
end
url_case("44","**see https://example.com** normal","bold",true)
url_case("48","**see https://example.com**. normal","bold",true,".")
url_case("45","~~https://example.com~~ normal","strike")
url_case("46","__https://example.com__ normal","underline")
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
assert(card.build(node).text == "Show translation")
card.press(node,card.build(node).action)
assert(host.displayed["14"].text == "다시 안녕" and not card.build(node))
astral.settings.set("simple_mode",false)
astral.settings.set("show_original",true)
astral.settings.set("collapse_at",20)
for _, mode in ipairs({"dual","translated"}) do
	astral.settings.set("display",mode)
	node.message_id = mode
	local intro = mode == "dual" and "Intro" or "Start"
	local ending = " after the hidden text"
	host.gateway(dispatch.MessageCreate,message(mode,intro.."\n```js\nx\n``` ||secret||"..ending))
	host.action("Translate",node)
	host.google("Title\n"..token(0).." "..token(1).."secret"..token(2)..ending)
	assert(not host.transform({{text=intro}},node))
	assert(card_text(16) == "Title\nx ▰▰▰ after th…")
	card.press(node,"expand")
	assert(card_text(16) == "Title\nx ▰▰▰"..ending)
	host.action("Copy translation",node)
	assert(host.copied == "Title\n```js\nx\n``` ||secret||"..ending)
end
node.message_id = "512"
host.gateway(dispatch.MessageCreate,message("512","Update:\n```x```\nDetails"))
host.google("소식:\n"..token(0).."\n세부 사항")
assert(not host.transform({{text="Update:"}},node) and card_text(16) == "소식:\nx\n세부 사항")
node.message_id = "513"
host.gateway(dispatch.MessageCreate,message("513","Start `x` ||secret|| after the hidden text"))
host.google("Title "..token(0).." "..token(1).."secret"..token(2).." after the hidden text")
assert(host.displayed["513"].text == "Title " and card_text(14) == "Start x ▰▰▰ after the hidden text")
card.press(node,"expand")
assert(card_text(14) == "Start x ▰▰▰ after the hidden text")
local prose = "Use foo__bar and 2 ** 3 ~~ ](https://example.org)"
astral.settings.set("collapse_at",50)
astral.settings.set("display","dual")
node.message_id = "501"
host.gateway(dispatch.MessageCreate,message("501","literal tokens"))
host.google(prose.." **bold**")
assert(card_text(16) == (prose.." bold"):sub(1,50).."…")
card.press(node,"expand")
assert(card_text(16) == prose.." bold")
astral.settings.set("display","translated")
astral.settings.set("collapse_at",0)
node.message_id = "502"
host.gateway(dispatch.MessageCreate,message("502",prose.." **bold**"))
host.google("Use foo"..token(0).."bar and 2 "..token(1).." 3 "..token(2).." "..token(3).." "..token(4).."굵게"..token(5))
local literal_spans = host.transform({{text=prose.." "},{text="bold",bold=true}},node)
assert(literal_spans[1].text == prose.." " and literal_spans[2].bold and literal_spans[2].text == "굵게")
astral.settings.set("display","dual")
node.message_id = "503"
host.gateway(dispatch.MessageCreate,message("503","unlimited nested card"))
host.google("***both* bold** normal")
assert(card_text(16) == "both bold normal")
astral.settings.set("collapse_at",10)
node.message_id = "504"
host.gateway(dispatch.MessageCreate,message("504","collapsed nested card"))
host.google("***both* bold** normal")
assert(card_text(16) == "both bold …")
card.press(node,"expand")
assert(card_text(16) == "both bold normal")
astral.settings.set("display","translated")
astral.settings.set("collapse_at",0)
node.message_id = "505"
host.gateway(dispatch.MessageCreate,message("505","***first* second** third"))
host.google(token(0).."both"..token(1).." bold"..token(2).." normal")
local combined = host.transform({{text="first",bold=true,font="Italic"},{text=" second",bold=true},{text=" third"}},node)
assert(#combined == 3 and combined[1].text == "both" and combined[1].bold and combined[1].font == "Italic")
assert(combined[2].text == " bold" and combined[2].bold and not combined[2].font)
assert(combined[3].text == " normal" and not combined[3].bold and not combined[3].font)
do
	node.message_id = "610"
	host.gateway(dispatch.MessageCreate,message("610","new style"))
	host.google("새 **스타일**")
	local input = {{text="old"},{text="new ",color=73},{text="style",color=73},{text="tail"}}
	local output = host.transform(input,node)
	assert(output[2].text == "새 " and output[2].color == 73)
	assert(output[3].text == "스타일" and output[3].bold and output[3].color == 73)
	assert(not input[3].bold and input[3].text == "style")
	input[3].color = 74
	assert(not host.transform(input,node)[3].color)
	local boundary = {}
	for i=1,509 do boundary[i] = {text="old"} end
	boundary[510], boundary[511] = {text="new style"}, {text=("x"):rep(8192)}
	output = host.transform(boundary,node)
	assert(#output == 512 and output[510].text == "새 " and output[512] == boundary[511])
	boundary[512] = {text="extra"}
	output = host.transform(boundary,node)
	assert(#output == 2 and output[1].text == "새 " and output[2].bold)
	boundary[512] = nil
	boundary[511].text = ("x"):rep(8193)
	assert(#host.transform(boundary,node) == 2)
end
do
	local count = #host.requests
	local queued = message("611","still here")
	host.messages["611"] = queued
	host.emit(astral.Event.MessagesAhead,{channel_id="1",messages={queued}})
	node.message_id = "611"
	card.build(node)
	host.gateway(dispatch.MessageDelete,{id="611"})
	card.build(node)
	host.advance(200)
	assert(#host.requests == count)
	host.advance(100)
	assert(#host.requests == count+1)
	host.google("여기")
	assert(host.displayed["611"].text == "여기")
	host.advance(16000)
	host.gateway(dispatch.MessageDelete,{id="611"})
	assert(next(host.timers))
	astral.settings.set("display","dual")
	assert(not next(host.timers))
	local ids = {}
	for i=1,100 do ids[i] = tostring(700+i) end
	host.gateway(dispatch.MessageDeleteBulk,{ids=ids})
	assert(next(host.timers) and host.max_timers <= 64)
	astral.on_stop()
	assert(not next(host.timers))
end
print("incoming ok")
