local text = require("lib.text")
local original <const> = "**hi** *hi* _hi_ __hi__ ~~hi~~ ||hi|| [hi](https://foo.com/a(b)) `hi` <@1> <@!2> <@&3> <#4> </cmd bar:5> <:a:6> <a:b:7> <t:123:R> @here @everyone"
local prepared = text.prepare(original)
assert(text.trim(prepared.plain):gsub("%s+"," ") == "hi hi hi hi hi hi hi",prepared.plain)
assert(prepared.restore(prepared.body:gsub("hi","안녕")) == original:gsub("hi","안녕",7))
local code <const> = "hi\r\n> ````js\r\n```\r\nhi\r\n> `````\r\nhi\n``hi `hi` \\` hi``\n~~~\nhi"
local mixed = text.prepare(code)
assert(mixed.has_fence and mixed.restore(mixed.body:gsub("hi","ok")) == "ok\r\n> ````js\r\n```\r\nhi\r\n> `````\r\nok\n``hi `hi` \\` hi``\n~~~\nhi")
local single = text.prepare("> ```x``` hello\nworld")
assert(not single.has_fence and text.trim(single.plain) == "hello\nworld")
assert(text.prepare("A * B = some_value.").body == "A * B = some_value.")
assert(text.prepare("-# Hi \\* \\`").restore(text.prepare("-# Hi \\* \\`").body) == "-# Hi \\* \\`")
local literal <const> = "\u{E000}0\u{E001} <@1> and <@2>"
local collision = text.prepare(literal)
assert(collision.restore(collision.body) == literal)
local strict = text.prepare("<@1><@2>")
local a,b = "\u{E000}0\u{E001}", "\u{E000}1\u{E001}"
for _, broken in ipairs({a,a..a..b,b..a,a..b..a,a..b.."\u{E000}9\u{E001}",a.."\u{E000}01\u{E001}",a.."x"}) do
	local ok, reason = pcall(strict.restore,broken)
	assert(not ok and reason == "integrity")
end
local chunks = text.message_chunks("a😀" .. a .. "\r\n한",3)
assert(#chunks == 3 and chunks[1] == "a😀" and chunks[2] == a and chunks[3] == "\r\n한")
assert(not pcall(text.message_chunks,a,2))
assert(text.prepare("a `code` ||secret||").display(4) == "a …")
assert(not text.prepare("a ||secret|| b").display(0):find("secret"))
local rules = {skip_code=true,skip_same=true,skip_translated=true,max_chars=40,max_lines=2,confidence=0.6}
for _, input in ipairs({" ", "∞★", "🙋🏻‍♀️", "1,200.30!", "<#123>", "https://discord.com", "`only code`", "<:hello:1>"}) do
	assert(text.skip_reason(input,text.prepare(input),"ko",rules,true) == "nothing",input)
end
for _, input in ipairs({"안녕 <@34>!", "/command test", "text\n-# (translated)", "hey\n번역됨", "text\n```", ("abc"):rep(14), "a\nb\nc"}) do
	assert(text.skip_reason(input,text.prepare(input),"ko",rules),input)
	assert(not text.skip_reason(input,text.prepare(input),"ko",rules,true))
end
for target, input in pairs({ja="今日は",th="สวัสดี",el="Ελλάδα"}) do
	assert(text.skip_reason(input,text.prepare(input),target,rules) == "same",target)
end
assert(not text.skip_reason("漢字",text.prepare("漢字"),"ja",rules))
assert(text.result_reason({service="google",text="hi",detected="ko",confidence=0.2},"안녕","en",rules) == "low_confidence")
local overrides = {["guild:2"]={incoming=true,in_to="ko"},["channel:1"]={incoming=false},["user:3"]={ignored=true}}
local prefs = text.resolve({out_to="en"},overrides,"1","2")
assert(not prefs.incoming and prefs.in_to == "ko" and prefs.out_to == "en")
assert(text.ignored(overrides,"1","2","3"))
print("text ok")
