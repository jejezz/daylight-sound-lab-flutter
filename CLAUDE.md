릴리스·버전·패키징·정보 창·아이콘·라이선스·UI/UX·글꼴·언어·테마는
https://github.com/jejezz/application-release-templates/tree/main/conventions
규약을 따른다. 이 앱에 적용된 규약 버전: conventions-v1

# Daylight Sound Lab

재생·녹음부터 파형·스펙트럼 분석, 포맷·샘플레이트 변환, 효과 처리까지 다루는 데스크톱 오디오 작업대.
대상 플랫폼: macOS, Windows, Linux.
**기능 동결 중 (1.0 준비):** `docs/TODO.md`의 "1.0 전에 할 것"(직접 써 보며 나온 버그·불편, 긴 파일·경계 상황, 단축키 표,
배포 범위)만 한다. 새 기능 후보와 더 넣을 수 있는 소리 다듬기 기술은 같은 문서의 "1.0 이후"에 있다
(고르면 그 항목을 지우고 여기에 실제 구조를 적는다).

- 표시 이름 `Daylight Sound Lab`, 패키지 `daylight_sound_lab`, 식별자 `art.zoomon.daylightsoundlab`
  (macOS Debug 빌드는 `.dev`가 붙는다).
- 구조: 화면은 Flutter, 오디오 엔진은 Rust(`rust/`, 크레이트 `sound_lab_engine`)이고 flutter_rust_bridge 2.13.0으로 붙인다.
  빌드는 `rust_builder/`(cargokit)가 `flutter build` 안에서 cargo를 부른다.
  - Dart에 보이는 API는 `rust/src/api/` 뿐이다(`api/player.rs`의 `AudioPlayer`). 바꾸면
    `flutter_rust_bridge_codegen generate`로 `lib/src/rust/`와 `rust/src/frb_generated.rs`를 다시 만들어 함께 커밋한다
    (`cargo install flutter_rust_bridge_codegen --version 2.13.0`, pubspec의 `flutter_rust_bridge`와 같은 버전).
  - 재생: `rust/src/engine/` — 디코더 스레드(symphonia 0.6 → 스테레오 → rubato 5 리샘플) → rtrb 링 버퍼(0.5초) →
    cpal 0.18 출력 콜백. 콜백은 링 버퍼와 원자 변수만 만진다(할당·락·Dart 호출 없음). 탐색은 세대 번호로 콜백이
    버퍼를 비운 뒤 디코더가 정확한 위치(SeekMode::Accurate + 앞 프레임 버림)에서 다시 채운다.
  - 재생 속도: `rust/src/engine/stretch.rs`의 `Stretcher`(WSOLA, 음높이 그대로 0.5–2배). 디코더 스레드에서 노이즈 감소 뒤·리샘플 앞에
    건다(1배면 없다). 40 ms Hann 조각을 반씩 겹쳐 잇고, k번째 조각은 입력 k × 20 ms × 속도 근처 ±12 ms에서 앞 조각 뒤쪽 절반과 가장
    닮은 곳(두 채널 합의 정규화 상호상관, 4칸 간격 → ±3칸)을 고른다. 출력 프레임 t = 입력 t × 속도라 지연이 없고, 위치 표시는
    `Shared.speed_bits`로 내보낸 프레임 × 속도다(반복 구간의 출력 길이도 ÷ 속도). 끝에서는 무음을 밀어 내보내고 길이를 입력 ÷ 속도로
    자른다. API `AudioPlayer.set_speed(speed)`(`Command::Speed` → 지금 위치에서 다시 채워 잠깐 끊긴다), Dart `PlaybackSession.setSpeed`.
    화면: 조작 줄 오른쪽 음량 앞의 `SpeedMenu`(`lib/player/speed_menu.dart`, `kSpeedSteps` 0.5·0.75·1·1.25·1.5·1.75·2, 1배가 아니면 주색)와
    [ / ] 키. 재생에만 걸고(내보내기·[변경 저장]에는 없다) 저장하지 않으며, 칸을 바꿔도 이어 간다.
  - 파형: `rust/src/engine/waveform.rs`가 파일을 끝까지 디코딩해 256프레임마다 최솟값·최댓값 피크를 만든다
    (`compute_waveform`, 재생과 따로 돌고 Dart에서는 `Future`). 화면은 `Waveform.columns(폭)`으로 픽셀 폭에 맞춰
    다시 묶어 그린다(`lib/player/waveform_view.dart`). 계산하는 동안은 같은 높이의 자리표시, 실패하면 탐색 막대로 바뀐다
    — 재생은 파형을 기다리지 않는다. 확대·스크롤을 넣을 때는 이 피크를 더 고운 단계로 쓰고, 더 고운 단계가 필요하면
    `FRAMES_PER_PEAK`를 나눠 여러 단계(mipmap)로 늘린다.
  - 파형 L/R 따로 보기: 같은 읽기에서 채널별 피크도 잰다(`waveform.rs`의 `ChannelPeaks` — 스테레오 이상이면 앞 두 채널의 최솟값·최댓값 네 배열,
    모노는 비어 있다; `compute_range`도 같다 → API `EnginePeaks.left_*`·`right_*`·`EngineWaveRange.left_*`·`right_*` → Dart `Waveform.channels`·
    `WaveformDetail.channels`(`ChannelPeaks`), 모노면 null). 합친 `mins`·`maxs`(두 채널 바깥 끝)는 그대로다. 스테레오 파일은 **처음부터 나눠 보이고**(모노는 늘 한 줄)
    파형 머리줄의 [좌·우 채널 따로 보기·합쳐 보기] 단추(`channelSplitToggle`, `_splitChannels` 기본 true, 저장하지 않는다)로 합쳐 볼 수 있다. 나누면 파형 높이를 위(L)·아래(R) 절반으로 나눠
    각각 가운데 선과 ±1/배율 눈금(`AmplitudeGutter(split:)`)을 가진다. 재생선·선택·확대·진폭 배율은 둘이 같이 쓴다. 스펙트로그램·음량 정보는
    그대로 합친 값이다.
  - 스펙트로그램: `rust/src/engine/spectrogram.rs`가 파형처럼 파일을 끝까지 디코딩해(`compute_spectrogram`, 재생과 따로,
    Dart에서는 `Future`) 모노로 섞고 Hann 창 2048(realfft)로 약 1600칸(간격 = 길이÷1600, 최소 256프레임)을 FFT한다.
    크기는 dBFS를 -120..0 → u8로 담은 격자(`data[칸*bins+b]`)다. 대비는 화면이 정한다 — `lib/player/spectrogram.dart`가
    상위 0.1% 값을 위쪽 끝으로 잡아 그 아래 80 dB를 색으로 입히므로 작은 소리의 파일도 보인다
    (위쪽 끝은 −50 dBFS 아래로 내려가지 않는다 — `minTopDb`; 무음에 가까운 파일이 온통 밝게 칠해지지 않고 어둡게 보인다).
    `lib/player/spectrogram_view.dart`가 파형 아래에 같은 재생선·눌러 이동으로 그린다(가로 시간, 세로 주파수, 눈금은 Hz).
    전체 격자는 늘 Hann 2048이다 (간격이 창보다 길면 사이는 건너뛴다).
  - 스펙트로그램 설정(`lib/player/spectrogram_options.dart`의 `SpectrogramOptions`, 설정 키 `spectrogram_options`, 앱이 main에서
    만들어 홈 → 재생 화면으로 넘긴다): 주파수 축 선형/로그(머리줄의 [선형|로그] 단추), FFT 크기 자동/512–16384와 창 함수
    Hann·Hamming·Blackman-Harris·사각(톱니 메뉴, 엔진 `spectrogram::Window`, API `compute_spectrogram_range(window:)`).
    자동이 아니거나 Hann이 아니면 전체 보기에서도 보이는 범위를 다시 잰다(`customAnalysis`).
    로그 축은 `ViewRange`가 맡는다: 주파수 축은 **축 좌표 u(0..1)** 이고 `hzAt(u)`·`uAt(hz)`로 바꾼다(로그는 20 Hz..나이퀴스트).
    확대·이동은 u에서 하므로 로그에서는 옥타브 단위로 움직이고, 축을 바꾸면 보던 Hz 범위를 지킨다(`setFreqScale`).
    로그 그림은 격자를 줄마다 다시 놓아 만든다(`gridToImageRows`, 이웃 칸 보간; 전체는 512줄). FFT 자동 길이는 `freqResolutionZoom`
    (보이는 범위 가운데의 Hz/높이를 나이퀴스트에 견준 값 — 선형이면 `freqZoom`과 같고 로그 전체 보기는 약 4.7 → 8192)로 고른다.
    눈금은 `freqTickValues`(로그는 1-2-5 × 10^k, 좁으면 고른 간격)이고 왼쪽 칸 글자는 겹치면 건너뛴다.
  - 구간 스펙트럼: 선택 막대의 스펙트럼 단추(`selectionSpectrum`) → `lib/player/spectrum_dialog.dart`의 창. 엔진
    `rust/src/engine/spectrum.rs`(API `measure_spectrum(path, start_sec, span_sec)`, **지금 칸의 파일** `_workPath`)가 구간을 Hann 창
    (50% 겹친 창이 8개 넘게 들어가는 가장 긴 2의 거듭제곱, 1024..16384 — 창 하나의 잡음은 아무 데나 10 dB쯤 솟는다)로 두 채널
    전력을 평균해 dB(진폭 1 사인 = 0 dB)와 봉우리를 준다 — 20 Hz..0.95 나이퀴스트에서 ±2칸 최댓값이 주변(±1/6 옥타브, 가운데 ±1/24 뺌;
    낮은 곳은 뺀 칸보다 8칸 더) 가운데 값보다 `min_prominence`(17/√창 수, 적어도 6 dB) 넘게 솟은 곳, 최댓값 −70 dB 위,
    포물선 보간, 솟은 정도순으로 1/12 옥타브 안에 겹치지 않게 8개까지. 1024프레임보다 짧으면 오류. 화면(`lib/player/spectrum.dart`의
    `AverageSpectrum`)은 로그 축 20 Hz..나이퀴스트에 칸마다 최댓값(`columns`)으로 곡선을 그리고 봉우리 칩·읽기값을 보인다. 곡선을 누르면
    그 주파수(10 px 안의 봉우리로 맞춤)를 고르고 [노치로 깎기]·[EQ 밴드로 −6 dB]·[험 제거 기본음으로]로 넘긴다 — 그 필터의 주파수 범위
    (노치 20–2000, 피킹 50–12000, 험 40–70 Hz) 밖이면 막힌다. `applySpectrumTarget`이 주파수(피킹은 이득 −6 dB도)를 넣고 단계를 켠 뒤
    필터 독을 펼친다(Q·다른 값은 그대로). 미리듣기로 듣고 [변경 저장]으로 파일에 넣는다. 말소리가 섞인 긴 구간의 평균에서는
    험이 묻히므로 쉬는 곳을 고르라고 안내한다.
  - 파형 세로(진폭) 확대: `ViewRange.ampZoom`(1–64배, `reset`에 포함), 파형 머리줄의 진폭 단추 묶음(`AmpZoomGroup`)과
    파형 위 Alt+휠. 왼쪽 눈금은 ±1/배율, 넘치는 값은 가장자리에서 자른다.
  - `PaneHeader`의 단추 묶음은 좁으면 옆으로 밀린다(가로 스크롤) — 넘치지 않는다.
  - 확대(Zoom): 파형·스펙트로그램은 `lib/player/view_range.dart`의 `ViewRange` 하나를 같이 본다 — 시간 축 `[start, start+span]`
    (파일 전체 0..1, 배율 = 1/span, **1.0이 가장 멀리 본 것**, 가장 가까이는 약 48프레임)과 주파수 축 `[freqLo, freqHi]`
    (0 Hz..나이퀴스트 0..1, 최대 128배). 조작은 `zoom_surface.dart`: 휠 = 시간 확대(가리킨 지점 고정), Shift+휠 = 이동,
    Alt+휠 = 주파수 확대(+Shift 이동), 트랙패드 모으기·밀기, 눌러서 이동은 확대 범위 기준. 도구 모음·눈금자·스크롤 막대는
    `zoom_controls.dart`, 눈금 계산은 `axis_ticks.dart`. 화면 구성은 테두리 있는 분석 카드 하나(`AnalysisCard`, 마우스를 올리면 테두리가 강조된다): 파형 머리줄(시간 확대 단추·따라가기) →
    시간 눈금자 → 파형(왼쪽 진폭 눈금 칸) → 스펙트로그램 머리줄(주파수 확대 단추) → 스펙트로그램(왼쪽 Hz 눈금 칸) → 스크롤 막대.
    눈금 칸 폭은 `kGutterWidth`이고 눈금자·스크롤 막대도 그만큼 비워 줄을 맞춘다. 그림 위에 올리면 오른쪽 아래에 조작 안내가 뜬다.
    재생 위치가 화면 오른쪽 끝을 넘어가면 다음 화면으로 넘긴다(따라가기).
    창 폭·높이는 다 쓴다(높이 600 이상이면 파형:스펙트로그램 = 2:3으로 남는 높이를 나눠 쓰고, 낮으면 고정 높이 + 스크롤).
    파형·스펙트로그램 사이의 손잡이(`paneSplitter`, 위아래로 끈다, 두 번 누르면 처음대로, 저장하지 않는다)로 나눔을 바꾼다 —
    넉넉한 창은 파형 몫 `_waveShare`(기본 0.4, 스테레오를 나눠 보이면 0.5), 낮은 창은 파형 고정 높이 `_waveHeight`(기본 110, 나눠 보이면 200).
    최소 높이는 스펙트로그램 80 px, 파형 80 px(나눠 보이면 120 px).
    **확대하면 그 구간만 엔진에 다시 잰다** (`compute_waveform_range`, `compute_spectrogram_range`, 시간은 초 f64): 파형은 화소당
    프레임이 피크 간격(256)보다 촘촘해지면, 스펙트로그램은 계산해 둔 칸이 화소보다 드물어지거나 주파수 2배 이상이면 요청한다.
    보이는 범위 앞뒤·위아래 반 화면씩 더 재서(밀어도 다시 안 잰다) 손을 뗀 뒤 180 ms 뒤에 한 번 부르고, 오는 동안은 기존 격자를
    늘려 그린다. 스펙트로그램 FFT 창은 주파수 배율에 따라 2048→16384로 길어진다(`SpectrogramView.fftFor`). 파형은 칸이 화소보다
    2배 넘게 드물면(프레임 단위) 샘플을 선으로 잇고 점을 찍는다. 가리킨 곳에는 시간(·주파수·dB) 읽기값이 뜬다.
    구간 선택: Shift+끌기(`zoom_surface.dart`, 누른 지점이 시작점)로 `lib/player/selection.dart`의 `SelectionRange`(0..1 비율)를 정하고
    두 그림에 옅게 칠한다. 카드 아래 `SelectionBar`에서 구간 재생·반복(`PlaybackSession.setLoop`/`clearLoop` → `Player::set_loop`: 디코더 스레드가
    구간 끝 프레임에서 덩어리를 자르고 바로 시작 프레임으로 `seek_frame`하며 링 버퍼·리샘플러·노이즈 감소 상태는 그대로 이어 가
    프레임 단위로 정확하고 버퍼가 비지 않는 한 끊기지 않는다. 위치 표시는 `Shared.loop_wrap_at`·`loop_out_len`으로 되감기를
    따라간다. 켜거나 구간을 바꿀 때는 지금 위치(구간 밖이면 시작)에서 버퍼를 다시 채워 잠깐 끊기므로 화면은 구간 끝을 끄는
    동안 150 ms 디바운스로 한 번만 보낸다)·"노이즈로 사용"(`compute_noise_profile_range` → 그 구간의 창 전체 평균 전력, 한 창(1024프레임)보다 짧거나 무음이면
    오류)·해제. 노이즈 기준이 선택 구간이면 필터 독의 노이즈 억제 줄 아래에 "선택한 구간 기준 [자동으로]"가 뜬다(이때 독을 펼친다).
    구간 끝은 Shift 없이 끌어 조절한다(`zoom_surface.dart`의 `edgeGrab` 8 px 안이면 잡히고 커서가 바뀌며, 반대쪽 끝을 고정하고 끌기라 넘기면 순서가 바뀐다; 양 끝 위쪽에 손잡이를 그린다).
    0점 교차 맞춤: 끌기를 마치면(`ZoomSurface.onSelectionDone`) 양 끝을 가까운 0점 교차로 옮긴다(`SelectionRange.snap`, 기본 켬,
    `SelectionBar`의 자석 단추, 저장하지 않는다). 엔진 `rust/src/engine/zero_cross.rs`(API `nearest_zero_crossing(path, sec)`)가
    앞뒤 20 ms를 디코딩해 채널 평균에서 올라가는 교차를 먼저, 없으면 내려가는 교차를 찾고 두 프레임 중 |값|이 작은 쪽을 준다
    (다시 맞춰도 그대로; 교차가 없으면 그대로). 답이 오기 전에 다시 끌면 옛 답은 버린다(`_snapSerial`).
    반복 구간은 이 프레임을 지키려고 초(f64)로 넘긴다(`set_loop(start_sec, end_sec)`, 화면은 마이크로초 `Duration`).
  - 내보내기: 컨트롤 줄 왼쪽 [내보내기] → 창(`lib/player/export_dialog.dart`: 범위 전체/선택 구간 · 형식 WAV/FLAC · 비트 수
    WAV 16/24/32-float·FLAC 16/24 · 샘플레이트 원본/44.1/48/96 kHz · 노이즈 감소 적용) → 운영체제 저장 창(`file_selector`,
    `PlayerScreen.pickSavePath`로 테스트에서 바꾼다) → `ExportJob.run`(`rust/src/api/player.rs`, 이벤트 스트림 `EngineExportEvent`:
    진행률 → Done/Cancelled/Failed 중 하나) → `export::export`(`rust/src/engine/export.rs`). Dart는 `AudioEngine.exportAudio`가
    곧바로 돌려주는 `ExportTask`(`progress`·`result`·`cancel()`)로 받는다. 진행 중에는 도구 줄의 단추가 "내보내는 중… N% [중지]"로
    바뀌고, 화면을 떠나면 자동으로 취소한다. 재생은 계속된다.
    파이프라인: `Source` 디코드 → (노이즈 감소 `Denoiser`) → (필터 `Chain`) → (이펙트 `Post`: 정규화 이득 + 페이드) →
    (샘플레이트 변환 `Resampler`) → 싱크(`WavSink`·`FlacSink`). 정규화하거나 길이를 모르는데 페이드 아웃이 있으면 먼저 한 번
    끝까지 재고(진행률 0..0.5) 다시 읽어 쓴다(0.5..1). 모노는
    모노로, 그 밖은 스테레오(앞 두 채널). 16비트는 TPDF 디더, 24비트는 16비트 원본이 그대로 보존되고, WAV 32비트는 float(fmt 18 +
    fact). 샘플레이트 변환은 재생과 같은 rubato sinc이고 앞머리 지연(`Resampler::delay`)을 잘라 시작을 맞추고 끝은 무음을 먹여
    뽑은 뒤 `입력프레임×비율`로 자른다(1프레임 안팎 오차가 남는다). FLAC은 flacenc(Apache-2.0)로 4096프레임 블록씩 인코딩해 메모리에는
    압축된 프레임만 쌓고, 끝에서 최소 블록 크기를 고정값으로 되돌린다(`add_frame`이 마지막 짧은 블록으로 줄여 놓으면 symphonia가
    가변 스트림으로 보고 열지 못한다). `<목적지>.partial`에 쓰고 끝나면 이름을 바꿔 실패·취소해도 반쯤 쓴 파일이나 기존 파일
    손상이 없다. WAV는 4 GiB를 넘으면 오류(RF64 없음). 원본 위에는 덮어쓰지 않는다. MP3·AAC 인코더는 없다(LGPL·특허 — 정적 링크
    규칙상 넣지 않는다).
  - 구간 편집: 변경본은 **원본 + 구간 목록 + 필터 설정**이다(원본·앞 칸은 그대로, 새 칸이 기록 맨 뒤에 붙는다). 구간 목록은
    `lib/player/timeline.dart`의 `Timeline`(원본 프레임 `[start, end)` 또는 무음 N프레임의 목록, 끝을 모르는 구간은 맨 뒤에만;
    `cut`·`keep`·`silence`·`insertSilence`는 **지금 칸의 시간**으로 받아 원본 프레임으로 바꾼다 — 몇 번을 잘라도 엔진은 원본에서
    한 번에 읽는다; 이어지는 구간·무음은 합친다). 칸에만 두고(`EditEntry.timeline`) 프리셋에는 넣지 않는다(자르기는 그 파일에만
    맞는다). 보관함 `edits.timeline`(JSON, 스키마 3)·묶음 `manifest.json`의 칸 `timeline`(판 1에 더한 선택 필드).
    화면: 선택 막대와 조작 줄([내보내기] 옆, 좁으면 아이콘만)의 "구간 편집" 메뉴(`lib/player/segment_edit.dart`) — 잘라내기(Delete)·
    선택 구간만 남기기·무음으로 바꾸기·무음 넣기…(선택 시작, 없으면 재생 위치; 0.01–600초). 편집하면 **지금 칸의 필터 설정·노이즈
    억제 그대로** 새 구간 목록으로 원본에서 다시 만들고(`_editSegments` → `_bake`), [변경 저장]·노이즈 다시 만들기는 지금 칸의
    구간 목록을 지킨다. 길이가 바뀌면 `_switchSession`이 보는 범위(`ViewRange`)와 선택을 버린다. 미리듣기는 원본에 거는 것이라
    시간 축이 어긋나므로, 구간을 편집한 칸에서 켜면 "원본 + 구간 목록"만 건 사본을 임시 폴더에 한 번 만들어(`_bases`, `_makeBase`)
    그 위에 독의 설정을 건다. "노이즈로 사용"은 고른 곳을 원본 위치로 바꿔(`longestSourceIn`, 여러 조각이면 가장 긴 것) 원본에서 잰다.
    엔진 `rust/src/engine/timeline.rs`의 `TimelineReader`가 내보내기 파이프라인 맨 앞(`export.rs`의 `Input`)에서 목록대로 읽는다
    (API `ExportJob.run(timeline: Vec<EngineSegment>)`, 이때 범위는 늘 전체). 이음매는 5 ms 등전력 크로스페이드(앞 구간을 끝에서 반만큼
    더, 뒤 구간을 반만큼 앞서 읽어 겹친다 — 길이는 구간 합 그대로, 짧은 구간은 1/4까지), 무음과 맞닿은 쪽은 같은 길이로 줄이고 키운다.
    파일이 예상보다 짧으면 무음으로 채워 길이를 지킨다.
    무음 정리(같은 메뉴의 아래 칸, 선택 없이 파일 전체): 앞뒤 무음 자르기(소리 쪽에 여백, 기본 0.1초)와 긴 무음 줄이기(기본 1초 넘는
    무음을 0.5초로 — 가운데를 잘라 앞뒤 반씩 남긴다), 문턱 기본 −45 dBFS(`SilenceParams`, 화면에 있는 동안만 기억). 엔진
    `rust/src/engine/silence.rs`(API `find_silences(path, threshold_db, min_sec)`)가 **지금 칸의 파일**을 끝까지 읽어 10 ms 블록 RMS
    (큰 채널)가 문턱 아래로 이어지는 구간과 실제 프레임 수를 준다 — 지금 칸의 파일은 구간 목록과 시간이 같아 그 프레임이 곧 지금 시간이고,
    필터·정규화가 걸린 소리 그대로 잰다. 찾은 구간은 `trimSilenceCuts`·`shortenSilenceCuts`(`timeline.dart`)로 자를 곳이 되고
    `Timeline.closedAt(실제 길이)`로 끝을 닫은 뒤 `cutAll`로 **한 번의 편집**(칸 하나)이 된다. 다 무음이면 "남는 소리가 없어요".
    바로 자르지 않는다: 찾은 곳을 파형·스펙트로그램에 붉은 빗금으로 칠하고(`ZoomSurface.cutMarks`, 화면에서 좁아도 2 px) 카드 아래
    `CutPreviewBar`(`lib/player/cut_preview.dart`의 `PendingCuts`)가 몇 군데·몇 초 줄어드는지와 [◀ ▶](그 자를 곳이 보이게 옮기고, 화면의 2%보다
    좁으면 앞뒤 2초가 보이게 확대해, 1초 앞부터 듣도록 재생 위치를 옮긴다)·[취소]·[자르기]를 보인다. [자르기]를 눌러야 새 칸을 만든다.
    다른 칸으로 가거나 다른 구간 편집을 하면 미리보기는 버린다. 그림이 없으면(분석 실패) 바로 자른다.
    문턱을 고르기 쉽게 창 위에 지금 칸 소리의 음량 분포(바닥 잡음 = 10 ms 블록 RMS 하위 10%, 보통 소리 = 가운데 값, 디지털 무음 제외)와
    [권장 넣기]를 보인다. 이 값은 **파일을 열 때 파형을 재는 같은 읽기**에서 함께 잰다(`waveform.rs`의 `Levels` → `EnginePeaks.floor_db`·
    `median_db` → `Waveform.floorDb`·`medianDb`, 칸마다 파형과 함께 캐시) — 창을 열 때 다시 읽지 않는다. 권장 문턱은
    `suggestedSilenceThreshold`(바닥 + 6 dB, 단 보통 소리 − 10 dB까지, −90..−10)이고, 문턱을 한 번 정하기 전에는 창이 이 값으로 시작한다.
    엔진에는 늘 짧은 무음까지(0.01초) 찾게 하고 Dart가 고른다. 자를 것이 없으면 이유를 기능별로 알린다 — 앞뒤 자르기는 "맨 앞·뒤에
    문턱보다 조용한 곳이 없다(중간은 긴 무음 줄이기로)", 줄이기는 "기준 길이 넘게 이어지는 곳이 없다(가장 긴 곳 N초)". 바닥 잡음은
    가장 조용한 10%라 문턱이 그보다 높아도 무음이 맨 앞·뒤에 없거나 말 사이에 짧게 흩어져 있으면 자를 것이 없다.
  - 음량 정보: `rust/src/engine/stats.rs`의 `Analyzer`(= `loudness.rs`의 `Meter` + 트루 피크 + 클립). **파일 전체 값은 파형을 재는 같은
    읽기에서 잰다**(`waveform.rs` → `EnginePeaks.loudness` → `Waveform.loudness`, 칸마다 파형과 함께 캐시). 값: 통합 LUFS,
    순간(0.4 s)·단기(3 s) 최대, LRA(EBU Tech 3342: 100 ms마다 단기 음량, 절대 −70·상대 −20 LU 게이트, 95% − 10%), 샘플 피크,
    트루 피크(`TruePeak` — 보간은 `Interpolator`: 48 kHz 이하 4배·96 kHz 이하 2배 오버샘플링, 위상당 16탭 Blackman sinc, 보간값은
    마지막 프레임보다 8프레임(`Interpolator::DELAY`) 늦다; 리미터도 같은 보간기를 쓴다. 덩어리의 최댓값 × 필터 |계수| 합이 지금
    최댓값을 못 넘으면 건너뛴다), 클립(한 채널 |값| ≥ 0.999가 3샘플 넘게, 10 ms 안은 합침; 위치는 파일 프레임, 최대 5000개).
    선택 구간은 API `measure_loudness(path, start_sec, span_sec)`가 그 구간만 읽는다.
    화면 `lib/player/loudness_info.dart`의 `LoudnessBar`: 분석 카드의 스크롤 막대 아래 한 줄(좁으면 가로 스크롤, 값마다 툴팁),
    트루 피크 > −1 dBTP는 주황, 클립이 있으면 붉게 + [◀ n/N ▶](`_goToClip` → `_reveal`: 화면에 보이게 옮기고 1초 앞에서 듣기 —
    무음 정리 미리보기와 같은 함수). 클립 위치는 파형 위에 붉은 세모·세로선(`ZoomSurface.clipMarks`, 파일 전체 값).
    선택이 있으면 선택 구간 값을 보인다(`_measureSelection`: 손을 떼고 300 ms 뒤, 지금 칸의 파일 `_workPath`에서; 반복·0점 맞춤처럼
    구간이 그대로인 알림은 다시 재지 않는다). 파형 머리줄의 계기 단추(`loudnessToggle`)로 줄과 클립 표시를 숨긴다(저장하지 않는다).
  - 필터(DSP): `rust/src/engine/filters.rs`. 스테레오 인터리브 f32를 제자리에서 처리하는 `Effect`와 쌓는 `Chain`(`Stage` 목록).
    주파수 제어는 `Biquad`(RBJ cookbook, f64 상태, 채널별 독립): 하이패스·로우패스는 버터워스 2·4·6·8차(12 dB/옥타브×차수/2),
    밴드패스(중심 0 dB)·노치(험 제거)·피킹 EQ(±48 dB)·로우/하이 셸프(Q 1/√2, 모서리에서 이득의 절반, ±24 dB)·틸트 EQ(같은
    주파수의 로우 셸프 −g/2 + 하이 셸프 +g/2, 축에서 0 dB). `DcBlocker`는 한 극 하이패스(2 Hz, `y = x − x₁ + R·y₁`; 화면에는 값이 없어
    `FilterStage.summary`가 빈 문자열이고 이름은 `stageLabel`로 붙인다). `DeEsser`는 2차 하이패스로 [freq] 위를 검출해(두 채널 큰 값,
    어택 1 ms·릴리스 60 ms) 문턱을 넘은 만큼(최대 reduction) 같은 주파수의 하이 셸프를 내린다(16프레임마다 계수 갱신; 넘지 않으면
    계수가 항등이라 그대로) — 떼어 낸 대역을 빼는 방식은 모서리에서 위상이 돌아 거의 줄지 않아 쓰지 않는다.
    배음 험 제거(`Biquad::hum`, `Stage::HumRemove{base, harmonics, q}`, Dart `FilterKind.humRemove`의 freq·harmonics·q, 배음 수는
    `EngineFilterStage.order` 칸으로 보낸다): 기본 주파수와 그 배음마다 같은 Q의 노치(나이퀴스트 0.95 넘는 배음은 뺀다); 기본 프리셋 "험 제거
    50/60 Hz"가 이것을 쓴다(8배음, Q 30). 독의 [자동으로 찾기](`_HumDetect` → `FiltersSection.onDetectHum` → `AudioEngine.detectHum(원본)`)는
    `rust/src/engine/hum.rs`(API `detect_hum(path) -> Option<f64>`)가 앞쪽 최대 60초를 모노로 읽어 두 단계로 찾는다.
    ① 짧은 창(약 0.37초, 3/4 겹침)마다 스펙트럼을 내고 칸마다 하위 20% 값을 잡아 "조용한 스펙트럼"을 만든다(말소리·음악이 쉬는
    순간의 바닥 — 긴 평균은 말소리 번짐에 묻힌다). 47–53·57–63 Hz를 0.05 Hz씩 훑어 8배음 자리(±1칸 최댓값)가 주변(±12 Hz, 가운데 ±4 Hz 뺌)
    가운데 값보다 솟은 dB 합이 가장 큰 곳을 고른다 — 배음 둘이 6 dB 넘게(또는 하나가 15 dB 넘게) 솟고 1·2배음 중 하나가 6 dB 넘어야 답.
    ② 약 0.1 Hz 분해능의 긴 평균 스펙트럼에서 솟은 배음마다 ±(0.5 + 1.2k) Hz 안의 봉우리를 찾아(주변 ±3 Hz보다 6 dB 넘게) 포물선 보간하고
    봉우리 Hz ÷ k가 가장 많은 다른 배음과 0.1 Hz 안에서 맞는 배음을 기준으로 그와 맞는 배음만 남겨(넓게 찾다 말소리 봉우리를 잡은 배음은 빠진다)
    f0 = Σ봉우리 Hz ÷ Σk, 0.01 Hz로 반올림한다. 아니면 None. Hz 표기는 100 Hz 아래에서 소수 한 자리.
    노이즈 게이트/익스팬더(`Gate`·`GateSpec`, `Stage::Gate`, Dart `FilterKind.gate`): 두 채널 큰 값의 피크 추종기(즉시 올라가고 20 ms로
    내려옴)가 문턱 아래이고 hold가 지나면 `min(reduction, (문턱 − 레벨)·(ratio − 1))` dB를 줄인다. 이득은 dB에서 attack(열림)·release(닫힘)로
    움직인다. 미리 보기 없음(지연 0). 비율 표기는 "1:4"(`ParamUnit.expandRatio`), 최대 감소는 `reduction_db`, hold는 `hold_ms` 칸.
    AI 음성 노이즈 제거(`rust/src/engine/ai_denoise.rs`의 `AiDenoise`, `Stage::AiDenoise{amount}`, Dart `FilterKind.aiDenoise`의 'amount' %):
    nnnoiseless 0.5(RNNoise의 Rust 포트, BSD-3, 가중치 내장, `default-features = false`)를 필터 단계로 건다 — 프로파일이 필요 없고 말소리만
    남긴다(음악에는 안 맞는다; 독에 안내). 48 kHz·480프레임 덩어리, 채널마다 `DenoiseState`, 16비트 범위로 곱해 넣는다. 48 kHz가 아니면
    rubato sinc로 올리고(출력 고정 480) 내린다(입력 고정 480). amount는 모델 출력과 앞 덩어리 원음(같은 지연)을 섞는다. 출력 FIFO에 한 입력
    덩어리 + 4프레임의 무음을 미리 채워 한 프레임 넣고 한 프레임 뺀다 → `latency()` = 그만큼 + 모델 480 + 리샘플러 지연(48 kHz에서 964프레임
    ≈ 20 ms, 테스트가 상호상관으로 확인). 콜백에서도 돌므로 버퍼는 만들 때 잡지만, easyfft가 스레드마다 처음 한 번 FFT 계획·작업 버퍼를
    만든다(첫 덩어리 때 한 번 할당). `reset`은 FIFO·리샘플러만 비우고 모델 상태는 이어 간다. 흰 잡음 −28 dB, 모음 −0.1 dB(테스트).
    음량 제어는 `Gain`, `Compressor`(피드포워드, 스테레오 링크, 레벨 검출기
    어택/릴리스, 문턱·비율·무릎·메이크업), `Limiter`(**트루 피크** 리미터, 천장은 dBTP — Dart `ParamUnit.dbtp`: 프레임 크기는 샘플과
    그 앞뒤 사이의 보간값(`stats.rs`의 `Interpolator`, 측정과 같은 오버샘플링) 중 큰 값이고, 보간값이 8프레임 늦게 나오므로 신호도 그만큼
    더 늦춘다. 5 ms 미리 보기: 최솟값 → 같은 길이 이동 평균으로 천장을 넘지 않게 하고 릴리스로 돌아온다 — 이득이 보간 필터 폭 안에서
    거의 일정하지만 다시 재면 0.001 dB쯤 넘을 수 있어 0.01 dB 아래를 겨눈다(`TRUE_PEAK_MARGIN_DB`; 천장을 넘지 않음은 테스트); 96 kHz 넘으면 샘플 피크. 지연은 5 ms − 1 + 8프레임이고 `Chain::process_offline`이 앞을 버리고 끝에 무음을 먹여 길이를
    맞춘다). 권장 순서: 노이즈 억제(`denoise`) → DC 제거 → AI 노이즈 제거 → 게인 → EQ(셸프·틸트·험 제거 포함) → 디에서 → 게이트 → 컴프레서 → 리미터 (Dart `FilterKind` 순서가 곧 거는 순서). 파라미터 범위는 만들 때 검사한다(오류 반환).
    내보내기 파이프라인(`export.rs`의 `Pre`: `Denoiser` → `Chain`, 리샘플 앞, 지연은 앞을 버리고 끝을 흘려 맞춘다)에 연결했고
    Dart에는 `EngineFilterStage`(평평한 구조체 + `EngineFilterKind`)로 `ExportJob.run(filters)`에 넘긴다. 파일을 바꾸는 것은
    [변경 저장]뿐이다.
  - 이펙트(정규화·페이드): `rust/src/engine/loudness.rs`. 파일 전체를 재야 하므로 미리듣기에는 없고 [변경 저장]과 내보내기에서 건다.
    내보내기 창은 켜진 이펙트가 있으면 "이펙트 적용"(기본 켬)을 보이되, 내보낼 칸의 설정(`EditEntry.settings`)에 같은 종류가
    이미 있으면(구워 넣음) 꺼 둔다 — 페이드가 두 번 걸리지 않게. 정규화했으면 완료 알림에 건 이득을 적는다. `Meter`는 ITU-R BS.1770-4 음량계(K 가중은 libebur128식 쌍일차 변환 — RBJ
    셸프로는 0.26 dB 어긋난다; 400 ms 블록·100 ms 간격, 절대 −70·상대 −10 LU 게이트, 모노는 한 채널)와 샘플 피크.
    `Normalize::Peak`(목표 dBFS)·`Loudness`(목표 LUFS, **트루 피크**가 −1 dBTP를 넘지 않게 덜 올리고 `limited`로 알린다 —
    내보내기의 재는 읽기에서 `TruePeak`도 함께 재 `normalize_gain(mode, meter, true_peak)`에 넘긴다; 이득 상한 60 dB, 무음은 0; 독에 안내
    `normalizeLoudnessHint`, 리미터에는 `filterLimiterHint`). 화면의 트루 피크 경고 색(`truePeakOver`)은 보이는 값(0.1 dB 단위)으로 견준다 —
    정규화가 딱 −1 dBTP로 맞춘 파일이 "−1.0 dBTP" 주황으로 보이지 않게. `Fade`는 sin² 곡선이고 겹치면 비율대로 줄인다. API는 `ExportJob.run(..., effects: EngineEffects)`,
    결과 `EngineExportResult.gain_db`·`gain_limited`. Dart는 `FilterKind.normalizePeak`·`normalizeLoudness`·`fade`
    (`isEffect`; 두 정규화는 함께 켜지지 않는다), `FilterSettings.stages()`는 필터만, `effects()`는 이펙트만 돌려준다.
    필터 독의 아코디언 "이펙트" 칸(`EffectsSection`), 기록 설명에는 건 이득("−16 LUFS (+4.2 dB)")을 적는다.
    프리셋·보관함 JSON은 종류 이름으로 저장하므로 그대로 담긴다(기본 프리셋 `podcast`, `voiceEnhance` — 음성 강조: 노이즈 억제·DC 제거·HP 80·로우 셸프 −3 @200·피킹 +3 @3k·디에서·컴프레서 3:1·−16 LUFS; `voiceAi` — AI 음성 정리: DC 제거·AI 노이즈 제거·HP 80·컴프레서·−16 LUFS, 스펙트럼 노이즈 억제는 끔).
  - 필터 미리듣기: `rust/src/engine/live.rs`. 같은 `Chain`을 **출력 콜백에서**(리샘플 뒤, 출력 샘플레이트로) 건다 — 디코더 스레드에
    걸면 링 버퍼 0.5초만큼 늦게 들리기 때문이다. `AudioPlayer.set_filters(stages)`(빈 목록이면 끔)가 Dart 스레드에서 체인을 만들어
    잠금 없는 큐(rtrb)로 보내고, 콜백은 옛 체인을 되돌림 큐로 돌려보내 해제는 제어 쪽이 한다(콜백 안 할당·해제 없음 — 그래서
    `Effect::process`·`reset`은 할당하면 안 된다; 리미터는 큐 자리를 미리 잡는다). 바꿀 때 옛·새 체인을 20 ms 섞고, 섞는 동안 온
    값은 기다렸다가 마지막 것만 건다. 멈춰 있으면 바로 바꾼다. 탐색하면 콜백이 체인 상태를 지운다. 화면은 필터 독 아래
    [미리듣기] 스위치(`filterPreview`)이고 켜져 있으면 `FilterSettings`가 바뀔 때마다 `PlaybackSession.setFilters`로 보낸다.
    미리듣기는 **원본에** 독의 설정을 거는 것이다: 변경본을 고른 채 켜면 세션을 원본으로 바꿔 독의 필터와(켜져 있으면) 노이즈 억제를
    재생에 걸고, 끄면 그 변경본 파일로 돌아온다(`_playPath`). [변경 저장]으로 구워 넣거나 기록 칸을 고르면 그 칸을 구운 그대로
    듣도록 끈다. 원본 칸에서는 미리듣기와 상관없이 노이즈 스위치가 재생에 바로 걸린다.
  - 필터 화면(UX): 재생 화면 양옆에 접히는 독(`lib/player/dock.dart`의 `CollapsibleDock`, 접으면 44 px 띠). 독이 내용 폭을 720 px
    아래로 줄이면 독은 내용 위에 떠서 열린다. 오른쪽 독은 `Accordion`(칸을 더하면 기능이 늘어난다 — `AccordionItem`)으로
    "프리셋"(기본 9개 `filterPresets` + 내 프리셋 `UserPresets`, 설정 키 `filter_presets`, 최대 50개)과 "필터"(노이즈 억제 + 단계별
    켬/끔·값, `lib/player/filter_model.dart`의 `FilterSettings`·`filterParams`, 화면은 `filter_panel.dart`)를 두고 아래에 [변경 저장].
    창 폭 1280 이상이면 처음부터 펼친다. 프리셋은 값만 채운다(미리듣기가 켜져 있으면 바로 들리고, 파일은 [변경 저장]으로 바뀐다).
    독 제목은 "소리 다듬기"(`dockTitle`; 아코디언 칸 "필터"와 겹치지 않게). 독이 떠야 할 만큼 좁으면 마지막에 펼친 독 하나만
    펼치고 바깥(`dockScrim`)을 누르면 접는다. 재생 화면의 알림(SnackBar)은 가운데 440 px로 띄운다(독의 [변경 저장]을 가리지 않게).
  - [변경 저장]·변경 기록: **모든 변경본은 원본 + 설정 한 벌**이다(변경본끼리 쌓지 않는다 — 이 앱은 어떤 필터를 어떤 강도로 원본에
    걸면 가장 좋은지 찾아 프리셋으로 만들고, 그 프리셋을 여러 파일에 걸어 같은 결과가 나는지 보려는 도구라서). [변경 저장]은 어느 칸에서
    누르든 필터 독의 설정(필터·이펙트·노이즈 억제)을 **원본에** 걸어 임시 폴더(`daylight-sound-lab-*`, 화면을 떠나면 지운다)에 32비트
    float WAV 작업 사본을 만들고(`exportAudio`, 진행률·중지) 기록 맨 뒤에 붙여(`EditHistory.add`, 앞 칸은 남는다) 그 파일로 세션을
    바꾼다 — 위치·재생·음량·반복은 이어 가고 파형·스펙트로그램은 새로 잰다. 노이즈 프로파일은 늘 원본에서 잰다(`_noiseProfile`,
    선택 구간 기준도 원본의 그 구간).
    노이즈 억제: 변경본을 구운 그대로 듣는 동안(`_noiseBaked` = 미리듣기 끔 + 원본 아님) 스위치는 그 칸에 노이즈 억제가 들어 있는지
    (`EditEntry.noiseBaked`)를 보이고 재생에는 걸지 않는다(이미 억제된 소리에 또 걸지 않게; 독에 "이 칸에 들어가 있어요" 안내).
    이때 강도를 바꾸거나(놓을 때) 스위치·노이즈 기준을 바꾸면 그 칸의 필터 설정은 그대로 두고 노이즈 억제만 바꿔 원본에서 다시 만들어
    그 자리에 바꿔 넣는다(`_rebuildNoise` → `EditHistory.replace`, 번호 그대로, 옛 파일은 지운다; 노이즈만 있던 칸을 끄면 원본과
    같아 만들지 않는다). 노이즈 억제 조작은 필터 독에만 있다(메인 화면의 노이즈 줄은 없앴다). 왼쪽 독(`history_panel.dart`,
    `EditHistory`)에 원본 / 변경1(설명) / 변경2… 가 쌓이고 누르면 그 칸으로 간다(파형·스펙트로그램은 칸에 캐시).
    칸마다 [저장](내보내기와 같은 창, 그 칸의 파일을 쓴다; 이름에 `-editN`)과
    [삭제](원본 제외, 확인 창 → 기록에서 빼고 파일 삭제, 지금 칸이면 앞 칸으로; 다른 칸은 남는다)가 있다. "변경N"의 N은
    `EditEntry.number`로 지워도 바뀌지 않는다(새 칸은 가장 큰 번호 + 1). 칸을 고르면 그 칸을 만든 설정(`EditEntry.settings`)이
    필터 독에 다시 채워지고 노이즈 스위치·강도도 그 칸 것으로 돌아온다(원본은 모두 끔). 반영·내보내기 중에는 기록을 만지지 못한다.
    상한: 칸 20개(`EditHistory.hardMaxEdits`, 칸당 메모리 2–6.4 MB; 다시 만들기는 칸을 늘리지 않는다) + 디스크 여유의 50%
    (`free_disk_bytes`, `fs4`). 잰 값은 `edit_history.dart` 주석에 있다(60분 스테레오 = 사본 1.2 GB·반영 14 s).
    재생은 `_playPath`(원본 칸·미리듣기 중이면 원본, 아니면 고른 변경본), 분석·내보내기는 지금 칸의 파일(`_workPath`)을 쓰고,
    화면 위 파일 이름·내보내기 기본 이름은 원본 그대로다. 내보내기 창의 "노이즈 감소 적용"은 원본 칸을 저장할 때만 고를 수 있다.
  - 변경본 보관함: `lib/archive/edit_archive.dart`의 `EditArchive`. 앱 데이터 폴더(`getApplicationSupportDirectory()/edits/`)에
    `edits.db`(SQLite, `sqlite3` 패키지 — 네이티브 SQLite는 빌드 훅이 번들한다; `PRAGMA user_version`으로 스키마 판)와
    `files/<원본 id>/edit-*.wav`를 둔다. 표는 `sources`(경로 키·경로·크기·수정 시각·지문 = 크기 + 앞뒤 1 MB SHA-1)와
    `edits`(원본 id·번호·설명·필터 설정 JSON·노이즈 강도·파일·크기). 원본을 열면 `lookup`으로 기록을 되살려 **마지막 변경에서
    이어 간다**(필터 값도 그 칸 것으로). 원본을 옮기거나 이름을 바꾸면 지문으로 다시 찾고, 옛 경로에 같은 파일이 남아 있으면
    복사본으로 보고 따로 둔다. 같은 경로의 내용이 바뀌었으면 연결하지 않고 "원본 없음"으로 떼어 둔다(크기가 같고 가운데만
    바뀐 경우는 지문이 못 잡는다). 반영하면 `newEditPath`에 쓰고 `addEdit`, 지우거나 다시 만들어 바뀌면 `removeEdit`(파일로 찾는다 —
    번호는 다시 쓰인다). 앱을 열 때 `sweepOrphans`가 기록에 없는 파일·`.partial`을 지운다. 설정 창의 "변경 보관함" 구역
    (`archive_section.dart`, `EditArchiveScope`)에서 크기·원본별 목록·지우기·원본 없는 기록 지우기. 보관함을 열지 못하면(또는
    테스트) 변경본은 임시 폴더에 두고 화면을 떠날 때 지운다.
    다른 컴퓨터로 옮기기: 보관함 구역의 원본 줄 [내보내기] → 원본 포함 여부 → 저장 창 → `EditArchive.exportSource`가
    `lib/archive/edit_bundle.dart`의 묶음 zip(`archive` 패키지, 압축 없이 담고 4 GB 넘으면 zip64)을 쓴다: `manifest.json`
    (형식 `daylight-sound-lab-edits` 판 1, 원본 이름·경로·크기·지문, 칸마다 번호·설명·설정 JSON·노이즈 강도·만든 때·크기) +
    `edits/edit-N.wav` (+ `source/<이름>`). [가져오기…] → `importBundle`: 같은 크기·지문의 원본 기록이 있으면 그 뒤에 붙이고
    (만든 때+크기가 같은 칸은 건너뛰어 두 번 가져와도 겹치지 않는다), 없으면 떼어 둔(`#imported:`) 원본으로 적어 두었다가 같은
    파일을 열면 지문으로 잇는다. 묶음에 원본이 있고 이 컴퓨터에 없으면 zip 옆에 풀어 연결한다. 쓰기·풀기는 `Isolate.run`
    (isolate로 보내는 클로저가 화면 상태·DB를 잡지 않게 `_runIsolated`를 따로 둔다), `.partial`에 쓰고 이름을 바꾼다.
    진행 막대 옆 [중지](설정 창을 닫아도)는 `BundleCancel`: isolate는 쉬지 않고 돌아 메시지를 못 받으므로 `calloc`한 1바이트를
    깃발로 함께 보고, 쓰기 핸들(`_WatchedHandle`, 1 MB마다)이 깃발을 보면 `BundleCancelled`를 던져 `.partial`을 지운다. 진행률도
    이 핸들이 쓴 바이트로 센다. 가져오기를 멈추면 풀던 원본과 빈 기록도 걷어 낸다.
    용량 상한: 같은 구역의 드롭다운(없음·2–50 GB, `meta` 표 `limit_bytes`, 스키마 2). 넘으면 마지막 반영이 오래된 원본의 기록부터
    지운다(`enforceLimit`) — 앱을 열 때, [변경 저장] 뒤(지금 연 파일은 남기고 알림), 상한을 줄일 때(지워질 것을 보이고 확인).
    홈 화면 기록 줄에는 그 파일의 변경 수·크기 합을 칩으로 보인다(`summaryFor`: DB만 읽는 한 번의 질의, 크기는 반영 때 적어 둔 값.
    경로로만 찾으므로 옮겨진 원본은 한 번 열어 다시 연결된 뒤에 보인다).
  - 녹음: `rust/src/engine/record.rs`. 입력 장치(cpal) 콜백이 앞 두 채널을 스테레오 인터리브로 rtrb 링 버퍼(2초)에 넣고
    (모노 장치는 모노 파일; 자리가 없으면 버리고 `dropped`로 센다; 피크는 `peak_bits` fetch_max), 쓰기 스레드가 20 ms마다 비워
    24비트 WAV(`export.rs`의 `WavSink`, TPDF 디더)로 쓴다. 스트림은 쓰기 스레드가 만들고 들고 있다(스레드를 옮길 수 없는 플랫폼).
    상태(`state`, AtomicU8)는 모니터(피크만, 버퍼에 넣지 않음) → 녹음 → 일시정지(콜백이 넣지 않고 같은 파일에 이어 쓴다)다.
    `Recorder::open(장치 id)`로 열면 모니터, `record(경로)`부터 파일에 쓴다(쓰기 스레드에 `Cmd::Record`).
    장치 id는 cpal `DeviceId` 문자열("wasapi:…")이고 `input_devices()`가 목록을 준다. 저장한 장치가 없으면 기본 장치로 열고 `fell_back`.
    `<목적지>.partial`에 쓰고 멈추면 이름을 바꾸며, 장치가 사라지거나 쓰지 못하면 거기까지 마무리해 남긴다.
    입력 오류 중 Xrun·DeviceChanged·RealtimeDenied는 무시한다(WASAPI가 시작할 때 넘침을 알린다).
    API `list_input_devices`, `AudioRecorder.open/record/pause/resume/status/stop/cancel`(Dart `AudioEngine.inputDevices`·
    `openInput` → `RecordingSession`).
    화면 `lib/record/record_screen.dart`: 홈 Drop Zone의 [녹음](⌘R/Ctrl+R) → 들어가면 바로 장치를 열어 레벨부터 보인다 →
    [녹음 시작] → 경과·레벨 막대(−60..0 dBFS, 피크 표시, 클립)·[일시정지]/[이어서 녹음] → [멈추고 열기]가 경로를 돌려주며 닫히고
    홈이 기록에 넣어 재생 화면으로 연다. 녹음·일시정지 중 뒤로 가면 버릴지 묻고, 모니터 중이면 그냥 닫는다.
    일시정지하면(`Recorder::pause` → 쓰기 스레드 `Cmd::Pause`: 남은 것을 쓰고 `WavSink::checkpoint`로 머리말을 지금 길이로 고쳐 쓴다)
    쓰던 `.partial`이 온전한 WAV가 되어 그 자리에서 들어 볼 수 있다: 재생/멈춤 + 시작 위치 막대(기본 끝 5초 전, 듣는 중에는
    끌면 옮긴다). 이어서 녹음하기 전에 그 재생을 닫는다. 녹음 단추([녹음]·[녹음 시작]·[이어서 녹음])는 늘 붉은색이다.
    입력 장치 목록(녹음 중 잠금)과 저장 폴더 [바꾸기](`file_selector`의 폴더 고르기)는 `lib/record/record_settings.dart`의
    `RecordSettings`(설정 키 `record_settings`, main이 만들어 홈 → 녹음 화면으로 넘긴다)에 남는다 — 기본 장치는 id 대신 null로
    두어 운영체제 기본을 따라가고, 기본 폴더를 고르면 null. 기본 폴더는 문서 폴더/`Daylight Sound Lab`,
    파일 이름은 "녹음 2026-12-03 15-30-12.wav"(겹치면 " (2)").
  - 여러 파일 처리(배치): 홈 Drop Zone의 [여러 파일 처리](⌘B/Ctrl+B) → `lib/batch/batch_screen.dart`의 `BatchScreen`(경로로 띄운다;
    떠 있는 동안 홈은 놓은 파일을 받지 않고 이 화면의 목록이 받는다 — `_batchOpen`). 왼쪽 파일 목록(놓기·[파일 추가]·빼기, 같은 파일은
    한 번만, 오디오가 아닌 것은 뺀다), 오른쪽 설정(좁으면 아래): 프리셋 하나(기본 9개 + 내 프리셋 + "형식만 바꾸기", 고르면 그 프리셋의
    노이즈 억제 여부를 따른다; 단계 요약을 보인다)·노이즈 억제·강도·형식·비트·샘플레이트(내보내기 창의 문구·`exportRates`)·저장 위치
    (원본 옆에 / 한 폴더에)·이름 뒤에 붙일 말(기본 `-processed`). 설정은 `batch_settings.dart`의 `BatchSettings`(설정 키 `batch_settings`,
    main이 만들어 Workspace → 홈 → 이 화면으로 넘긴다). 처리는 `batch_runner.dart`의 `BatchRunner`가 파일마다 차례로: 파일이 없으면 실패,
    노이즈 억제면 `noiseProfile`(못 재면 노이즈 억제만 빼고 `noiseSkipped`) → `exportAudio`(파일 전체, 진행률) → 만든 파일을
    `measureLoudness`로 재 줄에 통합 LUFS·트루 피크(−1 dBTP 넘으면 주황)·클립을 보인다. 한 파일 실패는 건너뛰고 끝에
    "N개 완료, M개 실패". 목적지는 `batchDest`: 같은 이름이 있거나 이번 처리에서 이미 정했거나 원본과 같으면 " (2)"… — 덮어쓰지 않는다.
    [중지]는 지금 파일을 취소하고 남은 파일은 기다림으로 둔다(다시 시작하면 끝나지 않은 것만). 다 끝났으면 단추가 [모두 다시 처리].
    처리 중에 나가면 멈출지 묻고, 화면이 닫히면 멈춘다.
  - 단축키 도움말: `lib/help/shortcuts_dialog.dart`의 `ShortcutsDialog`(F1, 탭 줄·홈 제목줄의 키보드 단추). 표는 손으로 적은 것이라
  단축키·조작을 바꾸면 여기도 함께 고친다(⌘/Ctrl은 플랫폼에 따라).
