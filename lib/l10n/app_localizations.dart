import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ko.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ko'),
  ];

  /// No description provided for @aboutTooltip.
  ///
  /// In ko, this message translates to:
  /// **'정보'**
  String get aboutTooltip;

  /// No description provided for @aboutVersion.
  ///
  /// In ko, this message translates to:
  /// **'버전 {version} (빌드 {build})'**
  String aboutVersion(String version, String build);

  /// No description provided for @aboutOpenSourceLicenses.
  ///
  /// In ko, this message translates to:
  /// **'오픈소스 라이선스'**
  String get aboutOpenSourceLicenses;

  /// No description provided for @aboutRepository.
  ///
  /// In ko, this message translates to:
  /// **'GitHub'**
  String get aboutRepository;

  /// No description provided for @commonClose.
  ///
  /// In ko, this message translates to:
  /// **'닫기'**
  String get commonClose;

  /// No description provided for @aboutMenuItem.
  ///
  /// In ko, this message translates to:
  /// **'{appName} 정보'**
  String aboutMenuItem(String appName);

  /// No description provided for @themeSystem.
  ///
  /// In ko, this message translates to:
  /// **'시스템 설정 따르기'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In ko, this message translates to:
  /// **'라이트'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In ko, this message translates to:
  /// **'다크'**
  String get themeDark;

  /// No description provided for @languageSystemShort.
  ///
  /// In ko, this message translates to:
  /// **'시스템'**
  String get languageSystemShort;

  /// No description provided for @settingsTooltip.
  ///
  /// In ko, this message translates to:
  /// **'설정'**
  String get settingsTooltip;

  /// No description provided for @settingsTitle.
  ///
  /// In ko, this message translates to:
  /// **'설정'**
  String get settingsTitle;

  /// No description provided for @settingsSectionAppearance.
  ///
  /// In ko, this message translates to:
  /// **'외형'**
  String get settingsSectionAppearance;

  /// No description provided for @settingsLanguage.
  ///
  /// In ko, this message translates to:
  /// **'언어'**
  String get settingsLanguage;

  /// No description provided for @settingsMode.
  ///
  /// In ko, this message translates to:
  /// **'모드'**
  String get settingsMode;

  /// No description provided for @settingsModeSystem.
  ///
  /// In ko, this message translates to:
  /// **'시스템'**
  String get settingsModeSystem;

  /// No description provided for @settingsPalette.
  ///
  /// In ko, this message translates to:
  /// **'색 구성'**
  String get settingsPalette;

  /// No description provided for @settingsPaletteSaturn.
  ///
  /// In ko, this message translates to:
  /// **'새턴'**
  String get settingsPaletteSaturn;

  /// No description provided for @settingsPaletteTeal.
  ///
  /// In ko, this message translates to:
  /// **'청록'**
  String get settingsPaletteTeal;

  /// No description provided for @settingsPaletteAmber.
  ///
  /// In ko, this message translates to:
  /// **'호박'**
  String get settingsPaletteAmber;

  /// No description provided for @settingsPaletteRose.
  ///
  /// In ko, this message translates to:
  /// **'장미'**
  String get settingsPaletteRose;

  /// No description provided for @settingsPaletteSlate.
  ///
  /// In ko, this message translates to:
  /// **'슬레이트'**
  String get settingsPaletteSlate;

  /// No description provided for @settingsPaletteHighContrast.
  ///
  /// In ko, this message translates to:
  /// **'고대비'**
  String get settingsPaletteHighContrast;

  /// No description provided for @aboutTagline.
  ///
  /// In ko, this message translates to:
  /// **'재생·녹음부터 파형 분석, 변환, 효과까지 다루는 오디오 작업대'**
  String get aboutTagline;

  /// No description provided for @aboutDescription.
  ///
  /// In ko, this message translates to:
  /// **'오디오 파일을 재생하고 녹음하며, 파형과 스펙트럼으로 소리를 분석합니다. 포맷·샘플레이트 변환과 효과 처리도 한 곳에서 합니다.'**
  String get aboutDescription;

  /// No description provided for @homeEmptyTitle.
  ///
  /// In ko, this message translates to:
  /// **'오디오 파일을 여기에 끌어다 놓으세요'**
  String get homeEmptyTitle;

  /// No description provided for @homeEmptyAction.
  ///
  /// In ko, this message translates to:
  /// **'파일 열기'**
  String get homeEmptyAction;

  /// No description provided for @updateCheckMenuItem.
  ///
  /// In ko, this message translates to:
  /// **'업데이트 확인'**
  String get updateCheckMenuItem;

  /// No description provided for @updateChecking.
  ///
  /// In ko, this message translates to:
  /// **'업데이트를 확인하는 중…'**
  String get updateChecking;

  /// No description provided for @updateAvailableTitle.
  ///
  /// In ko, this message translates to:
  /// **'새 버전이 있습니다'**
  String get updateAvailableTitle;

  /// No description provided for @updateAvailableBody.
  ///
  /// In ko, this message translates to:
  /// **'{appName} {latest} 버전이 나왔습니다. (현재 {current})'**
  String updateAvailableBody(String appName, String current, String latest);

  /// No description provided for @updateReleaseNotes.
  ///
  /// In ko, this message translates to:
  /// **'변경 내용'**
  String get updateReleaseNotes;

  /// 업데이트 알림의 변경 항목 아래. 개수 제한으로 뺀 항목이 있을 때.
  ///
  /// In ko, this message translates to:
  /// **'외 {count}건'**
  String updateMoreChanges(int count);

  /// No description provided for @updateViewReleaseNotes.
  ///
  /// In ko, this message translates to:
  /// **'릴리스 노트 보기'**
  String get updateViewReleaseNotes;

  /// No description provided for @updateNow.
  ///
  /// In ko, this message translates to:
  /// **'지금 업데이트'**
  String get updateNow;

  /// No description provided for @updateLater.
  ///
  /// In ko, this message translates to:
  /// **'나중에'**
  String get updateLater;

  /// No description provided for @updateSkipVersion.
  ///
  /// In ko, this message translates to:
  /// **'이 버전 건너뛰기'**
  String get updateSkipVersion;

  /// No description provided for @updateDownloading.
  ///
  /// In ko, this message translates to:
  /// **'내려받는 중…'**
  String get updateDownloading;

  /// No description provided for @updateVerifying.
  ///
  /// In ko, this message translates to:
  /// **'파일을 확인하는 중…'**
  String get updateVerifying;

  /// No description provided for @updateDownloadProgress.
  ///
  /// In ko, this message translates to:
  /// **'{received} / {total}'**
  String updateDownloadProgress(String received, String total);

  /// No description provided for @updateCancel.
  ///
  /// In ko, this message translates to:
  /// **'취소'**
  String get updateCancel;

  /// No description provided for @updateFailedTitle.
  ///
  /// In ko, this message translates to:
  /// **'업데이트하지 못했습니다'**
  String get updateFailedTitle;

  /// No description provided for @updateCheckFailedTitle.
  ///
  /// In ko, this message translates to:
  /// **'업데이트를 확인하지 못했습니다'**
  String get updateCheckFailedTitle;

  /// No description provided for @updateErrorNetwork.
  ///
  /// In ko, this message translates to:
  /// **'업데이트 서버에 연결하지 못했습니다. 인터넷 연결을 확인한 뒤 다시 시도해 주세요.'**
  String get updateErrorNetwork;

  /// No description provided for @updateErrorChecksum.
  ///
  /// In ko, this message translates to:
  /// **'내려받은 파일이 올바르지 않아 설치하지 않았습니다. 잠시 뒤에 다시 시도해 주세요.'**
  String get updateErrorChecksum;

  /// No description provided for @updateErrorInstall.
  ///
  /// In ko, this message translates to:
  /// **'설치를 시작하지 못했습니다.'**
  String get updateErrorInstall;

  /// No description provided for @updateErrorGeneric.
  ///
  /// In ko, this message translates to:
  /// **'업데이트 서버에서 예상하지 못한 응답을 받았습니다. 잠시 뒤에 다시 시도해 주세요.'**
  String get updateErrorGeneric;

  /// No description provided for @updateUpToDateTitle.
  ///
  /// In ko, this message translates to:
  /// **'최신 버전입니다'**
  String get updateUpToDateTitle;

  /// No description provided for @updateUpToDateBody.
  ///
  /// In ko, this message translates to:
  /// **'{version} 버전을 사용 중입니다.'**
  String updateUpToDateBody(String version);

  /// No description provided for @updateUnavailableTitle.
  ///
  /// In ko, this message translates to:
  /// **'직접 설치해 주세요'**
  String get updateUnavailableTitle;

  /// No description provided for @updateUnavailableBody.
  ///
  /// In ko, this message translates to:
  /// **'{latest} 버전이 있지만 앱에서 자동으로 설치할 수 없습니다. 릴리스 페이지에서 받아 주세요.'**
  String updateUnavailableBody(String latest);

  /// No description provided for @updateOpenReleasePage.
  ///
  /// In ko, this message translates to:
  /// **'릴리스 페이지 열기'**
  String get updateOpenReleasePage;

  /// No description provided for @updateBrowserDownloadTitle.
  ///
  /// In ko, this message translates to:
  /// **'브라우저에서 내려받습니다'**
  String get updateBrowserDownloadTitle;

  /// No description provided for @updateBrowserDownloadBody.
  ///
  /// In ko, this message translates to:
  /// **'브라우저가 새 버전 내려받기를 시작합니다. 받은 DMG를 열어 {appName} 을(를) Applications 폴더로 끌어다 놓아 주세요. 실행 중이면 종료한 뒤 덮어쓰세요.'**
  String updateBrowserDownloadBody(String appName);

  /// No description provided for @updateMacosOpenedTitle.
  ///
  /// In ko, this message translates to:
  /// **'설치 창이 열렸습니다'**
  String get updateMacosOpenedTitle;

  /// No description provided for @updateMacosOpenedBody.
  ///
  /// In ko, this message translates to:
  /// **'열린 창에서 {appName} 을(를) Applications 폴더로 끌어다 놓아 주세요. 실행 중이면 종료한 뒤 덮어쓰세요.'**
  String updateMacosOpenedBody(String appName);

  /// No description provided for @updateWindowsInstallTitle.
  ///
  /// In ko, this message translates to:
  /// **'설치 프로그램을 열었습니다'**
  String get updateWindowsInstallTitle;

  /// No description provided for @updateWindowsInstallBody.
  ///
  /// In ko, this message translates to:
  /// **'설치하려면 {appName} 을(를) 종료해야 합니다. 설치 프로그램의 안내를 따라 주세요.'**
  String updateWindowsInstallBody(String appName);

  /// No description provided for @updateQuitApp.
  ///
  /// In ko, this message translates to:
  /// **'{appName} 종료'**
  String updateQuitApp(String appName);

  /// No description provided for @updateLinuxInstallTitle.
  ///
  /// In ko, this message translates to:
  /// **'설치를 준비했습니다'**
  String get updateLinuxInstallTitle;

  /// No description provided for @updateLinuxInstallBody.
  ///
  /// In ko, this message translates to:
  /// **'{appName} 을(를) 종료하고 설치합니다. 설치가 끝나면 자동으로 다시 시작됩니다.'**
  String updateLinuxInstallBody(String appName);

  /// No description provided for @updateQuitAndInstall.
  ///
  /// In ko, this message translates to:
  /// **'종료하고 설치'**
  String get updateQuitAndInstall;

  /// No description provided for @updateBusyTitle.
  ///
  /// In ko, this message translates to:
  /// **'지금은 업데이트할 수 없습니다'**
  String get updateBusyTitle;

  /// No description provided for @updateBusyBody.
  ///
  /// In ko, this message translates to:
  /// **'작업이 진행 중입니다. 끝난 뒤에 다시 시도해 주세요.'**
  String get updateBusyBody;

  /// No description provided for @homeDropFormats.
  ///
  /// In ko, this message translates to:
  /// **'WAV · MP3 · FLAC · OGG · M4A · AAC · AIFF · CAF'**
  String get homeDropFormats;

  /// No description provided for @fileTypeAudio.
  ///
  /// In ko, this message translates to:
  /// **'오디오 파일'**
  String get fileTypeAudio;

  /// No description provided for @homeSkippedNonAudio.
  ///
  /// In ko, this message translates to:
  /// **'{count, plural, other{오디오 파일이 아닌 항목 {count}개는 건너뛰었습니다}}'**
  String homeSkippedNonAudio(int count);

  /// No description provided for @historyTitle.
  ///
  /// In ko, this message translates to:
  /// **'기록'**
  String get historyTitle;

  /// No description provided for @historyClear.
  ///
  /// In ko, this message translates to:
  /// **'지우기'**
  String get historyClear;

  /// No description provided for @historyEmpty.
  ///
  /// In ko, this message translates to:
  /// **'아직 연 파일이 없습니다. 위에 끌어다 놓거나 [파일 열기]를 누르세요.'**
  String get historyEmpty;

  /// No description provided for @historyRemove.
  ///
  /// In ko, this message translates to:
  /// **'기록에서 빼기'**
  String get historyRemove;

  /// No description provided for @historyMissing.
  ///
  /// In ko, this message translates to:
  /// **'파일 없음'**
  String get historyMissing;

  /// No description provided for @historyMissingSnack.
  ///
  /// In ko, this message translates to:
  /// **'{name} 파일을 찾을 수 없습니다'**
  String historyMissingSnack(String name);

  /// No description provided for @historyCleared.
  ///
  /// In ko, this message translates to:
  /// **'기록을 지웠습니다'**
  String get historyCleared;

  /// No description provided for @historyUndo.
  ///
  /// In ko, this message translates to:
  /// **'되돌리기'**
  String get historyUndo;

  /// No description provided for @playerTitle.
  ///
  /// In ko, this message translates to:
  /// **'재생'**
  String get playerTitle;

  /// No description provided for @playerPlay.
  ///
  /// In ko, this message translates to:
  /// **'재생'**
  String get playerPlay;

  /// No description provided for @playerPause.
  ///
  /// In ko, this message translates to:
  /// **'일시정지'**
  String get playerPause;

  /// No description provided for @playerStop.
  ///
  /// In ko, this message translates to:
  /// **'정지'**
  String get playerStop;

  /// No description provided for @playerRestart.
  ///
  /// In ko, this message translates to:
  /// **'처음으로'**
  String get playerRestart;

  /// No description provided for @playerVolume.
  ///
  /// In ko, this message translates to:
  /// **'음량'**
  String get playerVolume;

  /// No description provided for @playerSampleRate.
  ///
  /// In ko, this message translates to:
  /// **'{khz} kHz'**
  String playerSampleRate(String khz);

  /// No description provided for @playerMono.
  ///
  /// In ko, this message translates to:
  /// **'모노'**
  String get playerMono;

  /// No description provided for @playerStereo.
  ///
  /// In ko, this message translates to:
  /// **'스테레오'**
  String get playerStereo;

  /// No description provided for @playerChannels.
  ///
  /// In ko, this message translates to:
  /// **'{count}채널'**
  String playerChannels(int count);

  /// No description provided for @playerBits.
  ///
  /// In ko, this message translates to:
  /// **'{bits}비트'**
  String playerBits(int bits);

  /// No description provided for @playerError.
  ///
  /// In ko, this message translates to:
  /// **'재생 오류: {message}'**
  String playerError(String message);

  /// No description provided for @playerOpenFailed.
  ///
  /// In ko, this message translates to:
  /// **'{name} 파일을 열 수 없습니다'**
  String playerOpenFailed(String name);

  /// No description provided for @playerBack.
  ///
  /// In ko, this message translates to:
  /// **'돌아가기'**
  String get playerBack;

  /// No description provided for @playerShortcutsHint.
  ///
  /// In ko, this message translates to:
  /// **'Space 재생·일시정지  ·  ←/→ 5초 이동  ·  Home 처음으로  ·  Esc 돌아가기'**
  String get playerShortcutsHint;

  /// No description provided for @playerWaveform.
  ///
  /// In ko, this message translates to:
  /// **'파형 — 눌러서 그 위치로 이동'**
  String get playerWaveform;

  /// No description provided for @playerSpectrogram.
  ///
  /// In ko, this message translates to:
  /// **'스펙트로그램 — 가로는 시간, 세로는 주파수(Hz). 눌러서 그 위치로 이동'**
  String get playerSpectrogram;

  /// No description provided for @playerNoiseReduction.
  ///
  /// In ko, this message translates to:
  /// **'노이즈 감소'**
  String get playerNoiseReduction;

  /// No description provided for @playerNoiseStrength.
  ///
  /// In ko, this message translates to:
  /// **'강도'**
  String get playerNoiseStrength;

  /// No description provided for @playerNoiseAnalyzing.
  ///
  /// In ko, this message translates to:
  /// **'노이즈를 측정하는 중…'**
  String get playerNoiseAnalyzing;

  /// No description provided for @playerNoiseFailed.
  ///
  /// In ko, this message translates to:
  /// **'이 파일에서 노이즈를 측정하지 못했습니다'**
  String get playerNoiseFailed;

  /// No description provided for @playerZoomTime.
  ///
  /// In ko, this message translates to:
  /// **'시간'**
  String get playerZoomTime;

  /// No description provided for @playerZoomFreq.
  ///
  /// In ko, this message translates to:
  /// **'주파수'**
  String get playerZoomFreq;

  /// No description provided for @playerZoomIn.
  ///
  /// In ko, this message translates to:
  /// **'확대'**
  String get playerZoomIn;

  /// No description provided for @playerZoomOut.
  ///
  /// In ko, this message translates to:
  /// **'축소'**
  String get playerZoomOut;

  /// No description provided for @playerZoomFit.
  ///
  /// In ko, this message translates to:
  /// **'전체 보기'**
  String get playerZoomFit;

  /// No description provided for @playerFollow.
  ///
  /// In ko, this message translates to:
  /// **'재생 위치 따라가기'**
  String get playerFollow;

  /// No description provided for @playerWaveformTitle.
  ///
  /// In ko, this message translates to:
  /// **'파형'**
  String get playerWaveformTitle;

  /// No description provided for @playerSpectrogramTitle.
  ///
  /// In ko, this message translates to:
  /// **'스펙트로그램'**
  String get playerSpectrogramTitle;

  /// No description provided for @playerHintTime.
  ///
  /// In ko, this message translates to:
  /// **'휠 확대 · Shift+휠 이동 · Shift+끌기 구간 선택 · 구간 끝 끌어 조절'**
  String get playerHintTime;

  /// No description provided for @playerHintFreq.
  ///
  /// In ko, this message translates to:
  /// **'휠 시간 확대 · Alt+휠 주파수 확대 · Shift+휠 이동 · Shift+끌기 구간 선택 · 구간 끝 끌어 조절'**
  String get playerHintFreq;

  /// No description provided for @playerSelectionLength.
  ///
  /// In ko, this message translates to:
  /// **'{seconds}초'**
  String playerSelectionLength(String seconds);

  /// No description provided for @playerSelectionPlay.
  ///
  /// In ko, this message translates to:
  /// **'구간 재생'**
  String get playerSelectionPlay;

  /// No description provided for @playerSelectionLoop.
  ///
  /// In ko, this message translates to:
  /// **'구간 반복'**
  String get playerSelectionLoop;

  /// No description provided for @playerSelectionAsNoise.
  ///
  /// In ko, this message translates to:
  /// **'노이즈로 사용'**
  String get playerSelectionAsNoise;

  /// No description provided for @playerSelectionClear.
  ///
  /// In ko, this message translates to:
  /// **'선택 해제'**
  String get playerSelectionClear;

  /// No description provided for @playerNoiseFromSelection.
  ///
  /// In ko, this message translates to:
  /// **'선택한 구간 기준'**
  String get playerNoiseFromSelection;

  /// No description provided for @playerNoiseAuto.
  ///
  /// In ko, this message translates to:
  /// **'자동으로'**
  String get playerNoiseAuto;

  /// No description provided for @playerNoiseRangeFailed.
  ///
  /// In ko, this message translates to:
  /// **'선택한 구간이 너무 짧거나 소리가 없어요. 노이즈만 있는 구간을 더 길게 골라 보세요.'**
  String get playerNoiseRangeFailed;

  /// No description provided for @playerExport.
  ///
  /// In ko, this message translates to:
  /// **'내보내기'**
  String get playerExport;

  /// No description provided for @playerExporting.
  ///
  /// In ko, this message translates to:
  /// **'내보내는 중…'**
  String get playerExporting;

  /// No description provided for @exportTitle.
  ///
  /// In ko, this message translates to:
  /// **'내보내기'**
  String get exportTitle;

  /// No description provided for @exportScope.
  ///
  /// In ko, this message translates to:
  /// **'범위'**
  String get exportScope;

  /// No description provided for @exportScopeAll.
  ///
  /// In ko, this message translates to:
  /// **'전체'**
  String get exportScopeAll;

  /// No description provided for @exportScopeSelection.
  ///
  /// In ko, this message translates to:
  /// **'선택 구간'**
  String get exportScopeSelection;

  /// No description provided for @exportFormat.
  ///
  /// In ko, this message translates to:
  /// **'형식'**
  String get exportFormat;

  /// No description provided for @exportBits16.
  ///
  /// In ko, this message translates to:
  /// **'16비트'**
  String get exportBits16;

  /// No description provided for @exportBits24.
  ///
  /// In ko, this message translates to:
  /// **'24비트'**
  String get exportBits24;

  /// No description provided for @exportBits32.
  ///
  /// In ko, this message translates to:
  /// **'32비트 float'**
  String get exportBits32;

  /// No description provided for @exportHint16.
  ///
  /// In ko, this message translates to:
  /// **'CD 음질. 디더를 걸어 양자화 잡음을 흩뜨려요.'**
  String get exportHint16;

  /// No description provided for @exportHint24.
  ///
  /// In ko, this message translates to:
  /// **'작업용 고음질. 16비트 원본은 값이 그대로 보존돼요.'**
  String get exportHint24;

  /// No description provided for @exportHint32.
  ///
  /// In ko, this message translates to:
  /// **'float 그대로. 작업 중간 파일에 알맞아요.'**
  String get exportHint32;

  /// No description provided for @exportDenoise.
  ///
  /// In ko, this message translates to:
  /// **'노이즈 감소 적용'**
  String get exportDenoise;

  /// No description provided for @exportAction.
  ///
  /// In ko, this message translates to:
  /// **'내보내기'**
  String get exportAction;

  /// No description provided for @exportCancel.
  ///
  /// In ko, this message translates to:
  /// **'취소'**
  String get exportCancel;

  /// No description provided for @playerExported.
  ///
  /// In ko, this message translates to:
  /// **'{name}을(를) 내보냈어요'**
  String playerExported(String name);

  /// No description provided for @playerExportFailed.
  ///
  /// In ko, this message translates to:
  /// **'내보내지 못했어요: {message}'**
  String playerExportFailed(String message);

  /// No description provided for @playerExportSameFile.
  ///
  /// In ko, this message translates to:
  /// **'원본 파일 위에는 덮어쓸 수 없어요. 다른 이름을 고르세요.'**
  String get playerExportSameFile;

  /// No description provided for @exportFormatWav.
  ///
  /// In ko, this message translates to:
  /// **'WAV'**
  String get exportFormatWav;

  /// No description provided for @exportFormatFlac.
  ///
  /// In ko, this message translates to:
  /// **'FLAC'**
  String get exportFormatFlac;

  /// No description provided for @exportFlacHint.
  ///
  /// In ko, this message translates to:
  /// **'FLAC을 고르면 무손실 압축으로 저장해요. 소리는 WAV와 같고 파일은 보통 절반쯤이에요.'**
  String get exportFlacHint;

  /// No description provided for @exportBitDepth.
  ///
  /// In ko, this message translates to:
  /// **'비트 수'**
  String get exportBitDepth;

  /// No description provided for @exportRate.
  ///
  /// In ko, this message translates to:
  /// **'샘플레이트'**
  String get exportRate;

  /// No description provided for @exportRateOriginal.
  ///
  /// In ko, this message translates to:
  /// **'원본'**
  String get exportRateOriginal;

  /// No description provided for @exportRateCurrent.
  ///
  /// In ko, this message translates to:
  /// **'현재 {rate} kHz'**
  String exportRateCurrent(String rate);

  /// No description provided for @exportRateHint.
  ///
  /// In ko, this message translates to:
  /// **'원본과 다른 샘플레이트를 고르면 소리를 다시 계산해요. 높여도 손실은 없지만 새 소리가 생기지는 않아요.'**
  String get exportRateHint;

  /// No description provided for @playerExportProgress.
  ///
  /// In ko, this message translates to:
  /// **'내보내는 중… {percent}%'**
  String playerExportProgress(int percent);

  /// No description provided for @playerExportStop.
  ///
  /// In ko, this message translates to:
  /// **'중지'**
  String get playerExportStop;

  /// No description provided for @playerExportCancelled.
  ///
  /// In ko, this message translates to:
  /// **'내보내기를 중지했어요'**
  String get playerExportCancelled;

  /// No description provided for @exportScopeHas.
  ///
  /// In ko, this message translates to:
  /// **'선택 구간 있음'**
  String get exportScopeHas;

  /// No description provided for @exportScopeNone.
  ///
  /// In ko, this message translates to:
  /// **'선택 구간 없음'**
  String get exportScopeNone;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ko'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ko':
      return AppLocalizationsKo();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
