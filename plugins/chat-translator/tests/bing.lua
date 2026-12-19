local host = require("tests.support.host")
local providers = require("lib.providers")
local q = require("lib.queue").new()
local result, reason
local fn run(value)
	result, reason = nil,nil
	return q.request(nil,"interactive",fn(job)
		return providers.translate(job,{service="bing"},value or "Hi !'()*~","auto","zh-TW")
	end,fn(data,failure) result,reason = data,failure end)
end
local fn bootstrap(tuple,id)
	host.reply({ok=true,body='IG: "a/b" data-iid="a+b" params_AbusePreventionHelper = ' .. tuple},id)
end
local fn translated(value,id)
	host.reply({ok=true,json={{translations={{text=value}},detectedLanguage={language="en"}}}},id)
end
for _, tuple in ipairs({'[1]','[1.0,"x"]','[1,"x",0,0]','[0,"x"]','["1","x"]','[9007199254740992,"x"]',
	'[true,"x"]','[1,""]','[1,2]','[1,"x",-1]','[1,"x",null]','[1,"' .. ("x"):rep(4097) .. '"]'}) do
	run()
	bootstrap(tuple)
	assert(reason == "response",tuple)
end
for _, mode in ipairs({"cancel","invalidate","timeout","failure"}) do
	local cancel = run()
	local held = #host.requests
	if mode == "timeout" then host.advance(4000) end
	run("waiting")
	assert(#host.requests == held)
	if mode == "cancel" then cancel()
	elseif mode == "invalidate" then
		q.invalidate()
		assert(reason == "cancelled" and not next(host.timers) and #host.requests == held)
		run("replacement")
	elseif mode == "timeout" then
		host.advance(11000)
		assert(reason == "timeout")
	else
		host.reply({status=503})
		assert(reason == "network")
	end
	if mode != "failure" then
		assert(host.cancelled[held])
		bootstrap('[1,"discarded"]',held)
	end
	assert(#host.requests == held+1 and host.requests[held+1].options.method == "GET")
	host.reply({status=503})
	assert(reason == "network" and not next(host.timers))
end
run()
local first = #host.requests
run("second")
run("third")
run("fourth")
assert(#host.requests == first and host.requests[first].options.url == "https://www.bing.com/translator")
bootstrap('[2,"new",120000]')
assert(#host.requests == first+4)
local posts = {}
for i=first+1,first+4 do
	local post = host.requests[i].options
	assert(post.method == "POST" and post.url:find("/ttranslatev3?",1,true))
	assert(post.url:find("IG=a%2Fb&IID=a%2Bb&SFX="..(i-first),1,true))
	assert(post.body:find("&token=new&key=2&to=zh-Hant",1,true))
	posts[post.body:match("fromLang=auto%-detect&text=([^&]+)")] = i
end
run("fifth")
assert(#host.requests == first+4)
translated("a\r\nb\rc",assert(posts["Hi%20%21%27%28%29%2A~"]))
assert(result.text == "a\nb\nc" and result.detected == "en")
assert(host.requests[first+5].options.body:find("text=fifth&token=new",1,true))
translated("fifth")
host.reply({ok=true,json={statusCode=401}},assert(posts.second))
host.reply({ok=true,json={statusCode=401}},assert(posts.third))
assert(#host.requests == first+6 and host.requests[first+6].options.method == "GET")
bootstrap('[3,"fresh",120000]')
assert(#host.requests == first+8)
host.reply({ok=true,json={statusCode=401}},assert(posts.fourth))
for i=first+7,first+9 do
	assert(host.requests[i].options.body:find("token=fresh",1,true))
	translated("ok",i)
end
host.advance(89999)
run()
assert(host.requests[#host.requests].options.method == "POST")
host.reply({ok=true,json={{translations={{text=false}}}}})
assert(reason == "response")
host.advance(1)
run(("a"):rep(2799) .. "\u{E000}0\u{E001} 한")
local expired = #host.requests
run("parallel")
assert(#host.requests == expired and host.requests[expired].options.method == "GET")
bootstrap('[4,"next"]')
assert(#host.requests == expired+2)
for i=expired+1,expired+2 do
	local body = host.requests[i].options.body
	assert(body:find("token=next",1,true))
	translated(body:find("text=parallel",1,true) and "parallel" or "part1",i)
end
assert(host.requests[#host.requests].options.body:find("%EE%80%800%EE%80%81",1,true))
translated("part2")
assert(result.text == "part1part2")
run()
host.reply({ok=true,body='{"statusCode":null}'})
bootstrap('[5,"last"]')
host.reply({ok=true,json={statusCode=500}})
assert(reason == "bing_session")
run()
bootstrap('[6,"retry"]')
local sent = #host.requests
host.reply({status=429,headers={["retry-after"]="2"}})
host.advance(1999)
assert(#host.requests == sent)
host.advance(1)
assert(#host.requests == sent+1 and host.requests[sent+1].options.body == host.requests[sent].options.body)
translated("success")
assert(result.text == "success")
run()
host.reply({status=429})
sent = #host.requests
host.advance(999)
assert(#host.requests == sent)
host.advance(1)
assert(#host.requests == sent+1)
host.reply({status=429})
assert(reason == "rate" and not next(host.timers))
for _, mode in ipairs({"cancel","invalidate"}) do
	local abort = run("backoff")
	sent = #host.requests
	host.reply({status=429})
	if mode == "cancel" then abort() else q.invalidate() end
	assert(reason == "cancelled" and not next(host.timers))
	host.advance(1000)
	assert(#host.requests == sent)
end
run("slow")
local slow = #host.requests
assert(host.requests[slow].options.method == "POST")
host.advance(4000)
run("after timeout")
assert(#host.requests == slow+1 and host.requests[slow+1].options.method == "POST")
host.advance(10999)
assert(not reason)
host.advance(1)
assert(reason == "timeout")
translated("late",slow)
assert(not result)
translated("recovered")
assert(result.text == "recovered" and not next(host.timers))

host.settings.service = "bing"
host.start()
host.buttons.connection()
local stopping = #host.requests
assert(host.requests[stopping].running and host.requests[stopping].options.method == "POST")
host.buttons.connection()
assert(#host.requests == stopping+1)
astral.on_stop()
assert(host.cancelled[stopping] and host.cancelled[stopping+1] and not next(host.timers))
host.advance(16000)
translated("after stop",stopping)
assert(#host.requests == stopping+1 and not next(host.timers) and host.max_timers == 1)
print("bing ok")
