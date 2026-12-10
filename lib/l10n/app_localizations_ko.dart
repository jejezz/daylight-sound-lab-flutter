// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Korean (`ko`).
class AppLocalizationsKo extends AppLocalizations {
  AppLocalizationsKo([String locale = 'ko']) : super(locale);

  @override
  String get aboutTooltip => '정보';

  @override
  String aboutVersion(String version, String build) {
    return '버전 $version (빌드 $build)';
  }

  @override
  String get aboutOpenSourceLicenses => '오픈소스 라이선스';

  @override
  String get aboutRepository => 'GitHub';

  @override
  String get commonClose => '닫기';

  @override
  String aboutMenuItem(String appName) {
    return '$appName 정보';
  }

  @override
  String get themeSystem => '시스템 설정 따르기';

  @override
  String get themeLight => '라이트';

  @override
  String get themeDark => '다크';

  @override
  String get languageSystemShort => '시스템';

  @override
  String get settingsTooltip => '설정';

  @override
  String get settingsTitle => '설정';

  @override
  String get settingsSectionAppearance => '외형';

  @override
  String get settingsLanguage => '언어';

  @override
  String get settingsMode => '모드';

  @override
  String get settingsModeSystem => '시스템';

  @override
  String get settingsPalette => '색 구성';

  @override
  String get settingsPaletteSaturn => '새턴';

  @override
  String get settingsPaletteTeal => '청록';

  @override
  String get settingsPaletteAmber => '호박';

  @override
  String get settingsPaletteRose => '장미';

  @override
  String get settingsPaletteSlate => '슬레이트';

  @override
  String get settingsPaletteHighContrast => '고대비';

  @override
  String get aboutTagline => '재생·녹음부터 파형 분석, 변환, 효과까지 다루는 오디오 작업대';

  @override
  String get aboutDescription =>
      '오디오 파일을 재생하고 녹음하며, 파형과 스펙트럼으로 소리를 분석합니다. 포맷·샘플레이트 변환과 효과 처리도 한 곳에서 합니다.';

  @override
  String get homeEmptyTitle => '오디오 파일을 여기에 끌어다 놓으세요';

  @override
  String get homeEmptyAction => '파일 열기';

  @override
  String get homeRecordAction => '녹음';

  @override
  String get recordTitle => '녹음';

  @override
  String get recordStart => '녹음 시작';

  @override
  String get recordStop => '멈추고 열기';

  @override
  String get recordIdleHint => '레벨을 확인하고 녹음을 시작하세요 · 24비트 WAV';

  @override
  String recordFormat(String rate, String channels) {
    return '$rate kHz · $channels · 24비트 WAV';
  }

  @override
  String get recordMono => '모노';

  @override
  String get recordStereo => '스테레오';

  @override
  String get recordSaveTo => '저장 위치';

  @override
  String recordDropped(String seconds) {
    return '디스크가 따라오지 못해 $seconds초를 놓쳤어요';
  }

  @override
  String recordStartFailed(String message) {
    return '녹음을 시작하지 못했어요: $message';
  }

  @override
  String recordStopFailed(String message) {
    return '녹음을 저장하지 못했어요: $message';
  }

  @override
  String recordDeviceStopped(String message) {
    return '입력이 멈춰 거기까지 저장했어요: $message';
  }

  @override
  String get recordDiscardTitle => '녹음을 버릴까요?';

  @override
  String get recordDiscardBody => '지금까지 녹음한 내용은 저장되지 않아요.';

  @override
  String get recordDiscard => '버리기';

  @override
  String get recordKeep => '계속 녹음';

  @override
  String get recordClip => '클립';

  @override
  String get recordFilePrefix => '녹음';

  @override
  String get recordDevice => '입력 장치';

  @override
  String recordDefaultDevice(String name) {
    return '$name (기본)';
  }

  @override
  String get recordNoDevices => '입력 장치가 없어요';

  @override
  String recordFellBack(String name) {
    return '고른 장치를 찾지 못해 $name(으)로 열었어요';
  }

  @override
  String recordDeviceFailed(String message) {
    return '입력 장치를 열지 못했어요: $message';
  }

  @override
  String get recordPause => '일시정지';

  @override
  String get recordResume => '이어서 녹음';

  @override
  String get recordPausedLabel => '일시정지됨 — 이어서 녹음하면 같은 파일에 붙여요';

  @override
  String get recordChangeFolder => '바꾸기';

  @override
  String get updateCheckMenuItem => '업데이트 확인';

  @override
  String get updateChecking => '업데이트를 확인하는 중…';

  @override
  String get updateAvailableTitle => '새 버전이 있습니다';

  @override
  String updateAvailableBody(String appName, String current, String latest) {
    return '$appName $latest 버전이 나왔습니다. (현재 $current)';
  }

  @override
  String get updateReleaseNotes => '변경 내용';

  @override
  String updateMoreChanges(int count) {
    return '외 $count건';
  }

  @override
  String get updateViewReleaseNotes => '릴리스 노트 보기';

  @override
  String get updateNow => '지금 업데이트';

  @override
  String get updateLater => '나중에';

  @override
  String get updateSkipVersion => '이 버전 건너뛰기';

  @override
  String get updateDownloading => '내려받는 중…';

  @override
  String get updateVerifying => '파일을 확인하는 중…';

  @override
  String updateDownloadProgress(String received, String total) {
    return '$received / $total';
  }

  @override
  String get updateCancel => '취소';

  @override
  String get updateFailedTitle => '업데이트하지 못했습니다';

  @override
  String get updateCheckFailedTitle => '업데이트를 확인하지 못했습니다';

