-- Vencord/Equicord catalog © 2023 Vendicated and contributors, GPL-3.0-or-later.
local catalog = [[auto|Detect language|자동 감지
af|Afrikaans|아프리칸스어
sq|Albanian|알바니아어
am|Amharic|암하라어
ar|Arabic|아랍어
hy|Armenian|아르메니아어
as|Assamese|아삼어
ay|Aymara|아이마라어
az|Azerbaijani|아제르바이잔어
bm|Bambara|밤바라어
eu|Basque|바스크어
be|Belarusian|벨라루스어
bn|Bengali|벵골어
bho|Bhojpuri|보지푸리어
bs|Bosnian|보스니아어
bg|Bulgarian|불가리아어
ca|Catalan|카탈루냐어
ceb|Cebuano|세부아노어
ny|Chichewa|치체와어
zh-CN|Chinese (Simplified)|중국어 (간체)
zh-TW|Chinese (Traditional)|중국어 (번체)
co|Corsican|코르시카어
hr|Croatian|크로아티아어
cs|Czech|체코어
da|Danish|덴마크어
dv|Dhivehi|디베히어
doi|Dogri|도그리어
nl|Dutch|네덜란드어
en|English|영어
eo|Esperanto|에스페란토
et|Estonian|에스토니아어
ee|Ewe|에웨어
tl|Filipino (Tagalog)|필리핀어 (타갈로그어)
fi|Finnish|핀란드어
fr|French|프랑스어
fy|Frisian|프리지아어
gl|Galician|갈리시아어
ka|Georgian|조지아어
de|German|독일어
el|Greek|그리스어
gn|Guarani|과라니어
gu|Gujarati|구자라트어
ht|Haitian Creole|아이티 크리올어
ha|Hausa|하우사어
haw|Hawaiian|하와이어
iw|Hebrew|히브리어
hi|Hindi|힌디어
hmn|Hmong|몽어
hu|Hungarian|헝가리어
is|Icelandic|아이슬란드어
ig|Igbo|이그보어
ilo|Ilocano|일로카노어
id|Indonesian|인도네시아어
ga|Irish|아일랜드어
it|Italian|이탈리아어
ja|Japanese|일본어
jw|Javanese|자바어
kn|Kannada|칸나다어
kk|Kazakh|카자흐어
km|Khmer|크메르어
rw|Kinyarwanda|키냐르완다어
gom|Konkani|콘칸어
ko|Korean|한국어
kri|Krio|크리오어
ku|Kurdish (Kurmanji)|쿠르드어 (쿠르만지)
ckb|Kurdish (Sorani)|쿠르드어 (소라니)
ky|Kyrgyz|키르기스어
lo|Lao|라오어
la|Latin|라틴어
lv|Latvian|라트비아어
ln|Lingala|링갈라어
lt|Lithuanian|리투아니아어
lg|Luganda|루간다어
lb|Luxembourgish|룩셈부르크어
mk|Macedonian|마케도니아어
mai|Maithili|마이틸리어
mg|Malagasy|말라가시어
ms|Malay|말레이어
ml|Malayalam|말라얄람어
mt|Maltese|몰타어
mi|Maori|마오리어
mr|Marathi|마라티어
mni-Mtei|Meiteilon (Manipuri)|마니푸르어
lus|Mizo|미조어
mn|Mongolian|몽골어
my|Burmese|버마어
ne|Nepali|네팔어
no|Norwegian|노르웨이어
or|Odia|오리야어
om|Oromo|오로모어
ps|Pashto|파슈토어
fa|Persian|페르시아어
pl|Polish|폴란드어
pt|Portuguese|포르투갈어
pa|Punjabi|펀자브어
qu|Quechua|케추아어
ro|Romanian|루마니아어
ru|Russian|러시아어
sm|Samoan|사모아어
sa|Sanskrit|산스크리트어
gd|Scots Gaelic|스코틀랜드 게일어
nso|Sepedi|북소토어
sr|Serbian|세르비아어
st|Sesotho|소토어
sn|Shona|쇼나어
sd|Sindhi|신디어
si|Sinhala|싱할라어
sk|Slovak|슬로바키아어
sl|Slovenian|슬로베니아어
so|Somali|소말리어
es|Spanish|스페인어
su|Sundanese|순다어
sw|Swahili|스와힐리어
sv|Swedish|스웨덴어
tg|Tajik|타지크어
ta|Tamil|타밀어
tt|Tatar|타타르어
te|Telugu|텔루구어
th|Thai|태국어
ti|Tigrinya|티그리냐어
ts|Tsonga|총가어
tr|Turkish|튀르키예어
tk|Turkmen|투르크멘어
ak|Twi|트위어
uk|Ukrainian|우크라이나어
ur|Urdu|우르두어
ug|Uyghur|위구르어
uz|Uzbek|우즈베크어
vi|Vietnamese|베트남어
cy|Welsh|웨일스어
xh|Xhosa|코사어
yi|Yiddish|이디시어
yo|Yoruba|요루바어
zu|Zulu|줄루어]]

