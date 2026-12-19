$if ASTRAL_IOS then
	local fn client()
		for name in pairs(package.loaded) do package.loaded[name] = nil end
		astral = {}
		return require("tests.support.host")
	end
	local missing = client()
	astral.keys = nil
	missing.start()
	astral.on_stop()
	local absent = client()
	astral.keys.register = nil
	absent.start()
	astral.on_stop()
	local broken = client()
	astral.keys.register = fn() error("invalid modifier",0) end
	local ok, reason = pcall(broken.start)
	assert(not ok and tostring(reason):find("invalid modifier",1,true))
	astral.on_stop()
	local supported = client()
	supported.start()
	local channel = {channel_id="5"}
	supported.inserts["search.entry"].build(channel)
	supported.keys.shift()
	assert(supported.storage["ct:overrides:111"]["channel:5"].incoming)
	supported.keys.option()
	assert(supported.inserts["composer.expressions"].build(channel).children[1].color == 0xFFF0B232)
	astral.on_stop()
	client()
$end
local host = require("tests.support.host")
local dispatch = astral.DispatchType
host.account = nil
astral.keys.register = fn() error("astral.keys.register is unavailable on this client") end
host.start()
local node = {channel_id="5"}
local fn command(value) host.command.execute({text=value},node) end
command("toggle")
assert(not next(host.storage))
host.account = "111"
host.gateway(dispatch.Ready,{user={id="111"}})
command("toggle")
assert(host.storage["ct:overrides:111"]["channel:5"].incoming)
host.gateway(dispatch.MessageCreate,{id="777",channel_id="5",author={id="55"},content="test"})
assert(#host.requests == 1)
host.account = "222"
host.storage["ct:overrides:222"] = {["guild:8"]={incoming=true,in_to="ja"}}
host.gateway(dispatch.UserUpdate,{id="222"})
assert(host.cancelled[1])
host.google("stale")
assert(not host.displayed["777"])
host.gateway(dispatch.GuildCreate,{id="8",channels={{id="6"}}})
host.gateway(dispatch.MessageCreate,{id="888",channel_id="6",author={id="55"},content="test"})
assert(host.requests[2].options.url:find("&tl=ja",1,true))
host.google("テスト")
assert(host.displayed["888"])
host.guilds["9"] = "8"
host.gateway(dispatch.MessageCreate,{id="999",channel_id="9",author={id="55"},content="hello"})
assert(host.requests[3].options.url:find("&tl=ja",1,true))
command("ignore user 55")
assert(host.cancelled[3] and not host.displayed["888"])
assert(not host.storage["ct:overrides:111"]["user:55"])
host.storage_failed = true
command("unignore user 55")
assert(host.storage["ct:overrides:222"]["user:55"].ignored)
host.gateway(dispatch.MessageCreate,{id="1111",channel_id="6",author={id="55"},content="silenced"})
assert(#host.requests == 3)
host.storage_failed = false
host.account = "333"
host.storage["ct:overrides:333"] = {["guild:8"]={ignored=true},["channel:6"]={outgoing=false},["channel:7"]={ignored=true}}
host.stored["channels:00000000000000000000:00000000000000000004"] = {type=1}
local fn passthrough(id,channel)
	local body = '{"content":"original","nonce":"' .. id .. '"}'
	local req = {id=id,path="/api/v9/channels/" .. channel .. "/messages",body=body}
	assert(not host.hooks.POST.request(req) and req.body == body)
	host.advance(0)
	assert(not host.responded[id] and not host.released[id] and not host.held[id])
end
passthrough(17,"4")
passthrough(18,"5")
command("preview verify")
assert(host.toasts[#host.toasts] == "Could not verify channel settings.")
astral.settings.set("incoming",true)
astral.settings.set("outgoing",true)
passthrough(19,"6")
passthrough(23,"7")
local fn history(id,channel,value)
	local path = "/api/v9/channels/" .. channel .. "/messages"
	local body = astral.json.encode({{id=id,channel_id=channel,author={id="55"},content=value}})
	host.hooks.GET.response({path=path},{body=body})
	host.inserts["message.content:"].build({channel_id=channel,message_id=id})
	host.advance(0)
end
host.inserts["search.entry"].build(node)
history("2222","5","unresolved")
assert(#host.requests == 3)
local blocked = host.hooks.POST.request({id=20,path="/api/v9/channels/5/messages",body='{"content":"blocked","nonce":"500"}'})
host.advance(0)
assert(blocked == "hold" and host.responded[20].status == 200 and not host.released[20])
assert(host.toasts[#host.toasts] == "Could not verify channel settings.")
assert(#host.requests == 3 and not next(host.posted))
host.stored["channels:00000000000000000000:00000000000000000005"] = {name="Private"}
history("2223","5","private")
host.google("개인")
assert(host.displayed["2223"].text == "개인")
local fn send_dm(id,channel)
	local req = {id=id,path="/api/v9/channels/" .. channel .. "/messages",body='{"content":"안녕","nonce":"' .. id .. '"}'}
	assert(host.hooks.POST.request(req) == "hold")
	host.advance(0)
	host.google("Hello","ko")
	host.sheet.press("send_translation")
	assert(astral.json.decode(host.released[id].body).content == "Hello")
end
send_dm(21,"5")
host.gateway(dispatch.Ready,{user={id="333"},private_channels={{id="10",type=3}}})
send_dm(22,"10")
history("2224","5","pending")
local pending = #host.requests
host.account = "444"
host.storage["ct:overrides:444"] = {["channel:5"]={incoming=true,in_to="ja"}}
history("2225","5","private")
assert(host.cancelled[pending] and not host.displayed["2223"])
assert(host.requests[pending+1].options.url:find("&tl=ja",1,true))
host.google("新規")
assert(host.displayed["2225"].text == "新規" and host.files["ct-cache-333.json"])
host.account = "555"
command("ignore channel 5")
assert(host.storage["ct:overrides:555"]["channel:5"].ignored and not host.storage["ct:overrides:444"]["channel:5"].ignored)
assert(not host.displayed["2225"])
host.account = nil
command("unignore channel 5")
assert(host.storage["ct:overrides:555"]["channel:5"].ignored and host.toasts[#host.toasts] == "No signed-in account")
host.account = "666"
host.storage["ct:overrides:666"] = {["guild:8"]={outgoing=true},["channel:6"]={outgoing=false}}
astral.settings.set("outgoing",false)
passthrough(24,"6")
assert(host.hooks.POST.request({id=25,path="/api/v9/channels/11/messages",body='{"content":"uncertain","nonce":"25"}'}) == "hold")
host.advance(0)
assert(host.responded[25].status == 200 and not host.released[25] and host.toasts[#host.toasts] == "Could not verify channel settings.")
print("accounts ok")