- 제목줄에 이 프로세스의 메모리(`ProcessInfo.currentRss`, 2초마다)를 보이고, 올리면 최고치(`maxRss`)와 작업 사본 크기가 뜬다.
  - 노이즈 감소: `rust/src/engine/denoise.rs`. `estimate`(`compute_noise_profile`, 재생과 따로 `Future`)가 에너지 하위 10%의 가장
    조용한 창(1024, 디지털 무음 제외)을 노이즈로 보고 칸별 평균 전력(513개)을 구한다. `Denoiser`는 디코더 스레드에서 리샘플 앞에
    스트리밍 STFT(제곱근 Hann, 50% 겹침)로 **위너 이득 ξ/(1+ξ)** 를 건다 — 사전 SNR ξ는 결정 지향 추정(Ephraim–Malah: 앞 창의
    G²|Y|²와 지금 창의 γ−1을 0.98:0.02, ξ 바닥 −25 dB), 노이즈는 강도만큼 크게 본다(1+2s), 이득 바닥 −(6+24s) dB. 예전 스펙트럼
    감산보다 남은 잡음이 고르다(흰 잡음 테스트: 감산 13.5 dB·거칠기 6.8 dB → 위너 18 dB·입력 그대로 5.6 dB).
    **노이즈 추적**(늘 켜짐, 채널마다 `Tracker`): 칸별 전력을 70 ms 시간 상수로 매끄럽게 해 약 1.5초(작은 창 8개) 최솟값을 따라가고
    치우침 보정 `bias_for(rate)`(= 1 + 1.966·(16000/rate)^0.6, 흰 잡음으로 16–96 kHz에서 맞춤)을 곱한다. 프로파일에서 ±12 dB 밖으로는
    가지 않고, 시작·탐색 뒤 1.5초는 프로파일을 쓴다. 그래서 `Denoiser::new(전력, 강도, 샘플레이트)`다(재생은 `info.sample_rate`, 내보내기는 입력 레이트).
    계속 이어지는 소리(1.5초 넘게 쉬지 않는 같은 높이의 음)는 노이즈로 보일 수 있다 — 말소리용이다.
    `AudioPlayer.set_noise_reduction(전력, 강도)`(빈 배열이면 끔)는 `Command::Denoise`를 보내고 디코더가 지금 위치로 다시 탐색해
    버퍼를 새로 채운다(잠깐 끊긴다). 프로파일은 Dart가 들고 있다가 켤 때마다 넘긴다. 스펙트로그램·파형은 원본 그대로다.
    프로파일을 잘 뽑으려면 파일에 노이즈만 있는 구간이 있어야 하며, 없으면 덜 줄인다(구간을 직접 고르려면 Shift+끌기로 선택 → "노이즈로 사용").
    필터 독의 노이즈 억제 칸에 이 동작을 적은 안내(`filterNoiseHint`)가 있다.
  - 시간은 API에서 ms 단위 u32다(Dart `int`). 프레임 정밀도가 필요한 곳(구간·반복·0점 교차)은 초 f64다. 화면은 `lib/player/audio_engine.dart` 인터페이스만 보고,
    위젯 테스트는 `test/fake_audio_engine.dart`를 쓴다.
  - 테스트: `cd rust && cargo test`(장치 불필요), 실제 장치 재생은 `cargo test -- --ignored`.
  - 지원 형식은 symphonia가 읽는 것만: WAV·AIFF·CAF·FLAC·MP3·AAC/M4A(ALAC 포함)·OGG Vorbis. Opus·WMA는 안 된다
    (`kAudioExtensions`).
  - **Rust 의존성을 바꾸면** `python tool/licenses/rust_licenses.py`(cargo-about, `rust/about.toml`)를 다시 돌려
    `assets/licenses/rust-crates.json`을 함께 커밋한다. 정보 창의 오픈소스 라이선스 화면에 크레이트별로 나온다
    (`lib/about/rust_licenses.dart`). 받아들이는 라이선스 목록은 `rust/about.toml`의 `accepted`이고 GPL·LGPL은 넣지 않는다
    (Rust 크레이트는 정적 링크라 LGPL도 안 된다). symphonia는 MPL-2.0이다 — 고치지 않고 쓰며 소스 위치를 라이선스 화면에 적는다.
  - Linux 빌드에는 `libasound2-dev`가 필요하다(cpal의 ALSA). 릴리스 워크플로에 넣어 두었다.
