# ChatTranslator for Astral

Discord Phoenix용 Astral 플러그인입니다. Sunbird ChatTranslator의 번역 엔진과 조작 방식을 Pluto로 옮겼습니다. iOS와 Android에서 같은 설정을 사용하며, 받은 메시지와 보낼 메시지의 자동 번역은 모두 기본적으로 꺼져 있습니다.

## 설치

### 서명된 저장소 (권장)

1. Astral이 설치된 기기에서 [설치 페이지](https://oneulddu.github.io/astral-chat-translator/)를 열고 **Astral에 저장소 추가**를 누르세요.
2. 아래 카탈로그 주소와 Ed25519 공개 키를 확인한 뒤 저장소를 추가하세요. 링크가 열리지 않으면 Astral 설정 → Marketplace → Repositories에서 직접 입력할 수 있습니다.
3. Marketplace에서 **ChatTranslator** (`oneulffu.chat-translator`, Astral API 0.2.0 이상)를 설치하세요.

- 카탈로그: `https://oneulddu.github.io/astral-chat-translator/index.toml`
- Ed25519 공개 키: `bp4Ch+i8DzIKvlelhee/uBwxo76CYYfpZoqtWMAfjtY=`
- 저장소 추가 링크: `astral://repo/add?url=https%3A%2F%2Foneulddu.github.io%2Fastral-chat-translator%2Findex.toml&key=bp4Ch%2Bi8DzIKvlelhee%2FuBwxo76CYYfpZoqtWMAfjtY%3D&name=ChatTranslator`

### 개발용 ZIP

[GitHub Releases](https://github.com/oneulddu/astral-chat-translator/releases)에서 `chat-translator.zip`을 받거나 아래 명령으로 직접 만드세요. ZIP은 루트에 `manifest.toml`이 있는 소스 번들로, 서명된 Marketplace 패키지나 자동 설치 링크가 아닙니다.

Astral API 0.2.0 이상, 개발자 모드와 `astral-dev`가 필요합니다. 기기를 연결해 `DEVICE=android astral-dev push plugins/chat-translator`를 실행하세요. ZIP을 사용한다면 `plugins/chat-translator` 대신 압축을 푼 폴더 경로를, iOS에서는 `DEVICE`에 개발 기기 주소를 지정하세요.

## 사용법

- 메시지를 길게 눌러 번역·복사·숨김·다시 표시·재번역을 선택합니다. 채널 상단 언어 아이콘은 수신 자동 번역을 전환하고, 입력창 아이콘은 빠른 설정을 엽니다. 두 아이콘 모두 기본 글자색은 꺼짐, 초록색은 수신만, 하늘색은 발신만, 보라색은 수신·발신 모두, 금색은 다음 전송만 번역(1×)을 뜻합니다.
- 빠른 설정에서 수신·발신 원문/번역 언어, 한국어로 받기, 채널·서버별 예외, 무시 목록과 캐시를 관리합니다. 설정은 채널 → 서버 → 전역 순서로 상속됩니다. 전역 자동 수신은 열린 채널에만, 명시적 예외는 해당 범위에 적용합니다. UI 언어는 기기·한국어·영어 중 선택합니다.
- `/ct`의 선택 인수 `text`에 `status`, `toggle`, `lang`, `usage`, `ignore user 123`, `unignore channel 123` 등을 입력합니다. 범위는 `user`, `channel`, `guild`입니다. 일반 문장이나 `send 문장`, `preview 문장`은 미리보기에서 확인한 뒤에만 전송됩니다.
- iOS에서는 ⌘⇧T로 수신 번역, ⌘⌥T로 1×를 전환합니다. Android에는 키보드 단축키가 없으며 같은 동작을 화면 버튼으로 실행합니다. v0.18.0의 독립 `lint`는 `ASTRAL_IOS` 상수를 주입하지 않아 `$if ASTRAL_IOS` 원문이 컴파일되지 않습니다. 대신 공식 등가 문법인 `if astral.platform == "ios" then`을 사용합니다. 서명 시 컴파일 타임 분기로 변환되어 Android 바이트코드에서 단축키 호출이 빠집니다.
- Google Translate·Bing Translator는 키가 필요 없는 비공식 웹 경로입니다. 서비스 측 변경, 차단 및 호출 제한이 있을 수 있습니다. DeepL Free/Pro와 Azure Translator는 설정의 전용 키 편집기를 사용합니다. Azure는 허용된 HTTPS 호스트만 지원하며 지역 헤더는 선택 사항입니다. DeepL 사용량을 확인할 수 있고, 사용자가 허용한 경우만 HTTP 456에서 Google로 대체합니다. 연결 테스트는 대체하지 않습니다.

**개인정보**: 서식·멘션·코드 등을 자리표시자로 바꾼 메시지가 선택한 외부 서비스로 전송됩니다. 스포일러 안의 문장도 번역 대상입니다. 민감한 대화는 무시 목록을 사용하고 자동 번역을 끄세요. 키 입력은 화면에 표시될 수 있습니다. 키는 `astral.secrets`(iOS Keychain / Android Keystore)로만 저장하며 설정 내보내기에 포함하지 않습니다. 번역 캐시는 암호화 금고가 아닙니다. 저장을 원하지 않으면 항목 수나 보관 일수를 0으로 설정하세요.

## Sunbird → Astral 대응

| 기능 | Astral API / 차이 |
|---|---|
| 설정·다국어 | `astral.settings` 값 30개, 버튼 8개, 안내 1개. 언어는 `searchable` 선택지(최대 256개). 기기 번역은 `i18n/*.toml`, 즉시 전환되는 문구는 `lib/i18n.lua`. 고급 설정은 별도 섹션입니다. |
| 계정·예외 | `discord.me`, Gateway `READY`/`USER_UPDATE`, `storage`의 계정별 `ct:overrides:<id>`(총 512 KiB). `channel_guild`·`GUILD_CREATE`·`stored`로 서버를 찾습니다. |
| 수신·기록 | `MessagesAhead`와 GET 응답으로 받은 기록은 화면에 나타날 때만 `ui.insert`에서 번역을 요청합니다. 여러 메시지가 함께 보이면 최신 메시지부터 한 틱에 하나씩 요청합니다. 새 메시지는 즉시, 수정은 마지막 변경 350 ms 후 번역합니다. |
| 화면 대체·복구 | `ui.text_transform`으로 Discord가 그린 멘션·이모지·링크·서식을 재사용합니다. 원문을 볼 때는 변환을 중단합니다. 서버와 Discord 캐시는 수정하지 않습니다. 언어는 본문 아래 작게 표시하고 간결·단순 모드에서는 생략합니다. 8,000바이트 초과·이중 표시는 `ui.insert` 일반 텍스트 카드로 처리하며 스포일러는 가립니다. |
| 메뉴·도구 | `ui.message_action`, `ui.menu_action`, `ui.insert`, `ui.composer_button`, `ui.sheet`, `commands.register`, iOS 전용 `keys.register`. 팝오버는 호스트가 채널/서버 ID를 제공할 때만 표시합니다. 클립보드는 16 KiB까지입니다. |
| 발신·실패 복구 | 양쪽 OS 모두 `net.intercept` POST → `HOLD` → `release` 또는 `respond`와 `messages.delete_local`. 중지·재로딩 시 호스트가 보류 응답을 무시할 수 있어 보류 전에 원본 본문을 빈 JSON 객체로 바꾸고 승인된 전송에만 본문을 넣습니다. 미리보기 취소·복사·중지는 로컬 대기 메시지를 지웁니다. JSON 이외의 요청과 multipart 첨부는 변경하지 않습니다. `/ct`는 `discord.request`로 전송합니다. |
| 네트워크·큐 | `net.request`/`cancel`, `time.after`/`cancel` 한 개로 타이머 공유. 기본 동시 4개, 수동 32·자동 96 대기, 대기 10초·요청 15초. 응답은 1 MiB, 64 KiB 초과 JSON은 `json.decode`. Google은 인코딩한 URL 전체가 4,096바이트 이하가 되도록, Bing은 UTF-16 2,800단위로 분할합니다. |
| 캐시 | `crypto.sha256`, `files`의 `ct-cache-<id>.json`. 기본 30일, 계정당 최대 1,500개 또는 직렬화 기준 512 KiB 중 먼저 도달한 한도를 적용합니다. Lua 힙 8 MiB 안에 읽기·쓰기 여유를 남기기 위해 오래 쓰지 않은 항목부터 비우며, 기존 한도 초과 파일은 읽지 않고 초기화합니다. 3초 유휴·15초 최대 지연, 조회 순서 쓰기는 60초 간격입니다. |

Bing은 세션을 처음 만들거나 갱신할 때만 여러 번역 작업이 하나의 `GET /translator` 요청을 공유합니다. 세션이 준비되면 별도의 지연 없이 설정한 동시 요청 수(기본 4개, 1~8개)만큼 병렬로 번역합니다. Bing·Google 번역 요청이 HTTP 429로 제한되면 남은 시간이 허용하는 범위에서 `Retry-After` 값에 따라(없으면 1초 후) 한 번만 재시도합니다. 캐시 파일의 바깥 형식이 손상되면 한 번 알리고 다음 저장 때 정리합니다. 읽기에 실패한 파일은 삭제하지 않습니다.

원문과 화면 요소의 구조가 맞지 않으면 잘못된 링크를 붙이지 않고 번역문 자체의 서식으로 본문을 대체합니다. 본문 대체를 끄거나 이중 표시를 선택한 경우, 또는 번역문이 8,000바이트를 넘으면 본문 아래 카드에 표시합니다. 번역·원문 카드에서는 마크다운 서식 기호를 걷어 내되 `foo__bar`, `2 ** 3` 같은 일반 문자는 유지합니다. 코드 블록 바로 뒤에 이어지는 스포일러도 가립니다. 복사할 때는 원래 서식을 유지합니다. 멘션 등은 태그로 보일 수 있습니다. 호스트가 메시지당 첫 텍스트 노드만 추적하므로 여러 블록으로 나뉜 메시지의 나머지 블록은 원문으로 남을 수 있습니다. 512개를 넘는 스팬은 일반 텍스트로 합치며, 다른 플러그인의 `messages.set_text`가 활성화되면 변환이 실행되지 않습니다.

### 권한

`discord.messages`, `discord.messages.content`, `discord.guilds`, `discord.users`, `events.gateway`는 메시지·사용자·서버를 확인합니다. `events.lifecycle`은 백그라운드 캐시 저장 및 복귀 시 계정 확인에 사용합니다. `ui.text`, `messages.local`, `net.discord`, `discord.api`는 로컬 표시와 전송 처리에 필요합니다. `network`는 매니페스트에 지정된 번역 호스트만, `storage`와 `secrets`는 각각 일반 데이터와 API 키에 사용합니다. `commands`, `ui.insert`, `ui.message_actions`, `ui.dialogs`, `ui.toasts`, `ui.clipboard`는 명령·조작·표시·복사용이며 `internal`은 사용하지 않습니다.

## 검사·패키징·배포

```sh
astral-dev lint plugins/chat-translator
astral-dev lsp --check plugins/chat-translator/main.lua plugins/chat-translator/lib/*.lua
astral-dev test plugins/chat-translator
scripts/package.sh
```

v0.18.0 `lsp --check`가 `not inside the astral repository`로 종료될 경우 Astral v0.18.0 소스 루트에서 이 프로젝트의 Lua 파일들을 절대 경로로 지정하세요. 패키징은 Python 3과 `astral-dev`(또는 `ASTRAL_DEV` 환경 변수로 지정한 경로)를 사용해 린트·모의 테스트를 실행한 뒤 테스트와 키를 제외하고 ZIP을 만듭니다. 첫 인자로 다른 `.zip` 경로를 지정할 수 있습니다. 모의 호스트는 실제 번역 서버나 Discord에 접속하지 않습니다. 실기기에서는 권한 동의, 채널 이동, 편집·삭제, 전송 미리보기와 재시도, 오버레이 및 키보드 동작을 별도로 확인하세요.

### GitHub Pages 및 Releases

[GitHub Actions](.github/workflows/publish.yml)는 풀 리퀘스트, `main` 푸시, 수동 실행 시 SHA-256을 확인한 `astral-dev` v0.22.0으로 린트·테스트·ZIP 패키징을 검증합니다. 개발용 ZIP은 Pages와 별도로 `scripts/package.sh`가 만든 `dist/chat-translator.zip`을 GitHub Release에 첨부합니다.

`main` 푸시 또는 `main`에서 수동 실행한 경우에만 검증 후 배포합니다. GitHub Pages의 배포 소스는 **GitHub Actions**로 설정하세요. 워크플로는 테스트를 제외한 플러그인과 카탈로그, 설치 페이지를 `_site/`에 모으고 GitHub Actions 시크릿 `ASTRAL_REPO_SIGNING_KEY`에 저장된 개인 키로 카탈로그와 플러그인에 서명합니다. Astral은 카탈로그 서명(`index.toml.sig`)을 최대 512바이트로 제한하므로 Ed25519를 사용합니다. 카탈로그 서명 크기와 플러그인 서명, iOS·Android 진입점 바이트코드를 확인한 뒤 Pages에 게시합니다. `main`에는 배포용 개인 키나 서명·컴파일 결과물을 저장하지 않습니다.

### 자체 호스팅 (개인 키로 서명)

저장소 밖 안전한 키 전용 폴더에서 `astral-dev keygen <키폴더>`를 한 번만 실행합니다. `index.toml`과 테스트를 제외한 `plugins/chat-translator/`를 배포용 작업 폴더에 복사하고 `astral-dev sign --key <키폴더>/repo-signing.pem <배포폴더>`로 컴파일·서명합니다. 원본, `.luac`(플랫폼 분기 모듈은 `.ios.luac`·`.android.luac`), `signature`, `index.toml`과 `index.toml.sig`를 같은 경로 구조로 HTTPS에 게시합니다. `astral-dev link --url <index.toml의 HTTPS 주소> --public <키폴더>/repo-signing.pub --name ChatTranslator`로 추가 링크를 만듭니다. 설치 시 공개 키 지문을 확인하세요. 개인 키는 작업 트리나 공개 폴더에 넣지 마세요.

## 라이선스

[GPL-3.0-or-later](LICENSE). Sunbird ChatTranslator를 바탕으로 제작했습니다. 원작은 Rain ChatTranslator 1.0.8(MPL-2.0), Equicord/Vencord 언어 목록(© 2023 Vendicated 및 기여자, GPL-3.0-or-later), Sunbird `phoenix.d.ts`(EUPL-1.2), bryc의 `cyrb64`(public domain)를 참조했습니다. 이 포트는 `cyrb64` 대신 Astral SHA-256을 사용합니다. Discord·Astral 및 번역 서비스의 공식 제품이 아닙니다.
