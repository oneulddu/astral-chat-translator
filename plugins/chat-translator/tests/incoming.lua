local host = require("tests.support.host")
local dispatch = astral.DispatchType
host.settings.incoming = true
host.settings.show_original = true
host.settings.show_failure_reasons = true
host.start()
local node = {channel_id="1",message_id="2"}
host.inserts["search.entry"].build(node)
local card = host.inserts["message.content:"]
local fn message(id,content,author)
	return {id=id,channel_id="1",content=content,author=author or {id="55"}}
end
host.gateway(dispatch.MessageCreate,message("2","hello"))
host.google("안녕")
assert(host.displayed["2"].text == "안녕" and host.displayed["2"].note == "English → Korean")
assert(card.build(node).children[2].text == "hello")
host.action("Copy translation",node)
assert(host.copied == "안녕")
host.action("Hide translation",node)
assert(not host.displayed["2"])
host.action("Show translation",node)
assert(host.displayed["2"])
host.gateway(dispatch.MessageUpdate,{id="2",channel_id="1",content="edit"})
assert(not host.displayed["2"])
host.advance(100)
host.gateway(dispatch.MessageUpdate,{id="2",channel_id="1",content="edited"})
host.advance(349)
assert(#host.requests == 1)
host.advance(1)
assert(host.requests[2].options.url:find("q=edited",1,true))
host.google(("가"):rep(2667))
assert(not host.displayed["2"])
assert(card.build(node).children[3].text == "Expand")
card.press(node,"expand")
assert(#card.build(node).children[1].text == 8001)
host.gateway(dispatch.MessageDelete,{id="2"})
assert(not card.build(node))
astral.settings.set("display","dual")
host.hooks.GET.response({path="/api/v9/channels/1/messages"},{body=astral.json.encode({message("3","history")})})
host.google("기록")
node.message_id = "3"
assert(not host.displayed["3"] and card.build(node).children[1].text == "기록")
astral.settings.set("display","compact")
host.emit(astral.Event.MessagesAhead,{channel_id="1",messages={message("4","ahead")}})
host.google("다음")
assert(host.displayed["4"] and not host.displayed["4"].note)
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
local start = #host.requests
local history = {message("10","first"),message("11","second"),message("12","third")}
host.hooks.GET.response({path="/api/v9/channels/1/messages"},{body=astral.json.encode(history)})
card.build({channel_id="1",message_id="12"})
host.advance(0)
assert(#host.requests == start+3)
for i, value in ipairs({"first","second","third"}) do
	assert(host.requests[start+i].options.url:find("&q=" .. value,1,true), "history order: " .. value)
end
print("incoming ok")