local extra = [[ACE|Acehnese|아체어
AN|Aragonese|아라곤어
BA|Bashkir|바시키르어
BR|Breton|브르타뉴어
YUE|Cantonese|광둥어
PRS|Dari|다리어
EN-US|English (US)|영어 (미국)
EN-GB|English (UK)|영어 (영국)
PAM|Kapampangan|카팜팡안어
LMO|Lombard|롬바르드어
OC|Occitan|오크어
PAG|Pangasinan|팡가시난어
PT-BR|Portuguese (Brazil)|포르투갈어 (브라질)
PT-PT|Portuguese (Portugal)|포르투갈어 (포르투갈)
SCN|Sicilian|시칠리아어
ES-419|Spanish (Latin America)|스페인어 (중남미)
TN|Tswana|츠와나어
WO|Wolof|월로프어]]

local languages = {
	services = { google = "Google Translate", bing = "Bing Translator", deepl = "DeepL Free",
		["deepl-pro"] = "DeepL Pro", azure = "Azure Translator" }
}
local names, deep, google = {}, {}, { fil = "tl", zh = "zh-CN" }
local aliases = { iw = "HE", jw = "JV", no = "NB", ku = "KMR", ["zh-CN"] = "ZH-HANS", ["zh-TW"] = "ZH-HANT" }
local microsoft = { ["zh-CN"] = "zh-Hans", ["zh-TW"] = "zh-Hant", tl = "fil" }
local excluded <const> = " am bm ny co dv doi en ee fy haw hmn ilo kn km rw gom kri lg mni-Mtei lus or pt nso ak "
local priority = {"auto","ko","en","EN-US","EN-GB","ja","zh-CN","zh-TW","es","fr","de","ru","vi","th","id"}
local rank = {}
for i, code in ipairs(priority) do
	rank[code] = i
end
for code, en, ko in catalog:gmatch("([^|\n]+)|([^|]+)|([^\n]+)") do
	names[code] = { en = en, ko = ko }
	google[code:lower()] = code
	if aliases[code] then
		google[aliases[code]:lower()] = code
		microsoft[code] ??= aliases[code]:lower()
	end
	if not excluded:find(" " .. code .. " ", 1, true) then
		local target = code == "auto" and code or aliases[code] or code:upper()
		deep[target], rank[target] = names[code], rank[code]
	end
end
for code, en, ko in extra:gmatch("([^|\n]+)|([^|]+)|([^\n]+)") do
	deep[code] = { en = en, ko = ko }
	rank[code] ??= rank[code:match("^[^-]+"):lower()]
end

fn languages.google_code(value)
	local raw = value:lower():gsub("_", "-"):match("^%s*(.-)%s*$")
	if raw:match("^zh%-") then
		local tags = raw .. "-"
		if tags:find("-hans-", 1, true) then return "zh-CN" end
		if tags:find("-hant-", 1, true) or tags:find("-tw-", 1, true) then return "zh-TW" end
		return "zh-CN"
	end
	local base = raw:match("^[^-]*")
	return google[raw] or google[base] or base
end

fn languages.name(code, locale)
	local label = deep[code:upper()] or names[languages.google_code(code)]
	return label and label[locale] or code
end

fn languages.language_option_code(code, service)
	local base = languages.google_code(code)
	local direct = code:upper():gsub("_", "-"):match("^%s*(.-)%s*$")
	if service == "bing" and direct == "PT-PT" then return "pt-PT" end
	if not service:match("^deepl") or base == "auto" then return names[base] and base end
	local target = deep[direct] and direct or base == "en" and "EN-US" or base == "pt" and "PT-BR"
		or aliases[base] or base:upper()
	return deep[target] and target
end

fn languages.normalize(code, service, source)
	local option = languages.language_option_code(code, service)
	if not option or option == "auto" and not source then error("language", 0) end
	if source and service:match("^deepl") then return option:match("^[^-]+") end
	if service == "azure" or service == "bing" then return microsoft[option] or option end
	return option
end

local fn ordered(locale, service)
	local rows, indexed = {}, {}
	local fn add(code, label)
		local title = label[locale]
		local key = string.char(rank[code] or #priority+1) .. title .. "\0" .. code
		rows[#rows+1] = key
		indexed[key] = { value = code, title = title }
	end
	for code, label in pairs(service:match("^deepl") and deep or names) do add(code, label) end
	if service == "bing" then add("pt-PT", deep["PT-PT"]) end
	table.sort(rows)
	for i, key in ipairs(rows) do rows[i] = indexed[key] end
	return rows
end
local options = {}
fn languages.options(locale, service, source)
	if options.locale != locale or options.service != service then
		options = {locale = locale, service = service, rows = ordered(locale, service)}
	end
	local result = {}
	for i = source and 1 or 2, #options.rows do
		local row = options.rows[i]
		result[#result+1] = {value = row.value, title = row.title}
	end
	return result
end
return languages
