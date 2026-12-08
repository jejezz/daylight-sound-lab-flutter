<p align="center">
  <img src="assets/icon/app_icon.png" width="128" alt="Daylight Sound Lab 아이콘">
</p>

<h1 align="center">Daylight Sound Lab</h1>

<p align="center">
  <b>음성 녹음을 깨끗하게 다듬는</b> 무료 오픈소스 <b>데스크톱 오디오 작업대</b> — 파형과 스펙트럼을 보며 잘 맞는 필터 조합을 찾고, 프리셋으로 저장해 여러 파일에 한 번에 겁니다.
</p>

<p align="center">
  <a href="https://github.com/jejezz/daylight-sound-lab-flutter/releases/latest"><img src="https://img.shields.io/github/v/release/jejezz/daylight-sound-lab-flutter?style=flat-square&color=4c9dff" alt="최신 릴리스"></a>
  <a href="https://github.com/jejezz/daylight-sound-lab-flutter/releases"><img src="https://img.shields.io/github/downloads/jejezz/daylight-sound-lab-flutter/total?style=flat-square&color=7c5cff" alt="다운로드"></a>
  <img src="https://img.shields.io/badge/platform-macOS%20%C2%B7%20Windows%20%C2%B7%20Linux-34d399?style=flat-square" alt="macOS · Windows · Linux">
  <img src="https://img.shields.io/badge/built%20with-Flutter-02569b?style=flat-square" alt="Flutter">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/jejezz/daylight-sound-lab-flutter?style=flat-square" alt="MIT 라이선스"></a>
</p>

<p align="center">
  <a href="README.md">English</a> · <b>한국어</b>
</p>

<p align="center">
  <img src="docs/screenshots/demo.gif" width="720" alt="Daylight Sound Lab 데모: 음성 강조 프리셋을 고르고 변경을 저장하면 잡음과 험이 사라진다">
</p>

## 기능

- **소리 속을 본다** — 확대되는 파형·스펙트로그램(선형/로그 주파수, FFT 512–16384, 창 함수 4가지), LUFS·LRA·트루 피크 음량과 클립 표시, 험과 삑 소리를 짚어 주는 구간 스펙트럼
- **다듬는다** — 노이즈 구간을 기준으로 따라가는 노이즈 억제, RNNoise 음성 노이즈 제거, 50/60 Hz를 스스로 찾는 험 제거, EQ·디에서부터 게이트·컴프레서·트루 피크 리미터까지 필터 16가지, 피크·LUFS 정규화와 페이드
- **잃지 않고 시험한다** — 재생하면서 필터를 바로 들어 보고, 저장한 변경은 모두 원본 + 설정으로 다시 만들어 기록에 쌓이며 오가며 비교할 수 있고, 다음에 파일을 열면 그대로 이어집니다
- **구간을 편집한다** — 0점 교차에 맞춘 선택으로 잘라내기·남기기·무음으로 바꾸기·무음 넣기, 앞뒤 무음 자르기와 긴 쉼 줄이기(자르기 전에 파형에서 미리 봅니다)
- **프리셋과 여러 파일 처리** — 기본 프리셋 9개(팟캐스트, 음성 강조, AI 음성 정리…)와 내 프리셋, 여러 파일에 한 번에 걸고 결과마다 음량을 확인
- **녹음·재생·내보내기** — 아무 입력 장치로 녹음, 음높이 그대로 0.5–2배 재생, WAV(16/24/32비트 float)·FLAC으로 44.1–96 kHz 내보내기
- **라이트·다크, 한국어·English** — 시스템 설정을 따르거나 설정에서 고를 수 있습니다

<p align="center">
  <img src="docs/screenshots/player.png" width="360" alt="라이트·다크 테마의 재생 화면: 다듬은 인터뷰의 파형·스펙트로그램·음량과 왼쪽의 변경 기록">
  <img src="docs/screenshots/spectrum.png" width="360" alt="말 사이 쉬는 구간의 스펙트럼: 50 Hz 험과 배음이 봉우리로 표시되어 험 제거로 넘길 수 있다">
</p>

## 설치