  @override
  String get updateErrorNetwork =>
      '업데이트 서버에 연결하지 못했습니다. 인터넷 연결을 확인한 뒤 다시 시도해 주세요.';

  @override
  String get updateErrorChecksum =>
      '내려받은 파일이 올바르지 않아 설치하지 않았습니다. 잠시 뒤에 다시 시도해 주세요.';

  @override
  String get updateErrorInstall => '설치를 시작하지 못했습니다.';

  @override
  String get updateErrorGeneric =>
      '업데이트 서버에서 예상하지 못한 응답을 받았습니다. 잠시 뒤에 다시 시도해 주세요.';

  @override
  String get updateUpToDateTitle => '최신 버전입니다';

  @override
  String updateUpToDateBody(String version) {
    return '$version 버전을 사용 중입니다.';
  }

  @override
  String get updateUnavailableTitle => '직접 설치해 주세요';

  @override
  String updateUnavailableBody(String latest) {
    return '$latest 버전이 있지만 앱에서 자동으로 설치할 수 없습니다. 릴리스 페이지에서 받아 주세요.';
  }

  @override
  String get updateOpenReleasePage => '릴리스 페이지 열기';

  @override
  String get updateBrowserDownloadTitle => '브라우저에서 내려받습니다';

  @override
  String updateBrowserDownloadBody(String appName) {
    return '브라우저가 새 버전 내려받기를 시작합니다. 받은 DMG를 열어 $appName 을(를) Applications 폴더로 끌어다 놓아 주세요. 실행 중이면 종료한 뒤 덮어쓰세요.';
  }

  @override
  String get updateMacosOpenedTitle => '설치 창이 열렸습니다';

  @override
  String updateMacosOpenedBody(String appName) {
    return '열린 창에서 $appName 을(를) Applications 폴더로 끌어다 놓아 주세요. 실행 중이면 종료한 뒤 덮어쓰세요.';
  }

  @override
  String get updateWindowsInstallTitle => '설치 프로그램을 열었습니다';

  @override
  String updateWindowsInstallBody(String appName) {
    return '설치하려면 $appName 을(를) 종료해야 합니다. 설치 프로그램의 안내를 따라 주세요.';
  }

  @override
  String updateQuitApp(String appName) {
    return '$appName 종료';
  }

  @override
  String get updateLinuxInstallTitle => '설치를 준비했습니다';

  @override
  String updateLinuxInstallBody(String appName) {
    return '$appName 을(를) 종료하고 설치합니다. 설치가 끝나면 자동으로 다시 시작됩니다.';
  }

  @override
  String get updateQuitAndInstall => '종료하고 설치';

  @override
  String get updateBusyTitle => '지금은 업데이트할 수 없습니다';

  @override
  String get updateBusyBody => '작업이 진행 중입니다. 끝난 뒤에 다시 시도해 주세요.';

  @override
  String get homeDropFormats =>
      'WAV · MP3 · FLAC · OGG · M4A · AAC · AIFF · CAF';

  @override
  String get fileTypeAudio => '오디오 파일';