- **메인 화면(`lib/home/home_screen.dart`)은 항상 Drop Zone(위) + History(아래, 지우기 버튼)로 구성한다.** History가
  비어 있어도 칸과 제목 줄은 남긴다. 창 전체가 드롭 영역이고 ⌘O/Ctrl+O로 연다. 녹음 단추([녹음], ⌘R/Ctrl+R)는 Drop Zone 안 [파일 열기] 옆에 둔다(칸 구성은 그대로). 그 옆에 [여러 파일 처리](⌘B/Ctrl+B). History(`lib/home/file_history.dart`,
  설정 키 `file_history`, 최신순 최대 50줄)는 사라진 파일도 "파일 없음"으로 남기며, 지우기는 확인 창 없이 스낵바
  [되돌리기]를 준다. 열면(놓기·고르기·기록 누르기) 첫 파일이 재생 화면(`lib/player/player_screen.dart`)으로 열린다.
  기록 줄 끝에는 [폴더에서 보기](`lib/home/reveal_file.dart`: Windows `explorer /select,`, macOS `open -R`, Linux는 폴더만;
  파일이 없으면 폴더를 연다) · [들어 보기] · [기록에서 빼기](파일은 지우지 않는다)가 있다. 들어 보기는
  `lib/player/preview_player.dart`의 `PreviewPlayer`로 한 번에 한 파일만, 처음부터 끝까지(구간·탐색 없음) 재생하고 줄 아래에
  진행 막대를 깐다. 다른 줄을 누르거나 파일을 열거나 녹음하러 가면 멈춘다. 줄이 좁으면 연 날짜를 뺀다.
