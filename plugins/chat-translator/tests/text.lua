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
assert(strict.restore(b..a) == "<@2><@1>")
assert(strict.restore("\u{E000} 1\t\u{E001} 에게 "..a) == "<@2> 에게 <@1>")
local c,d,e = "\u{E000}2\u{E001}", "\u{E000}3\u{E001}", "\u{E000}4\u{E001}"
local wrapped = text.prepare("Look ||`secret`||")
local accepted, failure = pcall(wrapped.restore, "봐 `"..a..b..c.."`")
assert(not accepted and failure == "integrity")
local plain_spoiler = text.prepare("Look ||secret||")
local plain_ok, plain_err = pcall(plain_spoiler.restore, "봐 `"..a.."비밀"..b.."`")
assert(not plain_ok and plain_err == "integrity")
assert(text.prepare("**see https://example.com** normal").body == a.."see "..b..c.." normal")
assert(text.prepare("**see https://example.com**. normal").body == a.."see "..b..c..". normal")
assert(text.prepare("~~https://example.com~~ normal").body == a..b..c.." normal")
assert(text.prepare("__https://example.com__ normal").body == a..b..c.." normal")
local wiki = text.prepare("**see https://en.wikipedia.org/wiki/A_B?q=**x**~y__z** normal")
assert(wiki.body == a.."see "..b..c.." normal")
assert(wiki.restore(b.." "..a.."link"..c) == "https://en.wikipedia.org/wiki/A_B?q=**x**~y__z **link**")
assert(text.prepare("see https://example.com/q=** normal").body == "see "..a.." normal")
local spoiler = text.prepare("Look ||`secret`<@9>||<@1>")
assert(spoiler.restore("봐 "..e..a..c..b..d) == "봐 <@1>||<@9>`secret`||")
for _, leaked in ipairs({b..a..c..d..e,a..b..d..c..e,a..e..b..d..c,a.."||"..b..c..d..e}) do
	local ok, reason = pcall(spoiler.restore, leaked)
	assert(not ok and reason == "integrity")
end
local tags <const> = "<id:customize><id:browse><id:guide><id:linked-roles><id:home><t:123:s><t:-5:S>"
local special = text.prepare(tags)
assert(not special.meaningful and special.restore(special.body) == tags)
for _, broken in ipairs({a,a..a..b,b..b,a..b..a,a..b.."\u{E000}9\u{E001}",a.."\u{E000}01\u{E001}",a.."x",
	"\u{E001}"..b..a,a.."\u{E000}1 0\u{E001}",b.."\u{E000}0",b.."\u{E000}x\u{E001}"}) do
	local ok, reason = pcall(strict.restore,broken)
	assert(not ok and reason == "integrity")
end
local chunks = text.message_chunks("a😀" .. a .. "\r\n한",3)
assert(#chunks == 3 and chunks[1] == "a😀" and chunks[2] == a and chunks[3] == "\r\n한")
assert(not pcall(text.message_chunks,a,2))
local prefix = ("가"):rep(211)
for _index, emoji in ipairs({"👍🏽","👩‍💻"}) do
	local pieces = text.byte_chunks(prefix..emoji,639)
	assert(#pieces == 2 and pieces[1] == prefix and pieces[2] == emoji)
	for _, piece in ipairs(pieces) do assert(#piece <= 639 and utf8.len(piece)) end
end
local oversized = "e"..("\u{301}"):rep(320)
local split = text.byte_chunks(oversized,639)
assert(table.concat(split) == oversized)
for _, piece in ipairs(split) do assert(#piece <= 639 and utf8.len(piece)) end
assert(text.prepare("a `code` ||secret||").display(4) == "a …")
assert(not text.prepare("a ||secret|| b").display(0):find("secret"))
local markdown = "# **bold** *italic* _also_ __under__ ~~gone~~\n-# [site](https://e.test/a(b)) \\* \\_ \\`"
assert(text.prepare(markdown).display(0) == "bold italic also under gone\nsite * _ `")
assert(text.prepare("foo_bar 2 * 3 `**a** * b` ``a `b` c``").display(0) == "foo_bar 2 * 3 **a** * b a `b` c")
assert(text.prepare("```lua\nx = a * b\n```").display(0) == "x = a * b")
for _, fence in ipairs({"```","~~~"}) do
	local raw = "Intro\n"..fence.."js\nx\n"..fence.." ||secret|| end"
	local fenced = text.prepare(raw)
	assert(fenced.display(0) == "Intro\nx ▰▰▰ end")
	assert(fenced.display(12) == "Intro\nx ▰▰▰ …")
	assert(fenced.restore(fenced.body) == raw)
	local valid, err = pcall(fenced.restore,b..a.."secret"..c)
	assert(not valid and err == "integrity")
end
local prose = "Use foo__bar and 2 ** 3 ~~ ](https://example.org)"
local literal_card = text.prepare(prose.." **bold** __under__ ~~strike~~ [link](https://e.org)")
assert(literal_card.display(0) == prose.." bold under strike link")
assert(literal_card.display(#prose+3) == prose.." bo…")
assert(literal_card.display(#prose-1) == prose:sub(1,-2).."…")
assert(text.prepare("**unfinished __also ~~open").display(0) == "**unfinished __also ~~open")
for _, pair in ipairs({
	{"***both* bold** normal","both bold normal","both bold n…"},
	{"___both_ underline__ normal","both underline normal","both underline n…"},
	{"***both** italic* normal","both italic normal","both italic n…"},
	{"___both__ italic_ normal","both italic normal","both italic n…"}
}) do
	local combined = text.prepare(pair[1])
	assert(combined.display(0) == pair[2], pair[1])
	assert(combined.display(#pair[2]-5) == pair[3], pair[1])
	assert(combined.restore(combined.body) == pair[1])
end
assert(wiki.display(0) == "see https://en.wikipedia.org/wiki/A_B?q=**x**~y__z normal")
assert(text.prepare("||**secret** `hidden` [x](https://secret)|| ok").display(0) == "▰▰▰ ok")
local short, collapsed, stop = text.prepare("**abcd**ef").display(3)
assert(short == "abc…" and collapsed and stop == 5)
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
