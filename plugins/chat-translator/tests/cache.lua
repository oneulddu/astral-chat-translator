local host = require("tests.support.host")
local cache = require("lib.cache")
local failed = false
local store = cache.new(fn() failed = true end)
local provider = {service="google",deep_key="fixture",azure_key="example",region="eastus",endpoint=""}
local fn identity(channel,value,account,target)
	return cache.identity(provider,account or "111",channel,"auto",target or "ko",value)
end
local id = identity("1","hello")
provider.deep_key = "changed"
assert(identity("1","hello").key == id.key)
assert(identity("1","hello","222").key != id.key)
assert(identity("2","hello").key != id.key)
provider.service = "azure"
local azure = identity("1","hello")
provider.region = "westus"
assert(identity("1","hello").key != azure.key)
provider.service = "deepl"
local deep = identity("1","hello")
provider.fallback = true
assert(identity("1","hello").key != deep.key)
provider.service = "google"
local result = {text="안녕",detected="en",service="google"}
local second, third = identity("2","bye"), identity("3","hola","111","ja")
store.configure("111",2,1)
store.put(id,{text="changed",detected="en",service="google"},provider)
store.put(id,{text="hi",detected="en",service="bing"},provider)
assert(store.stats().entries == 0)
store.put(id,result,provider)
store.put(second,result,provider)
assert(store.get(id))
store.put(third,result,provider)
assert(not store.get(second) and store.stats().misses == 1)
host.advance(2999)
assert(not next(host.files))
host.advance(1)
local saved = host.files["ct-cache-111.json"]
assert(saved and not saved:find("changed") and not saved:find("hello"))
local written = host.last_write
store.get(id)
host.advance(59999)
assert(host.last_write == written)
host.advance(1)
assert(host.last_write == written+60000)
store.configure("222",5000,1)
assert(not store.get(id))
store.put(second,result,provider)
store.configure("111",2,1)
assert(store.get(id).text == "안녕")
host.files_failed = true
assert(not store.clear("channel","1") and failed and store.stats().entries == 2)
host.files_failed = false
assert(store.clear("language","ja") and store.stats().entries == 1)
assert(store.clear("channel","1") and store.stats().entries == 0)
store.put(id,result,provider)
host.advance(86400000)
assert(store.stats().expired == 1)
assert(store.clear("expired") and store.stats().entries == 0)
store.configure("111",0,30)
store.put(id,result,provider)
assert(not store.get(id))
store.clear("account")
assert(store.stats().misses == 0 and host.files["ct-cache-222.json"])
host.files["other.txt"] = "keep"
store.clear("all")
assert(not host.files["ct-cache-222.json"] and host.files["other.txt"])
store.configure("111",3,30)
store.put(id,result,provider)
assert(store.flush() and host.files["ct-cache-111.json"])
store.configure("222",0,30)
store.configure("111",0,30)
assert(store.flush() and not host.files["ct-cache-111.json"])
store.configure("222",3,30)
store.configure("111",3,30)
assert(not store.get(id))

store.put(id,result,provider)
store.put(second,result,provider)
store.put(third,result,provider)
assert(store.flush())
store.configure("222",1,30)
store.configure("111",1,30)
assert(store.flush())
store.configure("222",3,30)
store.configure("111",3,30)
assert(store.stats().entries == 1 and store.get(third).text == "안녕")
store.clear("account")
local fn record(key, created)
	return astral.json.encode({key=key,channel="1",language="ko",created=created,
		result={text=key,detected="en",service="google"}})
end
local a, b = record("A",host.now), record("B",host.now)
local expired = record("A",host.now-86400000)
local fn check_prefix(lines, key, corrupt)
	local file = "ct-cache-555.json"
	host.files[file] = "[\n" .. table.concat(lines,",\n") .. "\n]"
	local errors = 0
	local loaded = cache.new(fn() errors += 1 end)
	loaded.configure("555",1,1)
	assert(errors == (corrupt and 1 or 0), "cache corruption notification")
	assert(loaded.stats().entries == 1, "valid cache prefix lost")
	assert(loaded.flush() and host.files[file] == "[\n" .. record(key,host.now) .. "\n]", "wrong persisted cache prefix")
	assert(loaded.get({key=key}).text == key)
	loaded.flush()
end
check_prefix({a,"{"},"A",true)
check_prefix({a,record("B",host.now-86400000)},"A",false)
check_prefix({expired,b,a},"B",true)
check_prefix({a,b,a},"B",true)
local broken = "ct-cache-777.json"
for _, raw in ipairs({"", "garbage", "[\n"..a, a.."\n]"}) do
	host.files[broken] = raw
	local errors = 0
	local loaded = cache.new(fn() errors += 1 end)
	loaded.configure("777",3,1)
	assert(errors == 1 and host.files[broken] == raw)
	host.advance(3000)
	assert(not host.files[broken])
	loaded.configure("888",3,1)
	loaded.configure("777",3,1)
	assert(errors == 1)
end
local saved_read, errors = astral.files.read, 0
host.files[broken] = "[\n"..a.."\n]"
astral.files.read = fn() error("transient") end
local unreadable = cache.new(fn() errors += 1 end)
unreadable.configure("777",3,1)
astral.files.read = saved_read
assert(errors == 1 and unreadable.flush() and host.files[broken] == "[\n"..a.."\n]")
store.configure("111",5000,30)
local keyless = {service="google"}
local peak_kib = 0
local fn sample()
	peak_kib = math.max(peak_kib,collectgarbage("count"))
end
local write, decode = astral.files.write, astral.json.decode
astral.files.write = fn(key, value)
	sample()
	return write(key, value)
end
astral.json.decode = fn(value)
	local decoded = decode(value)
	sample()
	return decoded
end
for i = 1,5000 do
	local bulk = {service="google",detected="en",text=string.format("%04d",i) .. ("a"):rep(896)}
	store.put({key=tostring(i),channel="9",language="ko"},bulk,keyless)
	sample()
end
local retained = store.stats().entries
assert(retained > 0 and retained < 1500 and not store.get({key="1"}))
store.configure("222",5000,30)
assert(#host.files["ct-cache-111.json"] <= 512 * 1024)
store.configure("111",5000,30)
assert(store.stats().entries == retained and store.get({key="5000"}).text == "5000" .. ("a"):rep(896))
assert(peak_kib < 6 * 1024, "cache left less than 2 MiB of heap headroom: " .. peak_kib)
print(string.format("cache ok: %d retained, sampled peak %.0f KiB",retained,peak_kib))