- **작업 탭**(`lib/home/workspace.dart`의 `Workspace`, MaterialApp의 home): 홈 탭 + 연 파일마다 재생 탭(`PlayerScreen`).
  파일을 놓거나 열면 재생 화면을 경로(route)로 덮지 않고 탭을 더한다(이미 열린 파일이면 그 탭으로 간다; 여러 개면 모두 탭이 되고
  첫 탭을 보인다). 새 탭은 **재생하지 않고 멈춘 채로** 연다(`PlayerScreen.autoPlay: false`; 재생은 사용자가 시작한다). 탭은 `IndexedStack`이라 안 보이는 탭도 살아서 재생이 이어진다. 재생 중인 탭은 주색
  바탕·스피커 표시(`PlayerHandle.playing`, 화면이 상태를 읽을 때마다 고친다)이고 표시를 누르면 그 탭만 일시정지(`PlayerHandle.pause`).
  **탭 줄이 앱의 제목줄이다**: 홈·재생 화면은 작업 탭 안에서 제목줄을 그리지 않고(`showAppBar: false`), 탭 줄(`_TabBar`, 40 px,
  늘 보인다)이 왼쪽에 고정된 [홈](스크롤 밖) + 파일 탭들, 오른쪽 끝에 앱 메모리(`memoryInfo`, RSS 2초마다; 툴팁에 최고치와
  보고 있는 탭의 작업 사본 크기 `PlayerHandle.workBytes`) · [설정] · [정보]를 둔다. 파일 탭은 같은 폭으로 나눠 최대 220 px에서
  최소 110 px까지 좁아지고, 그래도 넘치면 가로 스크롤(세로 휠도 가로로 민다) + [▾ 탭 목록](`tabOverflow`, 재생 중이면 스피커)이
  생긴다. 보고 있는 탭은 늘 화면 안으로 끌어오고, 가려진 탭이 재생 중이면 목록 단추에 점(`tabHiddenPlaying`)을 붙인다.
  [← 재생] 단추는 없고 Esc(`onBack`)가 홈 탭으로 간다(탭은 닫지 않는다); 닫기는 탭의 ×·가운데 클릭·Ctrl/⌘+W(닫으면 재생·
  내보내기도 멈춘다). Ctrl+Tab·Ctrl+Shift+Tab으로 옮기고 Ctrl/⌘+,는 어느 탭에서나 설정이다. 드롭은 홈 탭이면 홈 화면(`dropEnabled`),
  재생 탭이면 `Workspace`의 `DropTarget`이 받는다 — 겹친 화면이 둘 다 받지 않게 하나만 켠다. 녹음하러 가면 모든 탭을 멈춘다
  (`HomeScreen.onRecordStart`). `HomeScreen.onOpenFiles`가 없으면(테스트) 예전처럼 재생 화면을 경로로 띄운다.