[**Releases**](https://github.com/jejezz/daylight-sound-lab-flutter/releases/latest)에서 받습니다.

| OS | 파일 |
|---|---|
| Windows 10/11 (x64) | `DaylightSoundLab-<버전>-windows-x64-setup.exe` |
| Linux (x64) | `DaylightSoundLab-<버전>-linux-x64.tar.gz` — 압축을 풀고 `./install.sh` 실행 (`--remove`로 제거) |
| macOS 12.0 이상 | 아직 서명된 빌드가 없습니다 — 소스에서 빌드하세요([개발](#개발) 참고) |

**Windows:** 설치 프로그램에 아직 코드 서명이 없어서 SmartScreen이 "Windows의 PC 보호" 창을 띄웁니다. **추가 정보 → 실행**을 누르세요.

릴리스마다 받은 파일을 확인할 수 있는 `SHA256SUMS.txt`가 있습니다.

읽는 형식: WAV, AIFF, CAF, FLAC, MP3, AAC/M4A(ALAC 포함), OGG Vorbis.

## 동작 방식

화면은 Flutter, 오디오 엔진은 Rust이고 [flutter_rust_bridge](https://github.com/fzyzcjy/flutter_rust_bridge)로 잇습니다. 디코더 스레드(Symphonia → 노이즈 억제 → 속도 조절 → 리샘플러)가 잠금 없는 링 버퍼를 채우고, 출력 콜백은 그것을 읽기만 합니다 — 오디오 스레드에서 잠금도 할당도 하지 않습니다. 같은 필터 체인이 미리듣기에서는 그 콜백에서, 저장할 때는 내보내기 파이프라인에서 돌아서 들은 그대로 저장됩니다. 변경은 서로 쌓지 않고 늘 원본 + 설정 한 벌이라, 한 파일에서 찾은 프리셋을 다음 파일에 걸어도 같은 결과가 나옵니다.

## 개발

Flutter(stable)와 Rust 도구([rustup](https://rustup.rs))가 필요합니다. `flutter build`가 `rust_builder/`를 거쳐 cargo를 부릅니다. Linux에서는 `libasound2-dev`도 설치하세요.

```bash
flutter pub get
flutter run -d windows   # 또는 macos, linux
cd rust && cargo test    # 엔진 테스트, 오디오 장치 없이 돈다
```

Dart에서 보이는 API는 `rust/src/api/`에 있습니다. 바꾸면 `flutter_rust_bridge_codegen generate`(2.13.0)로 바인딩을 다시 만들고 `lib/src/rust/`와 `rust/src/frb_generated.rs`를 함께 커밋합니다. 구조 설명은 [CLAUDE.md](CLAUDE.md), 1.0까지 남은 일은 [docs/TODO.md](docs/TODO.md)에 있습니다.

릴리스: `scripts/bump-version.sh patch` → 병합 → `vX.Y.Z` 태그 푸시 → 지원하는 OS마다 태그에서 `scripts/package.sh --upload vX.Y.Z`(Windows는 Git Bash) → 모두 올린 뒤 `gh release edit vX.Y.Z --draft=false`로 초안을 게시합니다. 규칙: [application-release-templates/conventions](https://github.com/jejezz/application-release-templates/tree/main/conventions).

## 크레딧

- 글꼴: [고운돋움](https://github.com/yangheeryu/Gowun-Dodum) (SIL OFL 1.1)
- 아이콘: [Icons8](https://icons8.com)
- 음성 노이즈 제거: [RNNoise](https://github.com/xiph/rnnoise)의 Rust 포트 [nnnoiseless](https://github.com/jneem/nnnoiseless) (BSD-3-Clause)

## 라이선스

[MIT](LICENSE) © 2026 Jongyun Ahn

오디오 엔진은 [Symphonia](https://github.com/pdeljanov/Symphonia)(MPL-2.0, 고치지 않고 사용)와 MIT·Apache-2.0 등의 Rust 크레이트를 씁니다. 원문과 소스 위치는 앱의 **정보 → 오픈소스 라이선스**에 있습니다(`tool/licenses/rust_licenses.py`로 생성). 번들 글꼴: [고운돋움](https://github.com/yangheeryu/Gowun-Dodum)(SIL OFL 1.1). UI 아이콘: [Phosphor Icons](https://phosphoricons.com)(MIT).
