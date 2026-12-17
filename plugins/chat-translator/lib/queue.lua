local queue = {}
local QUEUE_MS, REQUEST_MS = 10000, 15000
local capacity = { interactive = 32, background = 96 }
local now = astral.time.now_ms
local timers = {}
local armed, handle

local fn arm()
	if armed == timers[1] then return end
	if handle then astral.time.cancel(handle); handle = nil end
	armed = timers[1]
	if not armed then return end
	handle = astral.time.after(math.max(0, armed.at - now()), fn()
		handle, armed = nil, nil
		local task = table.remove(timers, 1)
		arm()
		task.run()
	end)
end

local fn remove(list, item)
	for i, entry in ipairs(list) do
		if entry == item then table.remove(list, i); return end
	end
end
fn queue.cancel_timers()
	timers = {}
	arm()
end
fn queue.after(ms, callback)
	local task = { at = now() + ms, run = callback }
	local i = #timers + 1
	while i > 1 and timers[i-1].at > task.at do i -= 1 end
	table.insert(timers, i, task)
	arm()
	return fn()
		remove(timers, task)
		arm()
	end
end

fn queue.debounce(ms, max_wait_ms, callback)
	local idle, ceiling
	local fn cancel()
		if idle then idle(); ceiling() end
		idle, ceiling = nil, nil
	end
	local fn fire()
		cancel()
		callback()
	end
	local fn schedule()
		if idle then idle() end
		idle = queue.after(ms, fire)
		ceiling ??= queue.after(max_wait_ms, fire)
	end
	return { cancel = cancel, schedule = schedule }
end

fn queue.new(concurrency)
	local limit, running = concurrency or 4, 0
	local jobs, waiting, physical = {}, { interactive = {}, background = {} }, {}
	local api = {}
	local pump
	local fn detach(job)
		job.stop()
		job.active, jobs[job.key] = false, nil
		if job.lane then remove(job.lane, job) end
	end
	local fn notify(job, result, reason)
		local listeners = job.listeners
		job.listeners = {}
		for _, callback in pairs(listeners) do callback(result, reason) end
	end
	local fn settle(job)
		if job.running then
			job.running, physical[job] = false, nil
			running -= 1
			pump()
		end
	end
	local fn cancel(job)
		detach(job)
		-- A successful host cancellation drops the callback, unlike a logical timeout.
		if job.request_id and astral.net.cancel(job.request_id) then settle(job) end
		notify(job, nil, "cancelled")
	end
	local fn timeout(job, reason)
		detach(job)
		notify(job, nil, reason)
	end
	local fn run(job)
		local ok, value = pcall(job.work, job)
		if job.active then
			detach(job)
			if ok then notify(job, value) else notify(job, nil, value) end
		end
		settle(job)
	end
	local pumping = false
	pump = fn()
		if pumping then return end
		pumping = true
		while running < limit do
			local job = table.remove(waiting.interactive, 1) or table.remove(waiting.background, 1)
			if not job then break end
			job.lane, job.running, physical[job] = nil, true, true
			running += 1
			job.stop()
			job.stop = queue.after(REQUEST_MS, || -> timeout(job, "timeout"))
			astral.async(run, job)
		end
		pumping = false
	end
	fn api.request(shared_key, priority, work, callback)
		local key = shared_key or {}
		local job, lane = jobs[key], waiting[priority]
		local promote = job and priority == "interactive" and job.lane == waiting.background
		if (not job or promote) and #lane >= capacity[priority] then callback(nil, "busy"); return end
		if not job then
			job = { key = key, active = true, listeners = {}, work = work, timeout_ms = REQUEST_MS }
			job.stop = queue.after(QUEUE_MS, || -> timeout(job, "queue_timeout"))
			jobs[key] = job
		end
		if promote then remove(job.lane, job) end
		if promote or not job.lane and not job.running then
			lane[#lane+1], job.lane = job, lane
		end
		local ticket = {}
		job.listeners[ticket] = callback
		pump()
		return fn()
			if not job.listeners[ticket] then return end
			job.listeners[ticket] = nil
			if not next(job.listeners) then cancel(job) end
			callback(nil, "cancelled")
		end
	end
	fn api.invalidate()
		local old = jobs
		jobs, waiting = {}, { interactive = {}, background = {} }
		for job in pairs(physical) do
			if job.request_id and astral.net.cancel(job.request_id) then settle(job) end
		end
		for _, job in pairs(old) do
			job.stop()
			job.active = false
			notify(job, nil, "cancelled")
		end
	end
	fn api.set_concurrency(n)
		assert(n >= 1 and n % 1 == 0, "concurrency")
		limit = n
		pump()
	end
	return api
end
return queue