- **싱글 인스턴스**: 앱은 한 번에 하나만 뜬다(두 창이 같은 변경 보관함·설정을 쓰면 시작할 때의 `sweepOrphans`·`enforceLimit`이
  다른 창의 파일을 지울 수 있다). 다시 실행하면 새 프로세스는 명령줄의 경로(절대 경로로)를 첫 창에 넘기고 끝나며, 첫 창이 앞으로
  나와 그 경로를 탭으로 연다. Dart는 `lib/window/open_requests.dart`의 `OpenRequests`(채널 `daylight_sound_lab/instance`:
  Dart가 `ready`를 부르면 그 전에 온 경로를 돌려받고, 그 뒤로는 네이티브가 `open`으로 보낸다; 처음 실행 인자는 `main(args)`)를
  `Workspace.openRequests`로 듣는다. Windows: `windows/runner/single_instance.cpp`(이름 있는 뮤텍스 `Localrt.zoomon.daylightsoundlab`,
  Debug는 `.dev`가 붙어 설치된 릴리스와 따로 돈다; 첫 창은 같은 이름의 창 속성으로 찾아 `WM_COPYDATA`로 보낸다; 창을 못 찾아도
  두 번째는 끝난다) + `flutter_window.cpp`. Linux: `my_application.cc`가 `G_APPLICATION_HANDLES_COMMAND_LINE`(유일한
  GApplication, 뒤 실행의 인자가 첫 프로세스의 `command_line`으로 온다). macOS: 원래 하나만 뜨고, `AppDelegate`의
  `application(_:open:)`이 파일 URL을 `InstanceChannel`로 넘긴다.
