local i18n = {}
local words = {
	locale = {"Interface language", "화면 언어"}, service = {"Translation provider", "번역 서비스"},
	deep_key = {"DeepL API key", "DeepL API 키"}, azure_key = {"Azure API key", "Azure API 키"},
	endpoint = {"Azure endpoint", "Azure 엔드포인트"}, region = {"Azure region", "Azure 지역"},
	fallback = {"Use Google when DeepL quota runs out", "DeepL 한도 초과 시 Google 사용"},
	incoming = {"Auto-translate incoming", "받은 메시지 자동 번역"}, outgoing = {"Auto-translate outgoing", "보낼 메시지 자동 번역"},
	in_from = {"Incoming source", "받을 때 원문 언어"}, in_to = {"Incoming target", "받을 때 번역 언어"},
	out_from = {"Outgoing source", "보낼 때 원문 언어"}, out_to = {"Outgoing target", "보낼 때 번역 언어"},
	preview = {"Preview before sending", "보내기 전 미리보기"}, replace_message_content = {"Replace message locally", "내 화면에서 메시지 대체"},
	show_original = {"Show original too", "원문도 표시"}, display = {"Display mode", "표시 방식"},
	translated = {"Translation", "번역문"}, dual = {"Original and translation", "원문과 번역문"}, compact = {"Compact", "간결하게"},
	toggle = {"Tap to switch", "눌러서 전환"}, simple_mode = {"Hide language pair", "언어 정보 숨기기"},
	shortcuts = {"Keyboard shortcuts", "키보드 단축키"}, skip_code = {"Skip code blocks", "코드 블록 제외"},
	skip_bots = {"Skip bots", "봇 제외"}, skip_own = {"Skip my messages", "내 메시지 제외"},
	skip_same = {"Skip the target language", "같은 언어 제외"}, skip_translated = {"Skip translated messages", "번역된 메시지 제외"},
	show_failure_reasons = {"Explain skips and errors", "건너뛴 이유와 오류 표시"},
	max_chars = {"Maximum characters", "최대 글자 수"}, max_lines = {"Maximum lines", "최대 줄 수"},
	collapse_at = {"Collapse after characters", "긴 글 접기 기준"}, confidence = {"Minimum Google confidence", "Google 신뢰도 하한"},
	concurrency = {"Parallel requests", "동시 요청 수"}, max_entries = {"Cache size", "캐시 항목 수"},
	ttl_days = {"Cache lifetime (days)", "캐시 보관 일수"}, cache = {"Manage cache", "캐시 관리"},
	usage = {"DeepL usage", "DeepL 사용량"}, connection = {"Test connection", "연결 테스트"},
	ignore_list = {"Ignored IDs", "무시 목록"}, export = {"Copy settings without keys", "키 제외 설정 복사"},
	status = {"Quick settings & status", "빠른 설정 및 상태"}, all_settings = {"All settings", "전체 설정"},
	receive = {"Incoming", "수신 번역"}, send = {"Outgoing", "발신 번역"},
	in_short = {"In", "수신"}, out_short = {"Out", "발신"}, next_send = {"Once", "이번만"},
	tools = {"Tools", "도구"}, appearance = {"Message display", "메시지 표시"},
	clear_all = {"Clear all", "모두 지우기"}, delete_key = {"Delete key", "키 삭제"},
	previous = {"Previous", "이전"}, default = {"Default", "기본값"}, empty = {"No matches", "검색 결과 없음"},
	advanced = {"Filters and limits", "필터 및 제한"}, general = {"General", "일반"},
	translate = {"Translate", "번역"}, copy_translation = {"Copy translation", "번역문 복사"},
	show = {"Show translation", "번역 보기"}, hide = {"Hide translation", "번역 숨기기"},
	menu = {"Translator options", "번역 옵션"}, original = {"Original", "원문"},
	unset = {"Not set", "미설정"}, device = {"Use device language", "기기 언어 사용"},
	retranslate = {"Retranslate", "다시 번역"}, expand = {"Expand", "펼치기"}, collapse = {"Collapse", "접기"},
	retry = {"Retry", "다시 시도"}, cancel = {"Cancel", "취소"}, save = {"Save", "저장"}, clear = {"Clear", "지우기"},
	copy = {"Copy", "복사"}, copied = {"Copied", "복사했습니다"}, failed = {"Translation failed", "번역 실패"},
	send_translation = {"Send translation", "번역 전송"}, send_original = {"Send original", "원문 전송"},
	copy_original = {"Copy original", "원문 복사"}, once = {"Translate next message (1×)", "다음 메시지 한 번만 번역 (1×)"},
	ignore = {"Ignore", "무시"}, unignore = {"Stop ignoring", "무시 해제"}, search = {"Search", "검색"},
	channel = {"Channel", "채널"}, user = {"User", "사용자"}, guild = {"Server", "서버"}, languages = {"Languages", "언어 설정"},
	korean = {"Translate into Korean", "한국어로 받기"}, reset = {"Use default", "기본값으로 재설정"},
	on = {"On", "켜짐"}, off = {"Off", "꺼짐"}, all = {"All accounts", "모든 계정"},
	account = {"Current account", "현재 계정"}, expired = {"Expired", "만료"}, entries = {"Entries", "항목"},
	hits = {"Hits", "적중"}, misses = {"Misses", "미적중"}, target = {"Target language", "현재 대상 언어"},
	code_block = {"Code block", "코드 블록"}, nothing = {"No text to translate", "번역할 내용 없음"},
	same = {"Already in target language", "대상 언어와 같음"}, low_confidence = {"Low confidence", "낮은 신뢰도"},
	too_long = {"Message too long", "너무 긴 메시지"}, too_many_lines = {"Too many lines", "줄 수 초과"},
	bot = {"Bot message", "봇 메시지"}, own = {"My message", "내 메시지"},
	integrity = {"Formatting was changed", "서식 손상 감지"}, language = {"Unsupported language", "지원하지 않는 언어"},
	auth = {"Check API key", "API 키를 확인하세요"}, endpoint_error = {"Invalid Azure endpoint", "잘못된 Azure 엔드포인트"},
	response = {"Invalid provider response", "잘못된 번역 응답"}, network = {"Network error", "네트워크 오류"},
	bing_session = {"Bing session refused", "Bing 세션 거부됨"}, quota = {"Quota exhausted", "한도 초과"},
	rate = {"Rate limited", "요청 빈도 초과"}, invalid = {"Invalid request", "잘못된 요청"},
	deep_only = {"Select DeepL first", "먼저 DeepL을 선택하세요"}, fallback_used = {"Used Google instead", "Google로 대체 번역함"},
	busy = {"Queue full", "요청 대기열이 가득 찼습니다"}, timeout = {"Request timed out", "요청 시간 초과"},
	queue_timeout = {"Queue timed out", "대기 시간 초과"}, cancelled = {"Cancelled", "취소됨"},
	storage_error = {"Could not access storage", "저장소 오류"}, no_account = {"No signed-in account", "로그인 계정 없음"},
	no_guild = {"Could not verify channel settings.", "채널 설정을 확인할 수 없습니다."},
	no_channel = {"Open a channel first", "먼저 채널을 여세요"}, duplicate = {"Duplicate send blocked", "중복 전송 차단"},
	send_failed = {"Message not sent", "메시지 전송 실패"}, success = {"Connected", "연결 성공"},
	ignore_help = {"user / channel / guild + ID", "user / channel / guild + ID"},
	next_page = {"More", "다음"}, key_hint = {"Enter a new key (visible)", "새 키 입력 (화면에 표시됨)"},
	remaining = {"Remaining", "남은 글자 수"}, billing = {"Billing period", "청구 기간"}, cleared = {"Cleared", "지웠습니다"}
}

fn i18n.locale()
	local selected = astral.settings.get("locale", "auto")
	if selected == "auto" then return astral.i18n.locale:match("^ko") and "ko" or "en" end
	return selected
end
fn i18n.label(key)
	local pair = words[key] or words.failed
	return pair[i18n.locale() == "ko" and 2 or 1]
end
fn i18n.reason(key)
	return i18n.label(key == "endpoint" and "endpoint_error" or key)
end
fn i18n.notify(key)
	astral.ui.toast(i18n.reason(key))
end
fn i18n.copy(value)
	if #value > 16384 then return i18n.notify("too_long") end
	astral.ui.copy(value)
	i18n.notify("copied")
end
return i18n
