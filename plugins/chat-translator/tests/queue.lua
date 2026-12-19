local host = require("tests.support.host")
local queue = require("lib.queue")
local q = queue.new(1)
local sequence, finish, errors = {}, {}, {}
local fn submit(key,lane)
	return q.request(key,lane or "background",fn()
		sequence[#sequence+1] = key
		return astral.await(fn(resolve) finish[key] = resolve end)
	end,fn(_result,reason)
		if reason then errors[key] = reason end
	end)
end
submit("running")
for i = 1,96 do submit(i) end
submit(97)
assert(errors[97] == "busy")
local cancel = submit(96,"interactive")
submit("manual","interactive")
assert(host.max_timers == 1)
finish.running()
assert(sequence[2] == 96)
cancel()
finish[96]()
assert(sequence[3] == "manual")
finish.manual()
assert(sequence[4] == 1)
host.advance(10000)
assert(errors[95] == "queue_timeout")
submit("later")
host.advance(5000)
assert(errors[1] == "timeout" and not finish.later)
finish[1]()
assert(sequence[5] == "later")
q.invalidate()
assert(errors.later == "cancelled")
finish.later()
local fn http(job)
	return require("lib.providers").translate(job,{service="google"},"hi","auto","ko")
end
local cancel_first = q.request("same","background",http,fn() end)
local cancel_last = q.request("same","interactive",http,fn() end)
cancel_first()
assert(not host.cancelled[1])
cancel_last()
assert(host.cancelled[1] and #host.requests == 1)
q.set_concurrency(2)
submit("one")
submit("two")
assert(finish.one and finish.two)
finish.one()
finish.two()
local fired = 0
local debounced = queue.debounce(3000,15000,fn() fired = fired + 1 end)
for _ = 1,8 do debounced.schedule(); host.advance(2000) end
assert(fired == 1 and not next(host.timers))
for _, mode in ipairs({"cancel","invalidate"}) do
	local reason
	local abort = q.request(nil,"interactive",http,fn(_result,err) reason = err end)
	local sent = #host.requests
	host.reply({status=429})
	if mode == "cancel" then abort() else q.invalidate() end
	assert(reason == "cancelled" and not next(host.timers))
	host.advance(15000)
	assert(#host.requests == sent)
end
local fn bing(job)
	return require("lib.providers").translate(job,{service="bing"},"hi","auto","ko")
end
q.set_concurrency(1)
for _, mode in ipairs({"cancel","invalidate"}) do
	local reason
	local fn finished(_result,err) reason = err end
	local abandon = q.request("bing","background",bing,finished)
	if mode == "cancel" then
		host.reply({ok=true,body='IG:"ig" data-iid="iid" params_AbusePreventionHelper=[1,"token"]'})
	end
	local held = #host.requests
	assert(host.requests[held].options.method == "POST")
	if mode == "cancel" then
		q.request("next","background",bing,finished)
		assert(#host.requests == held)
		abandon()
	else
		q.invalidate()
		q.request("next","background",bing,finished)
	end
	assert(host.cancelled[held] and reason == "cancelled")
	assert(#host.requests == held+1 and host.requests[held+1].options.method == "POST")
	host.reply({status=503})
	assert(reason == "network" and not next(host.timers))
end
host.settings.incoming = true
host.start()
host.emit(astral.Event.MessagesAhead,{channel_id="1",messages={}})
for _, mode in ipairs({"configure","stop"}) do
	host.gateway(astral.DispatchType.MessageCreate,{id=mode,channel_id="1",author={id="2"},content=mode})
	host.reply({status=429})
	local sent = #host.requests
	if mode == "configure" then astral.settings.set("max_chars",8000) else astral.on_stop() end
	assert(not next(host.timers))
	host.advance(15000)
	assert(#host.requests == sent)
end
assert(host.max_timers == 1)
print("queue ok: 96 waiting, peak host timers " .. host.max_timers)