- **파일 연결**: 앱이 읽는 형식(`kAudioExtensions`)을 "연결 프로그램"에만 올리고 기본 앱은 빼앗지 않는다 — 더블클릭은
  사용자가 고른 앱 그대로다. 연 파일은 싱글 인스턴스 경로로 탭이 된다. Windows: `installer/windows/app.iss`의 `[Registry]`
  (HKA, ProgID `<파일 이름>.AudioFile`, `Applications\<exe>\SupportedTypes`, `.<확장자>\OpenWithProgids`, `ChangesAssociations=yes`;
  지울 때 함께 지운다). macOS: `Info.plist`의 `CFBundleDocumentTypes`(UTI, `LSHandlerRank` Alternate, Viewer) + OGG용
  `UTImportedTypeDeclarations`. Linux: `release.yml`이 만드는 `.desktop`의 `Exec … %F`와 `MimeType`.
  형식을 더하거나 빼면 세 곳을 함께 고친다(`test/file_association_test.dart`가 Windows 목록·macOS UTI를 확인한다).
- 사용 설명서(한국어): `docs/manual/manual.ko.html` → `python tool/manual/build_pdf.py` → `DaylightSoundLab-UserGuide-ko.pdf`.
  그림은 Release 앱에서 합성 견본 소리(`tool/manual/make_samples.py`)로 찍는다 — 순서는 `tool/manual/README.md`.
  기능·문구를 바꾸면 해당 장과 그림도 함께 고친다(단추 이름은 `app_ko.arb` 그대로 쓴다).
