local lang = require("lib.languages")
local google = lang.options("ko","google",true)
local deep = lang.options("en","deepl",false)
assert(#google == 134 and #deep == 127 and #lang.options("en","bing",true) == 135)
for i, expected in ipairs({"auto","ko","en","ja","zh-CN","zh-TW"}) do assert(google[i].value == expected) end
for i, expected in ipairs({"KO","EN-US","EN-GB","JA","ZH-HANS","ZH-HANT"}) do assert(deep[i].value == expected) end
local original = lang.options("en","google",true)
local target = lang.options("en","google",false)
original[2].title = "changed"
table.remove(original, 1)
assert(target[1].title == "Korean")
target[1].value = "changed"
local fresh = lang.options("en","google",true)
assert(fresh[1].value == "auto" and fresh[2].title == "Korean" and fresh[2].value == "ko")
assert(lang.options("en","google",false)[1].value == "ko")
for _, service in ipairs({"google","bing","azure","deepl","deepl-pro"}) do
	local unique = {}
	for _index, item in ipairs(lang.options("ko",service,true)) do
		assert(not unique[item.value] and item.title != item.value and lang.name(item.value,"en") != item.value,item.value)
		unique[item.value] = true
	end
	assert(not pcall(lang.normalize,"auto",service))
end
for _, sample in ipairs({{"zh-TW","zh-Hant","ZH-HANT"},{"zh-CN","zh-Hans","ZH-HANS"},{"iw","he","HE"},
	{"tl","fil","TL"},{"jw","jv","JV"},{"no","nb","NB"},{"ku","kmr","KMR"}}) do
	assert(lang.normalize(sample[1],"azure") == sample[2])
	assert(lang.normalize(sample[2],"deepl") == sample[3])
	assert(lang.normalize(sample[3],"google") == sample[1])
end
for _, dialect in ipairs({"EN-US","EN-GB","PT-PT","PT-BR","ES-419"}) do
	assert(lang.normalize(dialect,"deepl-pro") == dialect)
	assert(lang.normalize(dialect,"deepl",true) == dialect:sub(1,2))
end
assert(lang.normalize("zh-Hant-HK","bing") == "zh-Hant")
assert(lang.language_option_code("PT_PT","bing") == "pt-PT")
assert(lang.language_option_code("en","deepl") == "EN-US")
assert(not lang.language_option_code("ACE","google"))
print("languages ok")
