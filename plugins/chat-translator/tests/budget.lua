local meter = rawget(_G, "budget")
local grain, slices = 5000, 40
local over = {}
local fn report(name, count)
	print(string.format("%s %s: %d instructions (%.4f/%d slices)", ASTRAL_TEST_PLATFORM, name, count, count/grain, slices))
	if count >= grain*slices then over[#over+1] = name end
end
local fn measure(name, callback, ...)
	if not meter then return callback(...) end
	local start = meter.instructions()
	local result = callback(...)
	report(name,meter.instructions() - start)
	return result
end

local fn cold()
	for name in pairs(package.loaded) do package.loaded[name] = nil end
	astral = {}
	local host = require("tests.support.host")
	if meter then astral.json.encode, astral.json.decode = meter.encode, meter.decode end
	return host
end
local fn retained_rows()
	local client = cold()
	client.settings.incoming, client.settings.show_original = true, true
	client.start()
	client.emit(astral.Event.MessagesAhead,{channel_id="1",messages={}})
	local body = ("**Hello** <@123> "):rep(84)
	local peak_kib = 0
	for i=1,512 do
		local id = tostring(i)
		local record = {id=id,channel_id="1",author={id="2"},content=id.." "..body}
		if i == 1 then measure("rich submission",client.gateway,astral.DispatchType.MessageCreate,record)
		else client.gateway(astral.DispatchType.MessageCreate,record) end
		assert(#client.requests > 0)
		local request = 1
		while client.requests[request] do
			local encoded = assert(client.requests[request].options.url:match("&q=(.+)$"))
			local chunk = encoded:gsub("%%(%x%x)",fn(hex) return string.char(tonumber(hex,16)) end)
			local translated = chunk:gsub("Hello","안녕")
			if i == 1 then measure("rich reply "..request,client.google,translated)
			else client.google(translated) end
			request += 1
		end
		client.requests = {}
		if i % 64 == 0 then
			collectgarbage()
			peak_kib = math.max(peak_kib,collectgarbage("count"))
		end
	end
	print(string.format("%s 512 rich rows: retained peak %.0f KiB",ASTRAL_TEST_PLATFORM,peak_kib))
	assert(peak_kib < 6*1024)
	local original = {{text="1 "}}
	for i=1,84 do
		original[#original+1] = {text="Hello",bold=true}
		original[#original+1] = {text=" "}
		original[#original+1] = {text="@User",link=tostring(i)}
		original[#original+1] = {text=" "}
	end
	local node = {channel_id="1",message_id="1"}
	local card = client.inserts["message.content:"]
	card.press(node,"expand")
	local shown = measure("rich transform", client.transform, original, node)
	assert(shown[2].text == "안녕" and shown[2].bold and shown[336].link == "84")
	local built = measure("rich ui.insert", card.build, node)
	assert(built.children[1].row and built.children[1].children[3].action == "flip")
	assert(built.children[3].text:find("Hello"))
	assert(client.displayed["512"])
	astral.on_stop()
end
retained_rows()
collectgarbage()
local host = cold()
measure("startup empty", host.start)
assert(#host.choices.in_from == 134)
astral.on_stop()
host = cold()
local records = {}
local capacity = 512*1024
for i = 1,1500 do
	local record = {key=string.format("%064d",i),channel="1",language="ko",created=host.now,
		result={text="",detected="en",service="google"}}
	local size = (capacity-2)*i//1500 - (capacity-2)*(i-1)//1500 - 2
	record.result.text = ("a"):rep(size-#astral.json.encode(record))
	records[i] = astral.json.encode(record)
end
local filename = "ct-cache-111.json"
host.files[filename] = "[\n" .. table.concat(records,",\n") .. "\n]"
assert(#host.files[filename] == capacity)
records = nil
measure("startup full", host.start)
assert(#host.choices.in_from == 134 and not next(host.toasts))
for _, service in ipairs({"deepl","bing","google"}) do
	measure(service, astral.settings.set, "service", service)
end
measure("locale ko", astral.settings.set, "locale", "ko")
measure("locale en", astral.settings.set, "locale", "en")
local node = {channel_id="1",guild_id="7"}
measure("controls", host.inserts["composer.expressions"].press, node, "quick")
measure("languages",host.choose,"Languages")
measure("picker",host.choose,"Incoming target · Korean")
measure("search",host.sheet.press,"search","일본")
assert(host.option("Japanese · ja").action == "ja")
measure("quick", host.buttons.status)
measure("settings",host.choose,"All settings")
assert(host.option("Incoming target · Korean").items[1].grow)
local store = require("lib.cache").new(error)
measure("load",store.configure,"111",1500,30)
assert(store.stats().entries == 1500 and store.get({key=string.format("%064d",1)}))
assert(measure("flush",store.flush) and #host.files[filename] == capacity)
host.files["ct-cache-222.json"] = host.files[filename]
measure("load limit 1",store.configure,"222",1,30)
assert(store.stats().entries == 1 and store.flush())
store = nil
collectgarbage()
astral.settings.set("incoming",true)
host.guilds["1"] = "7"
host.emit(astral.Event.MessagesAhead, {channel_id="1",messages={}})
local messages = {}
for i=1,100 do
	messages[i] = {id=tostring(i),author={id="2"},content="**Hello** <@123> number " .. i}
end
local peak, after = 0, astral.time.after
if meter then
	astral.time.after = fn(ms, callback)
		return after(ms, fn()
			local start = meter.instructions()
			callback()
			peak = math.max(peak, meter.instructions()-start)
		end)
	end
end
measure("history",host.hooks.GET.response,{path="/api/v9/channels/1/messages"},{body=astral.json.encode(messages)})
host.advance(0)
assert(#host.requests == 0)
local fn render(batch)
	for _, message in ipairs(batch) do
		host.inserts["message.content:"].build({channel_id="1",message_id=message.id})
	end
end
render(messages)
host.advance(0)
if peak > 0 then report("history timer peak",peak) end
assert(#host.requests == 4)
measure("settings after burst",astral.settings.set,"max_chars",8000)
local text = require("lib.text")
astral.settings.set("show_original",true)
peak = 0
local shared = ("||**Hello** <@123>||\n"):rep(15)
local start = #host.requests
local batch = {}
for i=1,20 do
	batch[i] = {id=tostring(100+i),author={id="2"},content=shared}
end
measure("shared history",host.hooks.GET.response,{path="/api/v9/channels/1/messages"},{body=astral.json.encode(batch)})
render(batch)
host.advance(0)
assert(#host.requests == start+1, "expected one shared request")
if peak > 0 then report("shared submission timer peak",peak) end
peak = 0
local translated = text.prepare(shared).body:gsub("Hello","안녕")
measure("shared completion",host.google,translated,"en")
host.advance(0)
astral.time.after = after
if peak > 0 then report("shared completion timer peak",peak) end
local native = {}
for _line=1,15 do
	for _, span in ipairs({{text="Hello",bold=true},{text=" "},{text="@User",link="0"},{text="\n"}}) do
		native[#native+1] = span
	end
end
for _, message in ipairs(batch) do
	local shown = host.transform(native,{message_id=message.id})
	assert(shown and shown[1].text == "▰▰▰", "unmasked translation " .. message.id)
	local card = host.inserts["message.content:"].build({channel_id="1",message_id=message.id})
	assert(card.children[3].text == ("▰▰▰\n"):rep(15), "unmasked original " .. message.id)
end
measure("native transform",host.transform,native,{message_id="101"})
local input = ("**Hello** [site](https://example.com/a) <@123> `x` and ordinary text.\n"):rep(110)
local prepared = measure("prepare",text.prepare,input)
assert(measure("restore",prepared.restore,prepared.body) == input)
assert(measure("display",prepared.display,0) == ("Hello site <@123> x and ordinary text.\n"):rep(110))
assert(table.concat(measure("bing chunks",text.message_chunks,prepared.body,2800)) == prepared.body)
local providers = require("lib.providers")
local await = astral.await
astral.await = || -> {ok=true,json={sentences={{trans="translated"}}}}
local result = measure("google translate",providers.translate,{active=true},{service="google"},prepared.body,"auto","ko")
astral.await = await
assert(result.text:find("translated"))
assert(#over == 0, "instruction budget exceeded: " .. table.concat(over,", "))
if not meter then print("budget scenarios ok; stock astral-dev lacks instruction hooks (see scripts/budget.patch)") end