  @override
  String homeSkippedNonAudio(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '오디오 파일이 아닌 항목 $count개는 건너뛰었습니다',
    );
    return '$_temp0';
  }

  @override
  String get historyTitle => '기록';

  @override
  String get historyClear => '지우기';

  @override
  String get historyEmpty => '아직 연 파일이 없습니다. 위에 끌어다 놓거나 [파일 열기]를 누르세요.';

  @override
  String get historyRemove => '기록에서 빼기';

  @override
  String get historyShowInFolder => '폴더에서 보기';

  @override
  String get historyPlayPreview => '들어 보기';

  @override
  String get historyStopPreview => '멈추기';

  @override
  String historyPlayFailed(String message) {
    return '재생하지 못했어요: $message';
  }

  @override
  String get historyFolderMissing => '파일이 있던 폴더도 없어요';

  @override
  String get recordListen => '녹음한 것 들어 보기';

  @override
  String get recordListenStop => '멈추기';

  @override
  String recordListenFailed(String message) {
    return '녹음한 것을 열지 못했어요: $message';
  }

  @override
  String get historyMissing => '파일 없음';

  @override
  String historyMissingSnack(String name) {
    return '$name 파일을 찾을 수 없습니다';
  }

  @override
  String get historyCleared => '기록을 지웠습니다';

  @override
  String get historyUndo => '되돌리기';

  @override
  String get playerTitle => '재생';

  @override
  String get playerPlay => '재생';

  @override
  String get playerPause => '일시정지';

  @override
  String get playerStop => '정지';

  @override
  String get playerRestart => '처음으로';

  @override
  String get playerVolume => '음량';

  @override
  String playerSampleRate(String khz) {
    return '$khz kHz';
  }

  @override
  String get playerMono => '모노';

  @override
  String get playerStereo => '스테레오';

  @override
  String playerChannels(int count) {
    return '$count채널';
  }

  @override
  String playerBits(int bits) {
    return '$bits비트';
  }

  @override
  String playerError(String message) {
    return '재생 오류: $message';
  }

  @override
  String playerOpenFailed(String name) {
    return '$name 파일을 열 수 없습니다';
  }

  @override
  String get playerBack => '돌아가기';

  @override
  String get playerShortcutsHint =>
      'Space 재생·일시정지  ·  ←/→ 5초 이동  ·  [ / ] 빠르기  ·  Home 처음으로  ·  Delete 선택 구간 잘라내기  ·  Esc 돌아가기';

  @override
  String get playerWaveform => '파형 — 눌러서 그 위치로 이동';

  @override
  String get playerSpectrogram => '스펙트로그램 — 가로는 시간, 세로는 주파수(Hz). 눌러서 그 위치로 이동';

  @override
  String get playerNoiseReduction => '노이즈 감소';

  @override
  String get playerNoiseStrength => '강도';

  @override
  String get playerNoiseAnalyzing => '노이즈를 측정하는 중…';

  @override
  String get playerNoiseFailed => '이 파일에서 노이즈를 측정하지 못했습니다';

  @override
  String get playerZoomTime => '시간';

  @override
  String get playerZoomFreq => '주파수';

  @override
  String get playerZoomIn => '확대';

  @override
  String get playerZoomOut => '축소';

  @override
  String get playerZoomFit => '전체 보기';

  @override
  String get playerFollow => '재생 위치 따라가기';

  @override
  String get playerWaveformTitle => '파형';

  @override
  String get playerSpectrogramTitle => '스펙트로그램';

  @override
  String get playerAmpAxis => '진폭';

  @override
  String get spectrogramScaleTip => '주파수 축: 선형 ↔ 로그 (로그는 낮은 소리를 넓게 보여요)';

  @override
  String get spectrogramScaleLinear => '선형';

  @override
  String get spectrogramScaleLog => '로그';

  @override
  String get spectrogramSettings => 'FFT 크기·창 함수';

  @override
  String get spectrogramFftSize => 'FFT 크기 (길수록 주파수는 곱고 시간은 뭉개져요)';

  @override
  String get spectrogramFftAuto => '자동 (확대에 맞춰)';

  @override
  String get spectrogramWindow => '창 함수';

  @override
  String get spectrogramWindowRect => '사각 (창 없음)';

  @override
  String get playerHintTime =>
      '휠 확대 · Alt+휠 세로 확대 · Shift+휠 이동 · Shift+끌기 구간 선택 · 구간 끝 끌어 조절';

  @override
  String get playerHintFreq =>
      '휠 시간 확대 · Alt+휠 주파수 확대 · Shift+휠 이동 · Shift+끌기 구간 선택 · 구간 끝 끌어 조절';

  @override
  String playerSelectionLength(String seconds) {
    return '$seconds초';
  }

  @override
  String get playerSelectionPlay => '구간 재생';

  @override
  String get playerSelectionLoop => '구간 반복';

  @override
  String get playerSelectionSnapOn => '0점 교차에 맞춤: 켬 (구간 끝에서 딸깍 소리가 나지 않게)';

  @override
  String get playerSelectionSnapOff => '0점 교차에 맞춤: 끔';

  @override
  String get playerSelectionAsNoise => '노이즈로 사용';

  @override
  String get playerSelectionClear => '선택 해제';

  @override
  String get playerNoiseFromSelection => '선택한 구간 기준';

  @override
  String get playerNoiseAuto => '자동으로';

  @override
  String get playerNoiseRangeFailed =>
      '선택한 구간이 너무 짧거나 소리가 없어요. 노이즈만 있는 구간을 더 길게 골라 보세요.';

  @override
  String get playerExport => '내보내기';

  @override
  String get playerExporting => '내보내는 중…';

  @override
  String get exportTitle => '내보내기';

  @override
  String get exportScope => '범위';

  @override
  String get exportScopeAll => '전체';

  @override
  String get exportScopeSelection => '선택 구간';

  @override
  String get exportFormat => '형식';

  @override
  String get exportBits16 => '16비트';

  @override
  String get exportBits24 => '24비트';

  @override
  String get exportBits32 => '32비트 float';

  @override
  String get exportHint16 => 'CD 음질. 디더를 걸어 양자화 잡음을 흩뜨려요.';

  @override
  String get exportHint24 => '작업용 고음질. 16비트 원본은 값이 그대로 보존돼요.';

  @override
  String get exportHint32 => 'float 그대로. 작업 중간 파일에 알맞아요.';

  @override
  String get exportDenoise => '노이즈 감소 적용';

  @override
  String get exportEffects => '이펙트 적용';

  @override
  String exportEffectsBaked(String effects) {
    return '$effects — 이 칸에 이미 들어 있어서 꺼 두었어요';
  }

  @override
  String playerExportedGain(String name, String gain) {
    return '$name을(를) 내보냈어요 (정규화 $gain)';
  }

  @override
  String get exportAction => '내보내기';

  @override
  String get exportCancel => '취소';

  @override
  String playerExported(String name) {
    return '$name을(를) 내보냈어요';
  }

  @override
  String playerExportFailed(String message) {
    return '내보내지 못했어요: $message';
  }

  @override
  String get playerExportSameFile => '원본 파일 위에는 덮어쓸 수 없어요. 다른 이름을 고르세요.';

  @override
  String get exportFormatWav => 'WAV';

  @override
  String get exportFormatFlac => 'FLAC';

  @override
  String get exportFlacHint =>
      'FLAC을 고르면 무손실 압축으로 저장해요. 소리는 WAV와 같고 파일은 보통 절반쯤이에요.';

  @override
  String get exportBitDepth => '비트 수';

  @override
  String get exportRate => '샘플레이트';

  @override
  String get exportRateOriginal => '원본';

  @override
  String exportRateCurrent(String rate) {
    return '현재 $rate kHz';
  }

  @override
  String get exportRateHint =>
      '원본과 다른 샘플레이트를 고르면 소리를 다시 계산해요. 높여도 손실은 없지만 새 소리가 생기지는 않아요.';

  @override
  String playerExportProgress(int percent) {
    return '내보내는 중… $percent%';
  }

  @override
  String get playerExportStop => '중지';

  @override
  String get playerExportCancelled => '내보내기를 중지했어요';

  @override
  String get exportScopeHas => '선택 구간 있음';

  @override
  String get exportScopeNone => '선택 구간 없음';

  @override
  String get editHistoryTitle => '변경 기록';

  @override
  String get dockCollapse => '접기';

  @override
  String get dockExpand => '펼치기';

  @override
  String get dockPresets => '프리셋';

  @override
  String get dockFilters => '필터';

  @override
  String get historyOriginal => '원본';

  @override
  String historyEditName(int n) {
    return '변경$n';
  }

  @override
  String historyCount(int n, int max) {
    return '$n / 최대 $max';
  }

  @override
  String get historyHint =>
      '고르면 그 칸의 소리와 설정으로 돌아가요. [변경 저장]은 늘 원본에서 새 칸을 맨 뒤에 만들고, 다른 칸은 그대로 남아요.';

  @override
  String historyBlockedCount(int max) {
    return '변경 기록은 최대 $max개까지예요. 쓰지 않는 칸을 삭제하면 다시 만들 수 있어요.';
  }

  @override
  String get historyBlockedDisk => '디스크 여유가 모자라 더 만들 수 없어요.';

  @override
  String historyDisk(String size) {
    return '작업 사본 $size';
  }

  @override
  String get presetVoice => '음성 정리';

  @override
  String get presetHum50 => '험 제거 50 Hz';

  @override
  String get presetHum60 => '험 제거 60 Hz';

  @override
  String get presetRadio => '라디오 목소리';

  @override
  String get presetMuffled => '먹먹하게';

  @override
  String get presetLevel => '볼륨 맞추기';

  @override
  String get presetsBuiltIn => '기본';

  @override
  String get presetsYours => '내 프리셋';

  @override
  String get presetsEmpty => '아직 없어요. 아래 필터를 맞춰 두고 저장해 보세요.';

  @override
  String get presetHint => '누르면 필터 값만 채워져요. 소리에는 [변경 저장]을 눌러야 적용돼요.';

  @override
  String get presetSave => '현재 설정을 프리셋으로 저장';

  @override
  String get presetNameLabel => '프리셋 이름';

  @override
  String get presetSaveAction => '저장';

  @override
  String get presetDelete => '프리셋 삭제';

  @override
  String get presetNothingToSave => '저장할 필터가 없어요. 필터를 하나 이상 켜 주세요.';

  @override
  String presetSaved(String name) {
    return '$name 프리셋을 저장했어요';
  }

  @override
  String presetFull(int max) {
    return '프리셋은 최대 $max개까지 저장할 수 있어요.';
  }

  @override
  String get filterNoise => '노이즈 억제';

  @override
  String get filterGain => '게인';

  @override
  String get filterHighPass => '하이패스 (저음 깎기)';

  @override
  String get filterLowPass => '로우패스 (고음 깎기)';

  @override
  String get filterBandPass => '밴드패스';

  @override
  String get filterNotch => '노치 (험 제거)';

  @override
  String get filterPeak => 'EQ 밴드';

  @override
  String get filterCompressor => '컴프레서';

  @override
  String get filterLimiter => '리미터';

  @override
  String get paramFreq => '주파수';

  @override
  String get paramOrder => '기울기';

  @override
  String get paramQ => 'Q';

  @override
  String get paramGain => '게인';

  @override
  String get paramThreshold => '문턱';

  @override
  String get paramRatio => '비율';

  @override
  String get paramAttack => '어택';

  @override
  String get paramRelease => '릴리스';

  @override
  String get paramKnee => '무릎';

  @override
  String get paramMakeup => '메이크업';

  @override
  String get paramCeiling => '천장';

  @override
  String get paramStrength => '강도';

  @override
  String get filterApply => '변경 저장';

  @override
  String get filterApplyHint => '재생하지 않고 소리에 바로 적용해요. 왼쪽 기록에서 되돌릴 수 있어요.';

  @override
  String get filterPreview => '미리듣기';

  @override
  String get filterPreviewHint => '켜면 필터 값을 바꾸는 대로 재생에 바로 들려요.';

  @override
  String get filterPreviewOn => '재생에 걸려 있어요. 파일은 [변경 저장]을 눌러야 바뀌어요.';

  @override
  String filterPreviewFailed(String message) {
    return '미리듣기를 걸지 못했어요: $message';
  }

  @override
  String get dockTitle => '소리 다듬기';

  @override
  String get dockEffects => '이펙트';

  @override
  String get effectsHint => '파일 전체를 재서 거는 효과예요. [변경 저장]이나 내보내기를 할 때 적용돼요.';

  @override
  String get effectsPreviewHint => '미리듣기로는 들리지 않아요. [변경 저장]을 누르면 적용돼요.';

  @override
  String get filterNormalizePeak => '피크 정규화';

  @override
  String get filterNormalizeLoudness => '음량 정규화 (LUFS)';

  @override
  String get filterFade => '페이드 인·아웃';

  @override
  String get paramTarget => '목표';

  @override
  String get paramFadeIn => '페이드 인';

  @override
  String get paramFadeOut => '페이드 아웃';

  @override
  String get presetPodcast => '팟캐스트';

  @override
  String normalizeGain(String db) {
    return '$db dB';
  }

  @override
  String normalizeGainLimited(String db) {
    return '$db dB, 트루 피크 한도';
  }

  @override
  String filterApplying(int percent) {
    return '반영하는 중… $percent%';
  }

  @override
  String get filterApplyNone => '켜진 필터가 없어요. 필터를 켜거나 프리셋을 골라 주세요.';

  @override
  String filterApplied(int n) {
    return '변경$n을 만들었어요';
  }

  @override
  String filterApplyFailed(String message) {
    return '반영하지 못했어요: $message';
  }

  @override
  String get filterApplyCancelled => '반영을 중지했어요';

  @override
  String get filterReset => '모두 끄기';

  @override
  String memoryLabel(String size) {
    return '메모리 $size';
  }

  @override
  String memoryTooltip(String current, String peak) {
    return '현재 $current · 최고 $peak';
  }

  @override
  String get historySave => '저장';

  @override
  String get historyDelete => '삭제';

  @override
  String historyDeleteTitle(String name) {
    return '$name을(를) 삭제할까요?';
  }

  @override
  String get historyDeleteBody =>
      '이 변경본의 소리 파일과 기록을 지웁니다. 되돌릴 수 없어요. 뒤의 변경은 그대로 남아요.';

  @override
  String get historyDeleteConfirm => '삭제';

  @override
  String historyDeleted(String name) {
    return '$name을(를) 삭제했어요';
  }

  @override
  String historyRestored(int n) {
    return '보관함에서 변경 기록 $n개를 불러왔어요. 마지막 변경에서 이어 가요.';
  }

  @override
  String get settingsSectionArchive => '변경 보관함';

  @override
  String get archiveHint =>
      '[변경 저장]으로 만든 변경본은 여기에 보관돼요. 원본을 다시 열면 변경 기록이 되살아나요.';

  @override
  String archiveUsage(String size, int n) {
    return '$size · 원본 $n개';
  }

  @override
  String get archiveEmpty => '보관된 변경본이 없어요.';

  @override
  String archiveSourceEdits(int n, String size) {
    return '변경 $n개 · $size';
  }

  @override
  String get archiveMissing => '원본 없음';

  @override
  String get archiveDeleteSource => '이 파일의 변경본 지우기';

  @override
  String get archiveDeleteMissing => '원본 없는 기록 모두 지우기';

  @override
  String archiveDeleteTitle(String name, int n) {
    return '$name의 변경본 $n개를 지울까요?';
  }

  @override
  String archiveDeleteMissingTitle(int n) {
    return '원본을 찾을 수 없는 기록 $n개를 지울까요?';
  }

  @override
  String get archiveDeleteBody => '보관함의 소리 파일과 기록을 지웁니다. 되돌릴 수 없어요.';

  @override
  String archiveFolder(String path) {
    return '보관 위치: $path';
  }

  @override
  String get archiveLimit => '용량 상한';

  @override
  String get archiveLimitNone => '없음';

  @override
  String get archiveLimitHint =>
      '넘으면 가장 오래전에 반영한 원본의 기록부터 지웁니다 (지금 열어 둔 파일의 기록은 남깁니다).';

  @override
  String archiveLimitConfirmTitle(String limit) {
    return '용량 상한을 $limit(으)로 줄일까요?';
  }

  @override
  String archiveLimitConfirmBody(int count, String size) {
    return '원본 $count개의 변경 기록($size)이 지금 지워집니다. 되돌릴 수 없어요.';
  }

  @override
  String get archiveLimitApply => '줄이고 지우기';

  @override
  String archivePruned(int count) {
    return '보관함 상한을 넘어 오래된 원본 $count개의 기록을 지웠어요';
  }

  @override
  String get archiveImport => '가져오기…';

  @override
  String get archiveExport => '다른 컴퓨터로 옮기게 내보내기';

  @override
  String archiveExportTitle(String name) {
    return '$name 변경 기록 내보내기';
  }

  @override
  String archiveExportBody(String summary) {
    return '$summary을(를) zip 파일 하나로 묶습니다. 다른 컴퓨터의 설정 → 변경 보관함 → [가져오기]로 들여오면 이어서 쓸 수 있어요.';
  }

  @override
  String archiveIncludeSource(String size) {
    return '원본 파일도 넣기 ($size)';
  }

  @override
  String get archiveIncludeSourceMissing => '원본 파일도 넣기 (원본을 찾을 수 없음)';

  @override
  String get archiveIncludeSourceHint =>
      '옮길 컴퓨터에 원본이 없으면 넣으세요. 가져올 때 zip 옆에 풀립니다.';

  @override
  String get archiveExportAction => '내보내기';

  @override
  String archiveBundleName(String name) {
    return '$name 변경 기록.zip';
  }

  @override
  String get archiveExporting => '내보내는 중…';

  @override
  String get archiveImporting => '가져오는 중…';

  @override
  String archiveExported(String path) {
    return '내보냈어요: $path';
  }

  @override
  String archiveExportFailed(String message) {
    return '내보내지 못했어요: $message';
  }

  @override
  String archiveImported(String name, int count) {
    return '$name: 변경 $count개를 가져왔어요.';
  }

  @override
  String archiveImportSkipped(int count) {
    return '이미 있는 $count개는 건너뛰었어요.';
  }

  @override
  String archiveImportExtracted(String path) {
    return '원본을 $path에 풀었어요. 그 파일을 열면 이어서 쓸 수 있어요.';
  }

  @override
  String archiveImportLinked(String path) {
    return '이 컴퓨터의 원본($path)에 연결했어요.';
  }

  @override
  String get archiveImportNoSource =>
      '원본이 이 컴퓨터에 없어요. 같은 원본 파일을 열면 이 기록이 이어집니다.';

  @override
  String archiveImportFailed(String message) {
    return '가져오지 못했어요: $message';
  }

  @override
  String get archiveImportCancelled => '가져오기를 중지했어요';

  @override
  String get tabHome => '홈';

  @override
  String get tabPlaying => '재생 중 — 눌러서 일시정지';

  @override
  String tabClose(String shortcut) {
    return '탭 닫기 ($shortcut)';
  }

  @override
  String get noiseBakedHint => '이 칸에 들어가 있어요. 강도를 바꾸거나 끄면 원본에서 다시 만듭니다';

  @override
  String noiseRebuilt(int number) {
    return '변경$number을 원본에서 다시 만들었어요';
  }

  @override
  String get tabList => '열린 탭 목록';

  @override
  String get editMenu => '구간 편집';

  @override
  String get editCut => '잘라내기';

  @override
  String get editKeep => '선택 구간만 남기기';

  @override
  String get editSilence => '무음으로 바꾸기';

  @override
  String get editInsertSilence => '무음 넣기…';

  @override
  String editCutLabel(String range) {
    return '잘라내기 $range';
  }

  @override
  String editKeepLabel(String range) {
    return '남기기 $range';
  }

  @override
  String editSilenceLabel(String range) {
    return '무음으로 $range';
  }

  @override
  String editInsertLabel(String at, String seconds) {
    return '무음 넣기 $at ($seconds초)';
  }

  @override
  String editTimelineCount(int n) {
    return '구간 편집 $n번';
  }

  @override
  String get editNothingLeft => '모두 잘라 내면 남는 소리가 없어요';

  @override
  String get editBusy => '반영하는 동안에는 편집할 수 없어요';

  @override
  String get insertSilenceTitle => '무음 넣기';

  @override
  String insertSilenceBody(String at) {
    return '$at 위치에 넣을 무음 길이';
  }

  @override
  String get insertSilenceSeconds => '초';

  @override
  String get insertSilenceInvalid => '0.01–600초 사이로 적어 주세요';

  @override
  String get insertSilenceConfirm => '넣기';

  @override
  String get previewBaseMaking => '편집한 구간으로 미리듣기를 준비하는 중…';

  @override
  String get editTrimSilence => '앞뒤 무음 자르기…';

  @override
  String get editShortenSilence => '긴 무음 줄이기…';

  @override
  String get silenceTrimTitle => '앞뒤 무음 자르기';

  @override
  String get silenceShortenTitle => '긴 무음 줄이기';

  @override
  String get silenceThreshold => '무음 문턱';

  @override
  String get silencePad => '소리 앞뒤에 남길 여백';

  @override
  String get silenceLonger => '이보다 긴 무음을';

  @override
  String get silenceKeep => '이 길이로 줄이기';

  @override
  String get silenceInvalid => '문턱은 −90–−10 dBFS, 길이는 0–60초 (줄인 길이는 기준보다 짧게)';

  @override
  String get silenceConfirm => '찾아서 자르기';

  @override
  String get silenceScanning => '무음을 찾는 중…';

  @override
  String editTrimLabel(String removed) {
    return '앞뒤 무음 자르기 ($removed초)';
  }

  @override
  String editShortenLabel(String count, String removed) {
    return '긴 무음 줄이기 $count곳 ($removed초 줄임)';
  }

  @override
  String silenceLevels(String floor, String median) {
    return '이 소리: 바닥 잡음 약 $floor dBFS · 보통 소리 약 $median dBFS';
  }

  @override
  String get silenceLevelsPending => '파형을 그리는 중이라 음량 분포를 아직 몰라요';

  @override
  String silenceUseSuggested(String threshold) {
    return '권장 $threshold dBFS 넣기';
  }

  @override
  String silenceNoneEnds(String threshold) {
    return '맨 앞과 맨 뒤에 $threshold dBFS보다 조용한 곳이 없어요 — 소리로 시작해 소리로 끝나요. 중간의 무음은 [긴 무음 줄이기]로 줄여요.';
  }

  @override
  String silenceNoneLong(String threshold, String longer, String longest) {
    return '$threshold dBFS보다 조용한 곳이 $longer초 넘게 이어지지 않아요 (가장 긴 곳 $longest초). 기준 길이를 줄이거나 문턱을 올려 보세요.';
  }

  @override
  String cutPreviewSummary(
    String count,
    String removed,
    String before,
    String after,
  ) {
    return '자를 곳 $count군데 · $removed초 줄어요 ($before → $after)';
  }

  @override
  String get cutPreviewPrev => '앞 자를 곳 (1초 앞부터 듣기)';

  @override
  String get cutPreviewNext => '다음 자를 곳 (1초 앞부터 듣기)';

  @override
  String get cutPreviewCancel => '취소';

  @override
  String get cutPreviewConfirm => '자르기';

  @override
  String get waveChannelsToggle => '좌·우 채널 따로 보기·합쳐 보기';

  @override
  String get paneSplitterHint => '끌어서 파형·스펙트로그램 높이 조절 (두 번 누르면 처음대로)';

  @override
  String get loudnessToggle => '음량 정보 보이기·숨기기';

  @override
  String get loudnessScopeFile => '파일 전체';

  @override
  String get loudnessScopeSelection => '선택 구간';

  @override
  String get loudnessMeasuring => '재는 중…';

  @override
  String get loudnessUnknown => '잴 수 없어요';

  @override
  String get loudnessIntegrated => '통합';

  @override
  String get loudnessIntegratedTip =>
      '통합 음량 (ITU-R BS.1770): 전체를 사람 귀에 맞춰 평균한 크기. 팟캐스트 −16, 방송 −23 LUFS가 흔한 목표예요.';

  @override
  String get loudnessShortTerm => '단기 최대';

  @override
  String get loudnessShortTermTip => '3초 창으로 잰 음량 가운데 가장 큰 값 (LUFS)';

  @override
  String get loudnessMomentary => '순간 최대';

  @override
  String get loudnessMomentaryTip => '0.4초 창으로 잰 음량 가운데 가장 큰 값 (LUFS)';

  @override
  String get loudnessRange => '음량 범위';

  @override
  String get loudnessRangeTip =>
      'LRA (EBU Tech 3342): 큰 소리와 작은 소리의 차이 (LU). 말소리는 보통 3–8 LU, 크면 컴프레서로 줄여요.';

  @override
  String get loudnessSamplePeak => '샘플 피크';

  @override
  String get loudnessSamplePeakTip => '가장 큰 샘플 값 (dBFS)';

  @override
  String get loudnessTruePeak => '트루 피크';

  @override
  String get loudnessClips => '클립';

  @override
  String get loudnessNoClips => '없음';

  @override
  String get loudnessClipsTip =>
      '끝까지 찬(0 dBFS) 샘플이 3개 넘게 이어지는 곳 — 소리가 잘려 찌그러졌을 수 있어요. 파형 위 붉은 표시를 누르면 그리로 가요.';

  @override
  String get loudnessClipPrev => '앞 클립 (1초 앞부터 듣기)';

  @override
  String get loudnessClipNext => '다음 클립 (1초 앞부터 듣기)';

  @override
  String loudnessTruePeakTip(String ceiling) {
    return '샘플 사이까지 본 실제 봉우리 (dBTP, 4배 오버샘플링). $ceiling dBTP를 넘으면 변환·압축 뒤 찌그러질 수 있어요.';
  }

  @override
  String loudnessClipCount(String count) {
    return '$count곳';
  }

  @override
  String get batchTitle => '여러 파일 처리';

  @override
  String get batchHomeAction => '여러 파일 처리';

  @override
  String get batchLeaveTitle => '처리를 멈출까요?';

  @override
  String get batchLeaveBody => '지금 파일을 멈추고 남은 파일은 처리하지 않아요. 이미 만든 파일은 그대로 남아요.';

  @override
  String get batchLeaveKeep => '계속 처리';

  @override
  String get batchLeaveStop => '멈추고 나가기';

  @override
  String get batchAddFiles => '파일 추가…';

  @override
  String get batchClear => '모두 빼기';

  @override
  String get batchEmpty =>
      '처리할 오디오 파일을 여기에 놓거나 [파일 추가]로 고르세요.\n같은 프리셋을 모든 파일에 걸어 하나씩 내보내요.';

  @override
  String get batchNoiseSkipped => '노이즈만 있는 곳이 없어 노이즈 억제는 뺐어요';

  @override
  String get batchMissing => '파일이 없어요';

  @override
  String get batchCancelledItem => '멈췄어요';

  @override
  String get batchRemove => '목록에서 빼기';

  @override
  String get batchPreset => '프리셋';

  @override
  String get batchConvertOnly => '형식만 바꾸기 (필터 없음)';

  @override
  String get batchPresetNone => '거는 필터·이펙트가 없어요';

  @override
  String get batchNoise => '노이즈 억제';

  @override
  String get batchNoiseHint => '파일마다 가장 조용한 곳을 노이즈로 재서 걸고, 배경 소리가 바뀌면 따라가요';

  @override
  String get batchStrength => '강도';

  @override
  String get batchSaveTo => '저장 위치';

  @override
  String get batchBesideOriginal => '원본 옆에';

  @override
  String get batchOneFolder => '한 폴더에';

  @override
  String get batchSuffix => '이름 뒤에 붙일 말';

  @override
  String get batchStop => '중지';

  @override
  String get batchRestart => '모두 다시 처리';

  @override
  String batchSkippedFiles(String count) {
    return '오디오가 아닌 파일 $count개는 뺐어요';
  }

  @override
  String batchFileCount(String count) {
    return '파일 $count개';
  }

  @override
  String batchClips(String count) {
    return '클립 $count곳';
  }

  @override
  String batchFailed(String message) {
    return '실패: $message';
  }

  @override
  String batchSuffixHint(String example) {
    return '예: $example · 같은 이름이 있으면 번호를 붙여요';
  }

  @override
  String batchRunning(String current, String total) {
    return '$current / $total 처리 중…';
  }

  @override
  String batchDone(String done, String failed) {
    return '끝났어요 — $done개 완료, $failed개 실패';
  }

  @override
  String batchStart(String count) {
    return '$count개 처리 시작';
  }

  @override
  String get batchStartEmpty => '처리 시작';

  @override
  String get filterDcRemove => 'DC 오프셋 제거';

  @override
  String get filterDcRemoveHint =>
      '파형이 한쪽으로 치우쳐 있으면(0 Hz 성분) 가운데로 되돌려요. 들리는 소리는 바뀌지 않고, 헤드룸이 늘고 자른 곳의 딸깍 소리가 줄어요.';

  @override
  String get filterLowShelf => '로우 셸프 (저음 전체)';

  @override
  String get filterHighShelf => '하이 셸프 (고음 전체)';

  @override
  String get filterTilt => '틸트 EQ (밝게·어둡게)';

  @override
  String get filterDeEsser => '디에서 (치찰음 줄이기)';

  @override
  String get paramReduction => '최대 감소';

  @override
  String get presetVoiceEnhance => '음성 강조';

  @override
  String get filterAiDenoise => 'AI 음성 노이즈 제거';

  @override
  String get filterAiDenoiseHint =>
      '말소리를 배운 작은 모델(RNNoise)이 목소리만 남기고 팬·키보드·거리 소음을 줄여요. 노이즈만 있는 구간이 없어도 돼요. 음악에는 쓰지 마세요 — 악기 소리도 잡음으로 보고 지워요.';

  @override
  String get paramAmount => '세기';

  @override
  String get presetVoiceAi => 'AI 음성 정리';

  @override
  String get filterHumRemove => '험 제거 (배음까지)';

  @override
  String get filterGate => '노이즈 게이트 (말 사이 낮추기)';

  @override
  String get filterGateHint =>
      '말 사이처럼 문턱보다 조용한 곳을 더 조용하게 해요. 비율이 크면 게이트처럼 거의 끊고, 작으면 부드럽게 줄여요. 말끝이 잘리면 문턱을 낮추거나 유지를 늘리세요.';

  @override
  String get paramHarmonics => '배음 수';

  @override
  String get paramHold => '유지';

  @override
  String get humDetect => '자동으로 찾기';

  @override
  String get humDetectHint => '파일에서 전원 험의 정확한 주파수를 찾아 넣어요.';

  @override
  String get humDetecting => '찾는 중…';

  @override
  String humFound(String freq) {
    return '$freq에서 찾았어요';
  }

  @override
  String get humNotFound => '뚜렷한 험이 없어요.';

  @override
  String get humDetectFailed => '파일을 읽지 못했어요.';

  @override
  String get filterLimiterHint =>
      '샘플 사이에서 솟는 봉우리(트루 피크)까지 보고 천장 아래로 지켜요. 손실 압축·재생 장치에서 찌그러지지 않게 보통 −1 dBTP로 둬요.';

  @override
  String get normalizeLoudnessHint =>
      '목표까지 올리다 트루 피크가 −1 dBTP에 닿으면 거기서 멈춰요. 더 크게 하려면 필터의 컴프레서·리미터로 봉우리를 먼저 눌러 두세요.';

  @override
  String get filterNoiseHint =>
      '가장 조용한 곳(또는 고른 구간)에서 잰 노이즈로 시작해, 배경 소리가 커지거나 작아지면 따라가요. 노이즈만 1–2초 이어지는 곳이 가끔 있어야 잘 따라가요.';

  @override
  String get playerSelectionSpectrum => '이 구간의 스펙트럼 보기';

  @override
  String get spectrumTitle => '구간 스펙트럼';

  @override
  String get spectrumMeasuring => '주파수를 재는 중…';

  @override
  String get spectrumFailed =>
      '스펙트럼을 재지 못했어요. 구간이 너무 짧으면(1024프레임보다 짧으면) 잴 수 없어요.';

  @override
  String get spectrumHint =>
      '곡선이나 봉우리를 눌러 주파수를 고르면 필터에 넘길 수 있어요. 험은 말소리가 쉬는 곳을 골라야 잘 보여요.';

  @override
  String spectrumReadout(String hz, String db) {
    return '$hz · $db dB';
  }

  @override
  String spectrumResolution(int fft, String hz) {
    return '창 $fft · $hz Hz 간격';
  }

  @override
  String get spectrumPeaks => '두드러진 봉우리 (주변보다 솟은 정도)';

  @override
  String get spectrumNoPeaks => '주변보다 6 dB 넘게 솟은 곳이 없어요.';

  @override
  String spectrumPeakTip(String db) {
    return '크기 $db dB';
  }

  @override
  String get spectrumPickFirst => '주파수를 먼저 고르세요';

  @override
  String spectrumPicked(String hz) {
    return '고른 주파수 $hz';
  }

  @override
  String get spectrumToNotch => '노치로 깎기';

  @override
  String spectrumToPeak(String db) {
    return 'EQ 밴드로 $db dB';
  }

  @override
  String get spectrumToHum => '험 제거 기본음으로';

  @override
  String spectrumApplied(String filter, String hz) {
    return '$filter — $hz에 맞추고 켰어요. 미리듣기로 들어 보고 [변경 저장]으로 파일에 넣어요.';
  }

  @override
  String get playerSpeedTip => '재생 속도 — 음높이는 그대로 ([ / ] 키)';

  @override
  String playerSpeedNormal(String speed) {
    return '$speed (원래 빠르기)';
  }

  @override
  String get shortcutsTooltip => '단축키';

  @override
  String get shortcutsTitle => '단축키';

  @override
  String get shortcutsGroupApp => '앱';

  @override
  String get shortcutsGroupPlay => '재생';

  @override
  String get shortcutsGroupView => '확대·이동';

  @override
  String get shortcutsGroupSelect => '구간 선택·편집';

  @override
  String get scOpen => '파일 열기';

  @override
  String get scRecord => '녹음';

  @override
  String get scBatch => '여러 파일 처리';

  @override
  String get scSettings => '설정';

  @override
  String get scShortcuts => '이 단축키 표';

  @override
  String get scCloseTab => '탭 닫기';

  @override
  String get scNextTab => '다음 탭';

  @override
  String get scPrevTab => '이전 탭';

  @override
  String get scHome => '홈 탭으로';

  @override
  String get scPlayPause => '재생 / 일시정지';

  @override
  String get scBack5 => '5초 뒤로';

  @override
  String get scFwd5 => '5초 앞으로';

  @override
  String get scStart => '처음으로';

  @override
  String get scSlower => '재생 속도 한 단계 느리게';

  @override
  String get scFaster => '재생 속도 한 단계 빠르게';

  @override
  String get scZoomTime => '시간 확대·축소 (가리킨 지점 고정)';

  @override
  String get scPan => '좌우 이동';

  @override
  String get scZoomFreq => '세로 확대·축소 (파형은 진폭, 스펙트로그램은 주파수)';

  @override
  String get scPanFreq => '주파수 위아래 이동';

  @override
  String get scPinch => '트랙패드 모으기 / 밀기';

  @override
  String get scDragPan => '그림을 끌어 이동';

  @override
  String get scSelect => '구간 선택';

  @override
  String get scEdge => '구간 끝 조절';

  @override
  String get scCut => '선택 구간 잘라내기';

  @override
  String get scWheel => '휠';

  @override
  String get scDrag => '끌기';

  @override
  String get scDragEdge => '구간 끝 끌기';
}