- 렌더링은 Impeller를 끄고 Skia를 쓴다: Windows `windows/runner/main.cpp`의
  `set_impeller_switch(Disabled)`, macOS `Info.plist`의 `FLTEnableImpeller = false`. Linux는 Flutter 기본(Skia).
  daylight-notebook에서 Impeller가 Windows 시작을 약 1.3초 늦추고 macOS 한글 글리프 아틀라스로 메모리를 더 썼기 때문이다.
  Flutter를 올릴 때마다 다시 확인한다.
- 글꼴은 고운돋움(`assets/fonts/GowunDodum-Regular.ttf`, KS X 1001 서브셋, OFL). 파일 이름·경로 등 사용자 콘텐츠는
  `AppFonts.userContent`(시스템 글꼴)로 표시한다.
- UI 아이콘은 Phosphor Duotone만 쓴다: `AppIcon(AppIcons.…)`. 아이콘을 더하려면 `tool/icon/phosphor.json`에 한 줄을 넣고
  `python tool/icon/phosphor_icons.py`를 다시 실행한다 (`lib/theme/app_icons.dart`는 손으로 고치지 않는다). `Icons.`는 쓰지 않는다.
- 앱 아이콘은 청록 둥근 카드 + 흰 파형 + 오른쪽 아래 고양이 발자국 도장이다(2026-12-18, 규약 icons.md의 "도장 방식"). `python3 tool/icon/make_soundlab_icon.py`가 직접 그려
  `assets/icon/source_glyph.png`와 macOS·Windows·Linux 아이콘을 만든다. 판은 크림색 단색, Windows·Linux는 판 없이 모양만. 도장은 모든 앱이 같은 크기(마스터 1024px에서 388px)이고 높이는 약 91%다. 손으로 고치지 않는다. `generate_icons.py`는 공통 파일 사본이라 건드리지 않는다. 고양이 원본·`cat.json`은 쓰지 않는다.
