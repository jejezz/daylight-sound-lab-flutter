릴리스·버전·패키징·정보 창·아이콘·라이선스·UI/UX·글꼴·언어·테마는
https://github.com/jejezz/application-release-templates/tree/main/conventions
규약을 따른다. 이 앱에 적용된 규약 버전: conventions-v1

# Daylight Sound Lab

재생·녹음부터 파형·스펙트럼 분석, 포맷·샘플레이트 변환, 효과 처리까지 다루는 데스크톱 오디오 작업대.
대상 플랫폼: macOS, Windows, Linux.

- 표시 이름 `Daylight Sound Lab`, 패키지 `daylight_sound_lab`, 식별자 `art.zoomon.daylightsoundlab`
  (macOS Debug 빌드는 `.dev`가 붙는다).
- 구조: 화면은 Flutter, 오디오 엔진(재생·녹음·디코딩·DSP)은 Rust로 만들어 FFI로 붙인다
  (flutter_rust_bridge + cpal·symphonia·rubato 예정, 아직 없음). 오디오 콜백 안에서는 할당·락·Dart 호출을 하지 않는다.
- **메인 화면(`lib/home/home_screen.dart`)은 항상 Drop Zone(위) + History(아래, 지우기 버튼)로 구성한다.** History가
  비어 있어도 칸과 제목 줄은 남긴다. 창 전체가 드롭 영역이고 ⌘O/Ctrl+O로 연다. History(`lib/home/file_history.dart`,
  설정 키 `file_history`, 최신순 최대 50줄)는 사라진 파일도 "파일 없음"으로 남기며, 지우기는 확인 창 없이 스낵바
  [되돌리기]를 준다. 분석·재생 화면이 생기면 `_HomeScreenState._open`에서 넘긴다.
- 렌더링은 Impeller를 끄고 Skia를 쓴다: Windows `windows/runner/main.cpp`의
  `set_impeller_switch(Disabled)`, macOS `Info.plist`의 `FLTEnableImpeller = false`. Linux는 Flutter 기본(Skia).
  daylight-notebook에서 Impeller가 Windows 시작을 약 1.3초 늦추고 macOS 한글 글리프 아틀라스로 메모리를 더 썼기 때문이다.
  Flutter를 올릴 때마다 다시 확인한다.
- 글꼴은 고운돋움(`assets/fonts/GowunDodum-Regular.ttf`, KS X 1001 서브셋, OFL). 파일 이름·경로 등 사용자 콘텐츠는
  `AppFonts.userContent`(시스템 글꼴)로 표시한다.
- UI 아이콘은 Phosphor Duotone만 쓴다: `AppIcon(AppIcons.…)`. 아이콘을 더하려면 `tool/icon/phosphor.json`에 한 줄을 넣고
  `python tool/icon/phosphor_icons.py`를 다시 실행한다 (`lib/theme/app_icons.dart`는 손으로 고치지 않는다). `Icons.`는 쓰지 않는다.
- 앱 아이콘 글리프(`assets/icon/source_glyph.png`)는 Pillow로 그린 **임시 파형 글리프**다. Icons8 글리프로 바꾼 뒤
  `python tool/icon/generate_icons.py <icons8-grinning-cat-1024.png>`를 다시 실행한다(고양이 원본은 templates 저장소
  `common/tool/icon/`에 있고 이 저장소에는 두지 않는다). 판 hue는 111로 고정했다(`assets/icon/cat.json`) — 앱이 많아져
  20° 떨어진 hue가 없어, 가장 넓은 빈 구간의 가운데(notes2hub 98°와 daylight-broom 124° 사이)를 골랐다.
- macOS 마이크: `NSMicrophoneUsageDescription`(Info.plist)과 `com.apple.security.device.audio-input`(entitlements)을 넣어 두었다.
  샌드박스는 규약대로 끈다.
- 릴리스는 지금 Windows·Linux만 만든다. macOS 빌드(`release.yml`의 `build-macos`)는 서명 시크릿이 없어 저장소 변수
  `BUILD_MACOS=true`일 때만 돈다. 시크릿을 등록하면 변수를 켜고 `.github/release-notes-header.md`에 macOS 줄을 되살린다.
- `window_manager ^0.5.2`, `screen_retriever ^0.2.2`로 고정한다. 더 새 버전은 공통 코드(`lib/window/`)의 API와 맞지 않는다.
