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
local fn rich_reply(client, measured)
	local request = 1
	while client.requests[request] do
		local encoded = assert(client.requests[request].options.url:match("&q=(.+)$"))
		local chunk = encoded:gsub("%%(%x%x)",fn(hex) return string.char(tonumber(hex,16)) end)
		local translated = chunk:gsub("Hello","안녕")
		if measured then measure("rich reply "..request,client.google,translated)
		else client.google(translated) end
		request += 1
	end
	client.requests = {}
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
		rich_reply(client,i == 1)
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
local fn repeated_rows()
	local client = cold()
	client.settings.incoming, client.settings.collapse_at = true, 0
	client.start()
	client.emit(astral.Event.MessagesAhead,{channel_id="1",messages={}})
	local node = {channel_id="1",message_id="1"}
	client.gateway(astral.DispatchType.MessageCreate,{id="1",channel_id="1",author={id="2"},content=("**Hello** "):rep(100)})
	local original = {}
	for i=1,100 do
		original[2*i-1], original[2*i] = {text="Hello",bold=true,color=73}, {text=" ",color=73}
	end
	rich_reply(client,false)
	local bare = measure("repeated transform",client.transform,original,node)
	assert(#bare == 200 and bare[1].text == "안녕" and bare[199].bold and bare[199].color == 73)
	local prefix, suffix = {text="Hello",strike=true}, {text="status"}
	table.insert(original,1,prefix)
	original[202] = suffix
	local decorated = measure("decorated repeated transform",client.transform,original,node)
	assert(#decorated == 202 and decorated[1] == prefix and decorated[202] == suffix)
	assert(decorated[2].text == "안녕" and decorated[200].bold and decorated[200].color == 73)
	original[201] = {text="!"}
	table.move(original,2,201,203,original)
	local mismatch = measure("repeated markup mismatch",client.transform,original,node)
	assert(#mismatch == 200 and mismatch[1].text == "안녕" and mismatch[1].bold and not mismatch[1].color)

	node.message_id = "2"
	client.gateway(astral.DispatchType.MessageCreate,{id="2",channel_id="1",author={id="2"},content=("Hello😊"):rep(150)})
	rich_reply(client,false)
	local split = {}
	for i=1,150 do
		split[2*i-1], split[2*i] = {text="Hello",color=31}, {text="😊",color=31}
	end
	local translated = ("안녕😊"):rep(150)
	bare = measure("split prose",client.transform,split,node)
	assert(#bare == 1 and bare[1].text == translated and bare[1].color == 31)
	table.insert(split,1,prefix)
	split[302] = suffix
	decorated = measure("decorated split prose",client.transform,split,node)
	assert(#decorated == 3 and decorated[1] == prefix and decorated[3] == suffix)
	assert(decorated[2].text == translated and decorated[2].color == 31)
	split[301] = {text="!"}
	mismatch = measure("split prose mismatch",client.transform,split,node)
	assert(#mismatch == 1 and mismatch[1].text == translated and not mismatch[1].color)
	astral.on_stop()
end
repeated_rows()
local fn mixed_rows()
	local spans, text = require("lib.spans"), require("lib.text")
	local fn row(source, translated)
		return {content=source,result={text=translated},view={
			source=text.prepare(source).layout(),translated=text.prepare(translated).layout(),full=translated}}
	end
	local source, translated = ("Hello😊"):rep(150), ("안녕😊"):rep(150)
	local trailing = row(source.." <@1>",translated.." <@1>")
	local mention, split = {text="@Alice",link="0"}, {}
	for i=1,150 do
		split[2*i-1], split[2*i] = {text="Hello",color=31}, {text="😊",color=31}
	end
	split[301] = mention
	local fn missing_space(name)
		local shown = measure(name,spans.render,trailing,split)
		assert(#shown == 2 and shown[1].text == translated.." " and shown[2].text == "<@1>" and not shown[2].link)
	end
	missing_space("split before mention without separator")
	local history, deleted = {text="Hello",strike=true}, {text="deleted"}
	table.insert(split,1,history)
	split[303] = deleted
	missing_space("decorated split before mention without separator")
	table.insert(split,302,{text=" "})
	local shown = measure("decorated split before mention",spans.render,trailing,split)
	assert(#shown == 4 and shown[1] == history and shown[2].text == translated.." " and shown[2].color == 31)
	assert(shown[3] == mention and shown[4] == deleted)
	table.remove(split,1)
	split[303] = nil
	shown = measure("split before mention",spans.render,trailing,split)
	assert(#shown == 2 and shown[1].text == translated.." " and shown[2] == mention)

	local mixed = row("<@1>"..source.." <@2>tail","<@1>"..translated.." <@2>end")
	local image, label = {_raw="image",link="1"}, {text="@Bob",link="1"}
	table.insert(split,1,mention)
	split[303], split[304], split[305] = image, label, {text="tail"}
	shown = measure("interleaved split prose",spans.render,mixed,split)
	assert(#shown == 5 and shown[1] == mention and shown[2].text == translated.." ")
	assert(shown[3] == image and shown[4] == label and shown[5].text == "end")
	split[305] = {text="fail"}
	shown = measure("interleaved late mismatch",spans.render,mixed,split)
	assert(#shown == 4 and shown[1].text == "<@1>" and shown[4].text == "end")

	local repeated = row(("<@1>Hello"):rep(100).."!",("<@1>안녕"):rep(100).."!")
	local revisions = {}
	for i=1,256 do
		revisions[2*i-1], revisions[2*i] = mention, {text="Hello"}
	end
	revisions[512] = {text="Hello!",link="2"}
	shown = measure("512 repeated incompatible boundaries",spans.render,repeated,revisions)
	assert(#shown == 200 and shown[1].text == "<@1>" and shown[200].text == "안녕!")

	local plain = row("Hello","안녕")
	for _, gap in ipairs({{text=""},{_raw="image"}}) do
		shown = spans.render(plain,{{text="He",color=31},gap,{text="llo"}})
		assert(#shown == 1 and shown[1].text == "안녕" and not shown[1].color)
		shown = spans.render(plain,{gap,{text="Hello",color=31},gap})
		assert(#shown == 3 and shown[1] == gap and shown[2].color == 31 and shown[3] == gap)
	end
	local linked = row("[Hello](https://example.org)","[안녕](https://example.org)")
	shown = spans.render(linked,{{text="He",link="1"},{text="llo",link="2"}})
	assert(#shown == 1 and shown[1].text == "안녕" and not shown[1].link)
	shown = spans.render(row("<@1><@2>","<@2><@1>"),{mention,image,label})
	assert(#shown == 3 and shown[1] == image and shown[2] == label and shown[3] == mention)
	local swapped = row("<@2> hello <@1>","<@1> 안녕 <@2>")
	shown = spans.render(swapped,{image,label,{text=" hello "},mention})
	assert(#shown == 4 and shown[1] == mention and shown[2].text == " 안녕 " and shown[3] == image and shown[4] == label)
	for _, group in ipairs({{image,{text="Hello",link="1"}},{{text="Hello",link="1"},image}}) do
		shown = spans.render(linked,group)
		assert(#shown == 1 and shown[1].text == "안녕" and not shown[1].link)
	end

	local samples = row(("`sample`Hi😊"):rep(60),("`sample`안녕😊"):rep(60))
	local code = {}
	for i=1,60 do
		code[3*i-2] = {text="sample",font="Mono"}
		code[3*i-1], code[3*i] = {text="Hi"}, {text="😊"}
	end
	shown = measure("repeated inline code",spans.render,samples,code)
	assert(#shown == 120 and shown[1] == code[1] and shown[119].font == "Mono" and shown[120].text == "안녕😊")
	table.insert(code,1,history)
	code[182] = deleted
	shown = measure("decorated repeated inline code",spans.render,samples,code)
	assert(#shown == 122 and shown[1] == history and shown[122] == deleted)
	assert(shown[2] == code[2] and shown[120].font == "Mono" and shown[121].text == "안녕😊")
end
mixed_rows()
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