- macOS 마이크: `NSMicrophoneUsageDescription`(Info.plist)과 `com.apple.security.device.audio-input`(entitlements)을 넣어 두었다.
  샌드박스는 규약대로 끈다.
- 릴리스는 macOS·Windows·Linux를 만든다. macOS 빌드(`release.yml`의 `build-macos`)는 저장소 변수 `BUILD_MACOS=true`일 때만
  돈다(서명 시크릿은 등록되어 있고 v0.1.0부터 켰다). 끄면 `.github/release-notes-header.md`의 macOS 줄도 뺀다.
- `window_manager ^0.5.2`, `screen_retriever ^0.2.2`로 고정한다. 더 새 버전은 공통 코드(`lib/window/`)의 API와 맞지 않는다.

## 제목 표시줄과 앱 바

- 공통 규약 `conventions/title-bar.md` 적용(2026-12-30). OS가 그리는 제목 표시줄을 바로 아래 앱 바와 같은 색으로 잇고, 창 테두리는 구분선 색을 그 위에 섞어 그린다(`lib/window/title_bar_style.dart`, `windows/runner/title_bar.*`, `MainFlutterWindow.swift`의 `TitleBarStyle`). **제목은 숨기지 않는다**: 이 앱의 제목줄은 탭 줄이라 앱 이름이 없다. 색은 탭 줄과 같다. macOS는 **미확인**. `FocusTint`는 다시 넣지 않는다.
