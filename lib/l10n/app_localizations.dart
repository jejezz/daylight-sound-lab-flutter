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

  /// No description provided for @homeRecordAction.
  ///
  /// In ko, this message translates to:
  /// **'녹음'**
  String get homeRecordAction;

  /// No description provided for @recordTitle.
  ///
  /// In ko, this message translates to:
  /// **'녹음'**
  String get recordTitle;

  /// No description provided for @recordStart.
  ///
  /// In ko, this message translates to:
  /// **'녹음 시작'**
  String get recordStart;

  /// No description provided for @recordStop.
  ///
  /// In ko, this message translates to:
  /// **'멈추고 열기'**
  String get recordStop;

  /// No description provided for @recordIdleHint.
  ///
  /// In ko, this message translates to:
  /// **'레벨을 확인하고 녹음을 시작하세요 · 24비트 WAV'**
  String get recordIdleHint;

  /// No description provided for @recordFormat.
  ///
  /// In ko, this message translates to:
  /// **'{rate} kHz · {channels} · 24비트 WAV'**
  String recordFormat(String rate, String channels);

  /// No description provided for @recordMono.
  ///
  /// In ko, this message translates to:
  /// **'모노'**
  String get recordMono;

  /// No description provided for @recordStereo.
  ///
  /// In ko, this message translates to:
  /// **'스테레오'**
  String get recordStereo;

  /// No description provided for @recordSaveTo.
  ///
  /// In ko, this message translates to:
  /// **'저장 위치'**
  String get recordSaveTo;

  /// No description provided for @recordDropped.
  ///
  /// In ko, this message translates to:
  /// **'디스크가 따라오지 못해 {seconds}초를 놓쳤어요'**
  String recordDropped(String seconds);

  /// No description provided for @recordStartFailed.
  ///
  /// In ko, this message translates to:
  /// **'녹음을 시작하지 못했어요: {message}'**
  String recordStartFailed(String message);

  /// No description provided for @recordStopFailed.
  ///
  /// In ko, this message translates to:
  /// **'녹음을 저장하지 못했어요: {message}'**
  String recordStopFailed(String message);

  /// No description provided for @recordDeviceStopped.
  ///
  /// In ko, this message translates to:
  /// **'입력이 멈춰 거기까지 저장했어요: {message}'**
  String recordDeviceStopped(String message);

  /// No description provided for @recordDiscardTitle.
  ///
  /// In ko, this message translates to:
  /// **'녹음을 버릴까요?'**
  String get recordDiscardTitle;

  /// No description provided for @recordDiscardBody.
  ///
  /// In ko, this message translates to:
  /// **'지금까지 녹음한 내용은 저장되지 않아요.'**
  String get recordDiscardBody;

  /// No description provided for @recordDiscard.
  ///
  /// In ko, this message translates to:
  /// **'버리기'**
  String get recordDiscard;

  /// No description provided for @recordKeep.
  ///
  /// In ko, this message translates to:
  /// **'계속 녹음'**
  String get recordKeep;

  /// No description provided for @recordClip.
  ///
  /// In ko, this message translates to:
  /// **'클립'**
  String get recordClip;

  /// No description provided for @recordFilePrefix.
  ///
  /// In ko, this message translates to:
  /// **'녹음'**
  String get recordFilePrefix;

  /// No description provided for @recordDevice.
  ///
  /// In ko, this message translates to:
  /// **'입력 장치'**
  String get recordDevice;

  /// No description provided for @recordDefaultDevice.
  ///
  /// In ko, this message translates to:
  /// **'{name} (기본)'**
  String recordDefaultDevice(String name);

  /// No description provided for @recordNoDevices.
  ///
  /// In ko, this message translates to:
  /// **'입력 장치가 없어요'**
  String get recordNoDevices;

  /// No description provided for @recordFellBack.
  ///
  /// In ko, this message translates to:
  /// **'고른 장치를 찾지 못해 {name}(으)로 열었어요'**
  String recordFellBack(String name);

  /// No description provided for @recordDeviceFailed.
  ///
  /// In ko, this message translates to:
  /// **'입력 장치를 열지 못했어요: {message}'**
  String recordDeviceFailed(String message);

  /// No description provided for @recordPause.
  ///
  /// In ko, this message translates to:
  /// **'일시정지'**
  String get recordPause;

  /// No description provided for @recordResume.
  ///
  /// In ko, this message translates to:
  /// **'이어서 녹음'**
  String get recordResume;

  /// No description provided for @recordPausedLabel.
  ///
  /// In ko, this message translates to:
  /// **'일시정지됨 — 이어서 녹음하면 같은 파일에 붙여요'**
  String get recordPausedLabel;

  /// No description provided for @recordChangeFolder.
  ///
  /// In ko, this message translates to:
  /// **'바꾸기'**
  String get recordChangeFolder;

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

  /// No description provided for @historyShowInFolder.
  ///
  /// In ko, this message translates to:
  /// **'폴더에서 보기'**
  String get historyShowInFolder;

  /// No description provided for @historyPlayPreview.
  ///
  /// In ko, this message translates to:
  /// **'들어 보기'**
  String get historyPlayPreview;

  /// No description provided for @historyStopPreview.
  ///
  /// In ko, this message translates to:
  /// **'멈추기'**
  String get historyStopPreview;

  /// No description provided for @historyPlayFailed.
  ///
  /// In ko, this message translates to:
  /// **'재생하지 못했어요: {message}'**
  String historyPlayFailed(String message);

  /// No description provided for @historyFolderMissing.
  ///
  /// In ko, this message translates to:
  /// **'파일이 있던 폴더도 없어요'**
  String get historyFolderMissing;

  /// No description provided for @recordListen.
  ///
  /// In ko, this message translates to:
  /// **'녹음한 것 들어 보기'**
  String get recordListen;

  /// No description provided for @recordListenStop.
  ///
  /// In ko, this message translates to:
  /// **'멈추기'**
  String get recordListenStop;

  /// No description provided for @recordListenFailed.
  ///
  /// In ko, this message translates to:
  /// **'녹음한 것을 열지 못했어요: {message}'**
  String recordListenFailed(String message);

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
  /// **'Space 재생·일시정지  ·  ←/→ 5초 이동  ·  [ / ] 빠르기  ·  Home 처음으로  ·  Delete 선택 구간 잘라내기  ·  Esc 돌아가기'**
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

  /// No description provided for @playerAmpAxis.
  ///
  /// In ko, this message translates to:
  /// **'진폭'**
  String get playerAmpAxis;

  /// No description provided for @spectrogramScaleTip.
  ///
  /// In ko, this message translates to:
  /// **'주파수 축: 선형 ↔ 로그 (로그는 낮은 소리를 넓게 보여요)'**
  String get spectrogramScaleTip;

  /// No description provided for @spectrogramScaleLinear.
  ///
  /// In ko, this message translates to:
  /// **'선형'**
  String get spectrogramScaleLinear;

  /// No description provided for @spectrogramScaleLog.
  ///
  /// In ko, this message translates to:
  /// **'로그'**
  String get spectrogramScaleLog;

  /// No description provided for @spectrogramSettings.
  ///
  /// In ko, this message translates to:
  /// **'FFT 크기·창 함수'**
  String get spectrogramSettings;

  /// No description provided for @spectrogramFftSize.
  ///
  /// In ko, this message translates to:
  /// **'FFT 크기 (길수록 주파수는 곱고 시간은 뭉개져요)'**
  String get spectrogramFftSize;

  /// No description provided for @spectrogramFftAuto.
  ///
  /// In ko, this message translates to:
  /// **'자동 (확대에 맞춰)'**
  String get spectrogramFftAuto;

  /// No description provided for @spectrogramWindow.
  ///
  /// In ko, this message translates to:
  /// **'창 함수'**
  String get spectrogramWindow;

  /// No description provided for @spectrogramWindowRect.
  ///
  /// In ko, this message translates to:
  /// **'사각 (창 없음)'**
  String get spectrogramWindowRect;

  /// No description provided for @playerHintTime.
  ///
  /// In ko, this message translates to:
  /// **'휠 확대 · Alt+휠 세로 확대 · Shift+휠 이동 · Shift+끌기 구간 선택 · 구간 끝 끌어 조절'**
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

  /// No description provided for @playerSelectionSnapOn.
  ///
  /// In ko, this message translates to:
  /// **'0점 교차에 맞춤: 켬 (구간 끝에서 딸깍 소리가 나지 않게)'**
  String get playerSelectionSnapOn;

  /// No description provided for @playerSelectionSnapOff.
  ///
  /// In ko, this message translates to:
  /// **'0점 교차에 맞춤: 끔'**
  String get playerSelectionSnapOff;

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

  /// No description provided for @exportEffects.
  ///
  /// In ko, this message translates to:
  /// **'이펙트 적용'**
  String get exportEffects;

  /// No description provided for @exportEffectsBaked.
  ///
  /// In ko, this message translates to:
  /// **'{effects} — 이 칸에 이미 들어 있어서 꺼 두었어요'**
  String exportEffectsBaked(String effects);

  /// No description provided for @playerExportedGain.
  ///
  /// In ko, this message translates to:
  /// **'{name}을(를) 내보냈어요 (정규화 {gain})'**
  String playerExportedGain(String name, String gain);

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

  /// No description provided for @editHistoryTitle.
  ///
  /// In ko, this message translates to:
  /// **'변경 기록'**
  String get editHistoryTitle;

  /// No description provided for @dockCollapse.
  ///
  /// In ko, this message translates to:
  /// **'접기'**
  String get dockCollapse;

  /// No description provided for @dockExpand.
  ///
  /// In ko, this message translates to:
  /// **'펼치기'**
  String get dockExpand;

  /// No description provided for @dockPresets.
  ///
  /// In ko, this message translates to:
  /// **'프리셋'**
  String get dockPresets;

  /// No description provided for @dockFilters.
  ///
  /// In ko, this message translates to:
  /// **'필터'**
  String get dockFilters;

  /// No description provided for @historyOriginal.
  ///
  /// In ko, this message translates to:
  /// **'원본'**
  String get historyOriginal;

  /// No description provided for @historyEditName.
  ///
  /// In ko, this message translates to:
  /// **'변경{n}'**
  String historyEditName(int n);

  /// No description provided for @historyCount.
  ///
  /// In ko, this message translates to:
  /// **'{n} / 최대 {max}'**
  String historyCount(int n, int max);

  /// No description provided for @historyHint.
  ///
  /// In ko, this message translates to:
  /// **'고르면 그 칸의 소리와 설정으로 돌아가요. [변경 저장]은 늘 원본에서 새 칸을 맨 뒤에 만들고, 다른 칸은 그대로 남아요.'**
  String get historyHint;

  /// No description provided for @historyBlockedCount.
  ///
  /// In ko, this message translates to:
  /// **'변경 기록은 최대 {max}개까지예요. 쓰지 않는 칸을 삭제하면 다시 만들 수 있어요.'**
  String historyBlockedCount(int max);

  /// No description provided for @historyBlockedDisk.
  ///
  /// In ko, this message translates to:
  /// **'디스크 여유가 모자라 더 만들 수 없어요.'**
  String get historyBlockedDisk;

  /// No description provided for @historyDisk.
  ///
  /// In ko, this message translates to:
  /// **'작업 사본 {size}'**
  String historyDisk(String size);

  /// No description provided for @presetVoice.
  ///
  /// In ko, this message translates to:
  /// **'음성 정리'**
  String get presetVoice;

  /// No description provided for @presetHum50.
  ///
  /// In ko, this message translates to:
  /// **'험 제거 50 Hz'**
  String get presetHum50;

  /// No description provided for @presetHum60.
  ///
  /// In ko, this message translates to:
  /// **'험 제거 60 Hz'**
  String get presetHum60;

  /// No description provided for @presetRadio.
  ///
  /// In ko, this message translates to:
  /// **'라디오 목소리'**
  String get presetRadio;

  /// No description provided for @presetMuffled.
  ///
  /// In ko, this message translates to:
  /// **'먹먹하게'**
  String get presetMuffled;

  /// No description provided for @presetLevel.
  ///
  /// In ko, this message translates to:
  /// **'볼륨 맞추기'**
  String get presetLevel;

  /// No description provided for @presetsBuiltIn.
  ///
  /// In ko, this message translates to:
  /// **'기본'**
  String get presetsBuiltIn;

  /// No description provided for @presetsYours.
  ///
  /// In ko, this message translates to:
  /// **'내 프리셋'**
  String get presetsYours;

  /// No description provided for @presetsEmpty.
  ///
  /// In ko, this message translates to:
  /// **'아직 없어요. 아래 필터를 맞춰 두고 저장해 보세요.'**
  String get presetsEmpty;

  /// No description provided for @presetHint.
  ///
  /// In ko, this message translates to:
  /// **'누르면 필터 값만 채워져요. 소리에는 [변경 저장]을 눌러야 적용돼요.'**
  String get presetHint;

  /// No description provided for @presetSave.
  ///
  /// In ko, this message translates to:
  /// **'현재 설정을 프리셋으로 저장'**
  String get presetSave;

  /// No description provided for @presetNameLabel.
  ///
  /// In ko, this message translates to:
  /// **'프리셋 이름'**
  String get presetNameLabel;

  /// No description provided for @presetSaveAction.
  ///
  /// In ko, this message translates to:
  /// **'저장'**
  String get presetSaveAction;

  /// No description provided for @presetDelete.
  ///
  /// In ko, this message translates to:
  /// **'프리셋 삭제'**
  String get presetDelete;

  /// No description provided for @presetNothingToSave.
  ///
  /// In ko, this message translates to:
  /// **'저장할 필터가 없어요. 필터를 하나 이상 켜 주세요.'**
  String get presetNothingToSave;

  /// No description provided for @presetSaved.
  ///
  /// In ko, this message translates to:
  /// **'{name} 프리셋을 저장했어요'**
  String presetSaved(String name);

  /// No description provided for @presetFull.
  ///
  /// In ko, this message translates to:
  /// **'프리셋은 최대 {max}개까지 저장할 수 있어요.'**
  String presetFull(int max);

  /// No description provided for @filterNoise.
  ///
  /// In ko, this message translates to:
  /// **'노이즈 억제'**
  String get filterNoise;

  /// No description provided for @filterGain.
  ///
  /// In ko, this message translates to:
  /// **'게인'**
  String get filterGain;

  /// No description provided for @filterHighPass.
  ///
  /// In ko, this message translates to:
  /// **'하이패스 (저음 깎기)'**
  String get filterHighPass;

  /// No description provided for @filterLowPass.
  ///
  /// In ko, this message translates to:
  /// **'로우패스 (고음 깎기)'**
  String get filterLowPass;

  /// No description provided for @filterBandPass.
  ///
  /// In ko, this message translates to:
  /// **'밴드패스'**
  String get filterBandPass;

  /// No description provided for @filterNotch.
  ///
  /// In ko, this message translates to:
  /// **'노치 (험 제거)'**
  String get filterNotch;

  /// No description provided for @filterPeak.
  ///
  /// In ko, this message translates to:
  /// **'EQ 밴드'**
  String get filterPeak;

  /// No description provided for @filterCompressor.
  ///
  /// In ko, this message translates to:
  /// **'컴프레서'**
  String get filterCompressor;

  /// No description provided for @filterLimiter.
  ///
  /// In ko, this message translates to:
  /// **'리미터'**
  String get filterLimiter;

  /// No description provided for @paramFreq.
  ///
  /// In ko, this message translates to:
  /// **'주파수'**
  String get paramFreq;

  /// No description provided for @paramOrder.
  ///
  /// In ko, this message translates to:
  /// **'기울기'**
  String get paramOrder;

  /// No description provided for @paramQ.
  ///
  /// In ko, this message translates to:
  /// **'Q'**
  String get paramQ;

  /// No description provided for @paramGain.
  ///
  /// In ko, this message translates to:
  /// **'게인'**
  String get paramGain;

  /// No description provided for @paramThreshold.
  ///
  /// In ko, this message translates to:
  /// **'문턱'**
  String get paramThreshold;

  /// No description provided for @paramRatio.
  ///
  /// In ko, this message translates to:
  /// **'비율'**
  String get paramRatio;

  /// No description provided for @paramAttack.
  ///
  /// In ko, this message translates to:
  /// **'어택'**
  String get paramAttack;

  /// No description provided for @paramRelease.
  ///
  /// In ko, this message translates to:
  /// **'릴리스'**
  String get paramRelease;

  /// No description provided for @paramKnee.
  ///
  /// In ko, this message translates to:
  /// **'무릎'**
  String get paramKnee;

  /// No description provided for @paramMakeup.
  ///
  /// In ko, this message translates to:
  /// **'메이크업'**
  String get paramMakeup;

  /// No description provided for @paramCeiling.
  ///
  /// In ko, this message translates to:
  /// **'천장'**
  String get paramCeiling;

  /// No description provided for @paramStrength.
  ///
  /// In ko, this message translates to:
  /// **'강도'**
  String get paramStrength;

  /// No description provided for @filterApply.
  ///
  /// In ko, this message translates to:
  /// **'변경 저장'**
  String get filterApply;

  /// No description provided for @filterApplyHint.
  ///
  /// In ko, this message translates to:
  /// **'재생하지 않고 소리에 바로 적용해요. 왼쪽 기록에서 되돌릴 수 있어요.'**
  String get filterApplyHint;

  /// No description provided for @filterPreview.
  ///
  /// In ko, this message translates to:
  /// **'미리듣기'**
  String get filterPreview;

  /// No description provided for @filterPreviewHint.
  ///
  /// In ko, this message translates to:
  /// **'켜면 필터 값을 바꾸는 대로 재생에 바로 들려요.'**
  String get filterPreviewHint;

  /// No description provided for @filterPreviewOn.
  ///
  /// In ko, this message translates to:
  /// **'재생에 걸려 있어요. 파일은 [변경 저장]을 눌러야 바뀌어요.'**
  String get filterPreviewOn;

  /// No description provided for @filterPreviewFailed.
  ///
  /// In ko, this message translates to:
  /// **'미리듣기를 걸지 못했어요: {message}'**
  String filterPreviewFailed(String message);

  /// No description provided for @dockTitle.
  ///
  /// In ko, this message translates to:
  /// **'소리 다듬기'**
  String get dockTitle;

  /// No description provided for @dockEffects.
  ///
  /// In ko, this message translates to:
  /// **'이펙트'**
  String get dockEffects;

  /// No description provided for @effectsHint.
  ///
  /// In ko, this message translates to:
  /// **'파일 전체를 재서 거는 효과예요. [변경 저장]이나 내보내기를 할 때 적용돼요.'**
  String get effectsHint;

  /// No description provided for @effectsPreviewHint.
  ///
  /// In ko, this message translates to:
  /// **'미리듣기로는 들리지 않아요. [변경 저장]을 누르면 적용돼요.'**
  String get effectsPreviewHint;

  /// No description provided for @filterNormalizePeak.
  ///
  /// In ko, this message translates to:
  /// **'피크 정규화'**
  String get filterNormalizePeak;

  /// No description provided for @filterNormalizeLoudness.
  ///
  /// In ko, this message translates to:
  /// **'음량 정규화 (LUFS)'**
  String get filterNormalizeLoudness;

  /// No description provided for @filterFade.
  ///
  /// In ko, this message translates to:
  /// **'페이드 인·아웃'**
  String get filterFade;

  /// No description provided for @paramTarget.
  ///
  /// In ko, this message translates to:
  /// **'목표'**
  String get paramTarget;

  /// No description provided for @paramFadeIn.
  ///
  /// In ko, this message translates to:
  /// **'페이드 인'**
  String get paramFadeIn;

  /// No description provided for @paramFadeOut.
  ///
  /// In ko, this message translates to:
  /// **'페이드 아웃'**
  String get paramFadeOut;

  /// No description provided for @presetPodcast.
  ///
  /// In ko, this message translates to:
  /// **'팟캐스트'**
  String get presetPodcast;

  /// No description provided for @normalizeGain.
  ///
  /// In ko, this message translates to:
  /// **'{db} dB'**
  String normalizeGain(String db);

  /// No description provided for @normalizeGainLimited.
  ///
  /// In ko, this message translates to:
  /// **'{db} dB, 트루 피크 한도'**
  String normalizeGainLimited(String db);

  /// No description provided for @filterApplying.
  ///
  /// In ko, this message translates to:
  /// **'반영하는 중… {percent}%'**
  String filterApplying(int percent);

  /// No description provided for @filterApplyNone.
  ///
  /// In ko, this message translates to:
  /// **'켜진 필터가 없어요. 필터를 켜거나 프리셋을 골라 주세요.'**
  String get filterApplyNone;

  /// No description provided for @filterApplied.
  ///
  /// In ko, this message translates to:
  /// **'변경{n}을 만들었어요'**
  String filterApplied(int n);

  /// No description provided for @filterApplyFailed.
  ///
  /// In ko, this message translates to:
  /// **'반영하지 못했어요: {message}'**
  String filterApplyFailed(String message);

  /// No description provided for @filterApplyCancelled.
  ///
  /// In ko, this message translates to:
  /// **'반영을 중지했어요'**
  String get filterApplyCancelled;

  /// No description provided for @filterReset.
  ///
  /// In ko, this message translates to:
  /// **'모두 끄기'**
  String get filterReset;

  /// No description provided for @memoryLabel.
  ///
  /// In ko, this message translates to:
  /// **'메모리 {size}'**
  String memoryLabel(String size);

  /// No description provided for @memoryTooltip.
  ///
  /// In ko, this message translates to:
  /// **'현재 {current} · 최고 {peak}'**
  String memoryTooltip(String current, String peak);

  /// No description provided for @historySave.
  ///
  /// In ko, this message translates to:
  /// **'저장'**
  String get historySave;

  /// No description provided for @historyDelete.
  ///
  /// In ko, this message translates to:
  /// **'삭제'**
  String get historyDelete;

  /// No description provided for @historyDeleteTitle.
  ///
  /// In ko, this message translates to:
  /// **'{name}을(를) 삭제할까요?'**
  String historyDeleteTitle(String name);

  /// No description provided for @historyDeleteBody.
  ///
  /// In ko, this message translates to:
  /// **'이 변경본의 소리 파일과 기록을 지웁니다. 되돌릴 수 없어요. 뒤의 변경은 그대로 남아요.'**
  String get historyDeleteBody;

  /// No description provided for @historyDeleteConfirm.
  ///
  /// In ko, this message translates to:
  /// **'삭제'**
  String get historyDeleteConfirm;

  /// No description provided for @historyDeleted.
  ///
  /// In ko, this message translates to:
  /// **'{name}을(를) 삭제했어요'**
  String historyDeleted(String name);

  /// No description provided for @historyRestored.
  ///
  /// In ko, this message translates to:
  /// **'보관함에서 변경 기록 {n}개를 불러왔어요. 마지막 변경에서 이어 가요.'**
  String historyRestored(int n);

  /// No description provided for @settingsSectionArchive.
  ///
  /// In ko, this message translates to:
  /// **'변경 보관함'**
  String get settingsSectionArchive;

  /// No description provided for @archiveHint.
  ///
  /// In ko, this message translates to:
  /// **'[변경 저장]으로 만든 변경본은 여기에 보관돼요. 원본을 다시 열면 변경 기록이 되살아나요.'**
  String get archiveHint;

  /// No description provided for @archiveUsage.
  ///
  /// In ko, this message translates to:
  /// **'{size} · 원본 {n}개'**
  String archiveUsage(String size, int n);

  /// No description provided for @archiveEmpty.
  ///
  /// In ko, this message translates to:
  /// **'보관된 변경본이 없어요.'**
  String get archiveEmpty;

  /// No description provided for @archiveSourceEdits.
  ///
  /// In ko, this message translates to:
  /// **'변경 {n}개 · {size}'**
  String archiveSourceEdits(int n, String size);

  /// No description provided for @archiveMissing.
  ///
  /// In ko, this message translates to:
  /// **'원본 없음'**
  String get archiveMissing;

  /// No description provided for @archiveDeleteSource.
  ///
  /// In ko, this message translates to:
  /// **'이 파일의 변경본 지우기'**
  String get archiveDeleteSource;

  /// No description provided for @archiveDeleteMissing.
  ///
  /// In ko, this message translates to:
  /// **'원본 없는 기록 모두 지우기'**
  String get archiveDeleteMissing;

  /// No description provided for @archiveDeleteTitle.
  ///
  /// In ko, this message translates to:
  /// **'{name}의 변경본 {n}개를 지울까요?'**
  String archiveDeleteTitle(String name, int n);

  /// No description provided for @archiveDeleteMissingTitle.
  ///
  /// In ko, this message translates to:
  /// **'원본을 찾을 수 없는 기록 {n}개를 지울까요?'**
  String archiveDeleteMissingTitle(int n);

  /// No description provided for @archiveDeleteBody.
  ///
  /// In ko, this message translates to:
  /// **'보관함의 소리 파일과 기록을 지웁니다. 되돌릴 수 없어요.'**
  String get archiveDeleteBody;

  /// No description provided for @archiveFolder.
  ///
  /// In ko, this message translates to:
  /// **'보관 위치: {path}'**
  String archiveFolder(String path);

  /// No description provided for @archiveLimit.
  ///
  /// In ko, this message translates to:
  /// **'용량 상한'**
  String get archiveLimit;

  /// No description provided for @archiveLimitNone.
  ///
  /// In ko, this message translates to:
  /// **'없음'**
  String get archiveLimitNone;

  /// No description provided for @archiveLimitHint.
  ///
  /// In ko, this message translates to:
  /// **'넘으면 가장 오래전에 반영한 원본의 기록부터 지웁니다 (지금 열어 둔 파일의 기록은 남깁니다).'**
  String get archiveLimitHint;

  /// No description provided for @archiveLimitConfirmTitle.
  ///
  /// In ko, this message translates to:
  /// **'용량 상한을 {limit}(으)로 줄일까요?'**
  String archiveLimitConfirmTitle(String limit);

  /// No description provided for @archiveLimitConfirmBody.
  ///
  /// In ko, this message translates to:
  /// **'원본 {count}개의 변경 기록({size})이 지금 지워집니다. 되돌릴 수 없어요.'**
  String archiveLimitConfirmBody(int count, String size);

  /// No description provided for @archiveLimitApply.
  ///
  /// In ko, this message translates to:
  /// **'줄이고 지우기'**
  String get archiveLimitApply;

  /// No description provided for @archivePruned.
  ///
  /// In ko, this message translates to:
  /// **'보관함 상한을 넘어 오래된 원본 {count}개의 기록을 지웠어요'**
  String archivePruned(int count);

  /// No description provided for @archiveImport.
  ///
  /// In ko, this message translates to:
  /// **'가져오기…'**
  String get archiveImport;

  /// No description provided for @archiveExport.
  ///
  /// In ko, this message translates to:
  /// **'다른 컴퓨터로 옮기게 내보내기'**
  String get archiveExport;

  /// No description provided for @archiveExportTitle.
  ///
  /// In ko, this message translates to:
  /// **'{name} 변경 기록 내보내기'**
  String archiveExportTitle(String name);

  /// No description provided for @archiveExportBody.
  ///
  /// In ko, this message translates to:
  /// **'{summary}을(를) zip 파일 하나로 묶습니다. 다른 컴퓨터의 설정 → 변경 보관함 → [가져오기]로 들여오면 이어서 쓸 수 있어요.'**
  String archiveExportBody(String summary);

  /// No description provided for @archiveIncludeSource.
  ///
  /// In ko, this message translates to:
  /// **'원본 파일도 넣기 ({size})'**
  String archiveIncludeSource(String size);

  /// No description provided for @archiveIncludeSourceMissing.
  ///
  /// In ko, this message translates to:
  /// **'원본 파일도 넣기 (원본을 찾을 수 없음)'**
  String get archiveIncludeSourceMissing;

  /// No description provided for @archiveIncludeSourceHint.
  ///
  /// In ko, this message translates to:
  /// **'옮길 컴퓨터에 원본이 없으면 넣으세요. 가져올 때 zip 옆에 풀립니다.'**
  String get archiveIncludeSourceHint;

  /// No description provided for @archiveExportAction.
  ///
  /// In ko, this message translates to:
  /// **'내보내기'**
  String get archiveExportAction;

  /// No description provided for @archiveBundleName.
  ///
  /// In ko, this message translates to:
  /// **'{name} 변경 기록.zip'**
  String archiveBundleName(String name);

  /// No description provided for @archiveExporting.
  ///
  /// In ko, this message translates to:
  /// **'내보내는 중…'**
  String get archiveExporting;

  /// No description provided for @archiveImporting.
  ///
  /// In ko, this message translates to:
  /// **'가져오는 중…'**
  String get archiveImporting;

  /// No description provided for @archiveExported.
  ///
  /// In ko, this message translates to:
  /// **'내보냈어요: {path}'**
  String archiveExported(String path);

  /// No description provided for @archiveExportFailed.
  ///
  /// In ko, this message translates to:
  /// **'내보내지 못했어요: {message}'**
  String archiveExportFailed(String message);

  /// No description provided for @archiveImported.
  ///
  /// In ko, this message translates to:
  /// **'{name}: 변경 {count}개를 가져왔어요.'**
  String archiveImported(String name, int count);

  /// No description provided for @archiveImportSkipped.
  ///
  /// In ko, this message translates to:
  /// **'이미 있는 {count}개는 건너뛰었어요.'**
  String archiveImportSkipped(int count);

  /// No description provided for @archiveImportExtracted.
  ///
  /// In ko, this message translates to:
  /// **'원본을 {path}에 풀었어요. 그 파일을 열면 이어서 쓸 수 있어요.'**
  String archiveImportExtracted(String path);

  /// No description provided for @archiveImportLinked.
  ///
  /// In ko, this message translates to:
  /// **'이 컴퓨터의 원본({path})에 연결했어요.'**
  String archiveImportLinked(String path);

  /// No description provided for @archiveImportNoSource.
  ///
  /// In ko, this message translates to:
  /// **'원본이 이 컴퓨터에 없어요. 같은 원본 파일을 열면 이 기록이 이어집니다.'**
  String get archiveImportNoSource;

  /// No description provided for @archiveImportFailed.
  ///
  /// In ko, this message translates to:
  /// **'가져오지 못했어요: {message}'**
  String archiveImportFailed(String message);

  /// No description provided for @archiveImportCancelled.
  ///
  /// In ko, this message translates to:
  /// **'가져오기를 중지했어요'**
  String get archiveImportCancelled;

  /// No description provided for @tabHome.
  ///
  /// In ko, this message translates to:
  /// **'홈'**
  String get tabHome;

  /// No description provided for @tabPlaying.
  ///
  /// In ko, this message translates to:
  /// **'재생 중 — 눌러서 일시정지'**
  String get tabPlaying;

  /// No description provided for @tabClose.
  ///
  /// In ko, this message translates to:
  /// **'탭 닫기 ({shortcut})'**
  String tabClose(String shortcut);

  /// No description provided for @noiseBakedHint.
  ///
  /// In ko, this message translates to:
  /// **'이 칸에 들어가 있어요. 강도를 바꾸거나 끄면 원본에서 다시 만듭니다'**
  String get noiseBakedHint;

  /// No description provided for @noiseRebuilt.
  ///
  /// In ko, this message translates to:
  /// **'변경{number}을 원본에서 다시 만들었어요'**
  String noiseRebuilt(int number);

  /// No description provided for @tabList.
  ///
  /// In ko, this message translates to:
  /// **'열린 탭 목록'**
  String get tabList;

  /// No description provided for @editMenu.
  ///
  /// In ko, this message translates to:
  /// **'구간 편집'**
  String get editMenu;

  /// No description provided for @editCut.
  ///
  /// In ko, this message translates to:
  /// **'잘라내기'**
  String get editCut;

  /// No description provided for @editKeep.
  ///
  /// In ko, this message translates to:
  /// **'선택 구간만 남기기'**
  String get editKeep;

  /// No description provided for @editSilence.
  ///
  /// In ko, this message translates to:
  /// **'무음으로 바꾸기'**
  String get editSilence;

  /// No description provided for @editInsertSilence.
  ///
  /// In ko, this message translates to:
  /// **'무음 넣기…'**
  String get editInsertSilence;

  /// No description provided for @editCutLabel.
  ///
  /// In ko, this message translates to:
  /// **'잘라내기 {range}'**
  String editCutLabel(String range);

  /// No description provided for @editKeepLabel.
  ///
  /// In ko, this message translates to:
  /// **'남기기 {range}'**
  String editKeepLabel(String range);

  /// No description provided for @editSilenceLabel.
  ///
  /// In ko, this message translates to:
  /// **'무음으로 {range}'**
  String editSilenceLabel(String range);

  /// No description provided for @editInsertLabel.
  ///
  /// In ko, this message translates to:
  /// **'무음 넣기 {at} ({seconds}초)'**
  String editInsertLabel(String at, String seconds);

  /// No description provided for @editTimelineCount.
  ///
  /// In ko, this message translates to:
  /// **'구간 편집 {n}번'**
  String editTimelineCount(int n);

  /// No description provided for @editNothingLeft.
  ///
  /// In ko, this message translates to:
  /// **'모두 잘라 내면 남는 소리가 없어요'**
  String get editNothingLeft;

  /// No description provided for @editBusy.
  ///
  /// In ko, this message translates to:
  /// **'반영하는 동안에는 편집할 수 없어요'**
  String get editBusy;

  /// No description provided for @insertSilenceTitle.
  ///
  /// In ko, this message translates to:
  /// **'무음 넣기'**
  String get insertSilenceTitle;

  /// No description provided for @insertSilenceBody.
  ///
  /// In ko, this message translates to:
  /// **'{at} 위치에 넣을 무음 길이'**
  String insertSilenceBody(String at);

  /// No description provided for @insertSilenceSeconds.
  ///
  /// In ko, this message translates to:
  /// **'초'**
  String get insertSilenceSeconds;

  /// No description provided for @insertSilenceInvalid.
  ///
  /// In ko, this message translates to:
  /// **'0.01–600초 사이로 적어 주세요'**
  String get insertSilenceInvalid;

  /// No description provided for @insertSilenceConfirm.
  ///
  /// In ko, this message translates to:
  /// **'넣기'**
  String get insertSilenceConfirm;

  /// No description provided for @previewBaseMaking.
  ///
  /// In ko, this message translates to:
  /// **'편집한 구간으로 미리듣기를 준비하는 중…'**
  String get previewBaseMaking;

  /// No description provided for @editTrimSilence.
  ///
  /// In ko, this message translates to:
  /// **'앞뒤 무음 자르기…'**
  String get editTrimSilence;

  /// No description provided for @editShortenSilence.
  ///
  /// In ko, this message translates to:
  /// **'긴 무음 줄이기…'**
  String get editShortenSilence;

  /// No description provided for @silenceTrimTitle.
  ///
  /// In ko, this message translates to:
  /// **'앞뒤 무음 자르기'**
  String get silenceTrimTitle;

  /// No description provided for @silenceShortenTitle.
  ///
  /// In ko, this message translates to:
  /// **'긴 무음 줄이기'**
  String get silenceShortenTitle;

  /// No description provided for @silenceThreshold.
  ///
  /// In ko, this message translates to:
  /// **'무음 문턱'**
  String get silenceThreshold;

  /// No description provided for @silencePad.
  ///
  /// In ko, this message translates to:
  /// **'소리 앞뒤에 남길 여백'**
  String get silencePad;

  /// No description provided for @silenceLonger.
  ///
  /// In ko, this message translates to:
  /// **'이보다 긴 무음을'**
  String get silenceLonger;

  /// No description provided for @silenceKeep.
  ///
  /// In ko, this message translates to:
  /// **'이 길이로 줄이기'**
  String get silenceKeep;

  /// No description provided for @silenceInvalid.
  ///
  /// In ko, this message translates to:
  /// **'문턱은 −90–−10 dBFS, 길이는 0–60초 (줄인 길이는 기준보다 짧게)'**
  String get silenceInvalid;

  /// No description provided for @silenceConfirm.
  ///
  /// In ko, this message translates to:
  /// **'찾아서 자르기'**
  String get silenceConfirm;

  /// No description provided for @silenceScanning.
  ///
  /// In ko, this message translates to:
  /// **'무음을 찾는 중…'**
  String get silenceScanning;

  /// No description provided for @editTrimLabel.
  ///
  /// In ko, this message translates to:
  /// **'앞뒤 무음 자르기 ({removed}초)'**
  String editTrimLabel(String removed);

  /// No description provided for @editShortenLabel.
  ///
  /// In ko, this message translates to:
  /// **'긴 무음 줄이기 {count}곳 ({removed}초 줄임)'**
  String editShortenLabel(String count, String removed);

  /// No description provided for @silenceLevels.
  ///
  /// In ko, this message translates to:
  /// **'이 소리: 바닥 잡음 약 {floor} dBFS · 보통 소리 약 {median} dBFS'**
  String silenceLevels(String floor, String median);

  /// No description provided for @silenceLevelsPending.
  ///
  /// In ko, this message translates to:
  /// **'파형을 그리는 중이라 음량 분포를 아직 몰라요'**
  String get silenceLevelsPending;

  /// No description provided for @silenceUseSuggested.
  ///
  /// In ko, this message translates to:
  /// **'권장 {threshold} dBFS 넣기'**
  String silenceUseSuggested(String threshold);

  /// No description provided for @silenceNoneEnds.
  ///
  /// In ko, this message translates to:
  /// **'맨 앞과 맨 뒤에 {threshold} dBFS보다 조용한 곳이 없어요 — 소리로 시작해 소리로 끝나요. 중간의 무음은 [긴 무음 줄이기]로 줄여요.'**
  String silenceNoneEnds(String threshold);

  /// No description provided for @silenceNoneLong.
  ///
  /// In ko, this message translates to:
  /// **'{threshold} dBFS보다 조용한 곳이 {longer}초 넘게 이어지지 않아요 (가장 긴 곳 {longest}초). 기준 길이를 줄이거나 문턱을 올려 보세요.'**
  String silenceNoneLong(String threshold, String longer, String longest);

  /// No description provided for @cutPreviewSummary.
  ///
  /// In ko, this message translates to:
  /// **'자를 곳 {count}군데 · {removed}초 줄어요 ({before} → {after})'**
  String cutPreviewSummary(
    String count,
    String removed,
    String before,
    String after,
  );

  /// No description provided for @cutPreviewPrev.
  ///
  /// In ko, this message translates to:
  /// **'앞 자를 곳 (1초 앞부터 듣기)'**
  String get cutPreviewPrev;

  /// No description provided for @cutPreviewNext.
  ///
  /// In ko, this message translates to:
  /// **'다음 자를 곳 (1초 앞부터 듣기)'**
  String get cutPreviewNext;

  /// No description provided for @cutPreviewCancel.
  ///
  /// In ko, this message translates to:
  /// **'취소'**
  String get cutPreviewCancel;

  /// No description provided for @cutPreviewConfirm.
  ///
  /// In ko, this message translates to:
  /// **'자르기'**
  String get cutPreviewConfirm;

  /// No description provided for @waveChannelsToggle.
  ///
  /// In ko, this message translates to:
  /// **'좌·우 채널 따로 보기·합쳐 보기'**
  String get waveChannelsToggle;

  /// No description provided for @paneSplitterHint.
  ///
  /// In ko, this message translates to:
  /// **'끌어서 파형·스펙트로그램 높이 조절 (두 번 누르면 처음대로)'**
  String get paneSplitterHint;

  /// No description provided for @loudnessToggle.
  ///
  /// In ko, this message translates to:
  /// **'음량 정보 보이기·숨기기'**
  String get loudnessToggle;

  /// No description provided for @loudnessScopeFile.
  ///
  /// In ko, this message translates to:
  /// **'파일 전체'**
  String get loudnessScopeFile;

  /// No description provided for @loudnessScopeSelection.
  ///
  /// In ko, this message translates to:
  /// **'선택 구간'**
  String get loudnessScopeSelection;

  /// No description provided for @loudnessMeasuring.
  ///
  /// In ko, this message translates to:
  /// **'재는 중…'**
  String get loudnessMeasuring;

  /// No description provided for @loudnessUnknown.
  ///
  /// In ko, this message translates to:
  /// **'잴 수 없어요'**
  String get loudnessUnknown;

  /// No description provided for @loudnessIntegrated.
  ///
  /// In ko, this message translates to:
  /// **'통합'**
  String get loudnessIntegrated;

  /// No description provided for @loudnessIntegratedTip.
  ///
  /// In ko, this message translates to:
  /// **'통합 음량 (ITU-R BS.1770): 전체를 사람 귀에 맞춰 평균한 크기. 팟캐스트 −16, 방송 −23 LUFS가 흔한 목표예요.'**
  String get loudnessIntegratedTip;

  /// No description provided for @loudnessShortTerm.
  ///
  /// In ko, this message translates to:
  /// **'단기 최대'**
  String get loudnessShortTerm;

  /// No description provided for @loudnessShortTermTip.
  ///
  /// In ko, this message translates to:
  /// **'3초 창으로 잰 음량 가운데 가장 큰 값 (LUFS)'**
  String get loudnessShortTermTip;

  /// No description provided for @loudnessMomentary.
  ///
  /// In ko, this message translates to:
  /// **'순간 최대'**
  String get loudnessMomentary;

  /// No description provided for @loudnessMomentaryTip.
  ///
  /// In ko, this message translates to:
  /// **'0.4초 창으로 잰 음량 가운데 가장 큰 값 (LUFS)'**
  String get loudnessMomentaryTip;

  /// No description provided for @loudnessRange.
  ///
  /// In ko, this message translates to:
  /// **'음량 범위'**
  String get loudnessRange;

  /// No description provided for @loudnessRangeTip.
  ///
  /// In ko, this message translates to:
  /// **'LRA (EBU Tech 3342): 큰 소리와 작은 소리의 차이 (LU). 말소리는 보통 3–8 LU, 크면 컴프레서로 줄여요.'**
  String get loudnessRangeTip;

  /// No description provided for @loudnessSamplePeak.
  ///
  /// In ko, this message translates to:
  /// **'샘플 피크'**
  String get loudnessSamplePeak;

  /// No description provided for @loudnessSamplePeakTip.
  ///
  /// In ko, this message translates to:
  /// **'가장 큰 샘플 값 (dBFS)'**
  String get loudnessSamplePeakTip;

  /// No description provided for @loudnessTruePeak.
  ///
  /// In ko, this message translates to:
  /// **'트루 피크'**
  String get loudnessTruePeak;

  /// No description provided for @loudnessClips.
  ///
  /// In ko, this message translates to:
  /// **'클립'**
  String get loudnessClips;

  /// No description provided for @loudnessNoClips.
  ///
  /// In ko, this message translates to:
  /// **'없음'**
  String get loudnessNoClips;

  /// No description provided for @loudnessClipsTip.
  ///
  /// In ko, this message translates to:
  /// **'끝까지 찬(0 dBFS) 샘플이 3개 넘게 이어지는 곳 — 소리가 잘려 찌그러졌을 수 있어요. 파형 위 붉은 표시를 누르면 그리로 가요.'**
  String get loudnessClipsTip;

  /// No description provided for @loudnessClipPrev.
  ///
  /// In ko, this message translates to:
  /// **'앞 클립 (1초 앞부터 듣기)'**
  String get loudnessClipPrev;

  /// No description provided for @loudnessClipNext.
  ///
  /// In ko, this message translates to:
  /// **'다음 클립 (1초 앞부터 듣기)'**
  String get loudnessClipNext;

  /// No description provided for @loudnessTruePeakTip.
  ///
  /// In ko, this message translates to:
  /// **'샘플 사이까지 본 실제 봉우리 (dBTP, 4배 오버샘플링). {ceiling} dBTP를 넘으면 변환·압축 뒤 찌그러질 수 있어요.'**
  String loudnessTruePeakTip(String ceiling);

  /// No description provided for @loudnessClipCount.
  ///
  /// In ko, this message translates to:
  /// **'{count}곳'**
  String loudnessClipCount(String count);

  /// No description provided for @batchTitle.
  ///
  /// In ko, this message translates to:
  /// **'여러 파일 처리'**
  String get batchTitle;

  /// No description provided for @batchHomeAction.
  ///
  /// In ko, this message translates to:
  /// **'여러 파일 처리'**
  String get batchHomeAction;

  /// No description provided for @batchLeaveTitle.
  ///
  /// In ko, this message translates to:
  /// **'처리를 멈출까요?'**
  String get batchLeaveTitle;

  /// No description provided for @batchLeaveBody.
  ///
  /// In ko, this message translates to:
  /// **'지금 파일을 멈추고 남은 파일은 처리하지 않아요. 이미 만든 파일은 그대로 남아요.'**
  String get batchLeaveBody;

  /// No description provided for @batchLeaveKeep.
  ///
  /// In ko, this message translates to:
  /// **'계속 처리'**
  String get batchLeaveKeep;

  /// No description provided for @batchLeaveStop.
  ///
  /// In ko, this message translates to:
  /// **'멈추고 나가기'**
  String get batchLeaveStop;

  /// No description provided for @batchAddFiles.
  ///
  /// In ko, this message translates to:
  /// **'파일 추가…'**
  String get batchAddFiles;

  /// No description provided for @batchClear.
  ///
  /// In ko, this message translates to:
  /// **'모두 빼기'**
  String get batchClear;

  /// No description provided for @batchEmpty.
  ///
  /// In ko, this message translates to:
  /// **'처리할 오디오 파일을 여기에 놓거나 [파일 추가]로 고르세요.\n같은 프리셋을 모든 파일에 걸어 하나씩 내보내요.'**
  String get batchEmpty;

  /// No description provided for @batchNoiseSkipped.
  ///
  /// In ko, this message translates to:
  /// **'노이즈만 있는 곳이 없어 노이즈 억제는 뺐어요'**
  String get batchNoiseSkipped;

  /// No description provided for @batchMissing.
  ///
  /// In ko, this message translates to:
  /// **'파일이 없어요'**
  String get batchMissing;

  /// No description provided for @batchCancelledItem.
  ///
  /// In ko, this message translates to:
  /// **'멈췄어요'**
  String get batchCancelledItem;

  /// No description provided for @batchRemove.
  ///
  /// In ko, this message translates to:
  /// **'목록에서 빼기'**
  String get batchRemove;

  /// No description provided for @batchPreset.
  ///
  /// In ko, this message translates to:
  /// **'프리셋'**
  String get batchPreset;

  /// No description provided for @batchConvertOnly.
  ///
  /// In ko, this message translates to:
  /// **'형식만 바꾸기 (필터 없음)'**
  String get batchConvertOnly;

  /// No description provided for @batchPresetNone.
  ///
  /// In ko, this message translates to:
  /// **'거는 필터·이펙트가 없어요'**
  String get batchPresetNone;

  /// No description provided for @batchNoise.
  ///
  /// In ko, this message translates to:
  /// **'노이즈 억제'**
  String get batchNoise;

  /// No description provided for @batchNoiseHint.
  ///
  /// In ko, this message translates to:
  /// **'파일마다 가장 조용한 곳을 노이즈로 재서 걸고, 배경 소리가 바뀌면 따라가요'**
  String get batchNoiseHint;

  /// No description provided for @batchStrength.
  ///
  /// In ko, this message translates to:
  /// **'강도'**
  String get batchStrength;

  /// No description provided for @batchSaveTo.
  ///
  /// In ko, this message translates to:
  /// **'저장 위치'**
  String get batchSaveTo;

  /// No description provided for @batchBesideOriginal.
  ///
  /// In ko, this message translates to:
  /// **'원본 옆에'**
  String get batchBesideOriginal;

  /// No description provided for @batchOneFolder.
  ///
  /// In ko, this message translates to:
  /// **'한 폴더에'**
  String get batchOneFolder;

  /// No description provided for @batchSuffix.
  ///
  /// In ko, this message translates to:
  /// **'이름 뒤에 붙일 말'**
  String get batchSuffix;

  /// No description provided for @batchStop.
  ///
  /// In ko, this message translates to:
  /// **'중지'**
  String get batchStop;

  /// No description provided for @batchRestart.
  ///
  /// In ko, this message translates to:
  /// **'모두 다시 처리'**
  String get batchRestart;

  /// No description provided for @batchSkippedFiles.
  ///
  /// In ko, this message translates to:
  /// **'오디오가 아닌 파일 {count}개는 뺐어요'**
  String batchSkippedFiles(String count);

  /// No description provided for @batchFileCount.
  ///
  /// In ko, this message translates to:
  /// **'파일 {count}개'**
  String batchFileCount(String count);

  /// No description provided for @batchClips.
  ///
  /// In ko, this message translates to:
  /// **'클립 {count}곳'**
  String batchClips(String count);

  /// No description provided for @batchFailed.
  ///
  /// In ko, this message translates to:
  /// **'실패: {message}'**
  String batchFailed(String message);

  /// No description provided for @batchSuffixHint.
  ///
  /// In ko, this message translates to:
  /// **'예: {example} · 같은 이름이 있으면 번호를 붙여요'**
  String batchSuffixHint(String example);

  /// No description provided for @batchRunning.
  ///
  /// In ko, this message translates to:
  /// **'{current} / {total} 처리 중…'**
  String batchRunning(String current, String total);

  /// No description provided for @batchDone.
  ///
  /// In ko, this message translates to:
  /// **'끝났어요 — {done}개 완료, {failed}개 실패'**
  String batchDone(String done, String failed);

  /// No description provided for @batchStart.
  ///
  /// In ko, this message translates to:
  /// **'{count}개 처리 시작'**
  String batchStart(String count);

  /// No description provided for @batchStartEmpty.
  ///
  /// In ko, this message translates to:
  /// **'처리 시작'**
  String get batchStartEmpty;

  /// No description provided for @filterDcRemove.
  ///
  /// In ko, this message translates to:
  /// **'DC 오프셋 제거'**
  String get filterDcRemove;

  /// No description provided for @filterDcRemoveHint.
  ///
  /// In ko, this message translates to:
  /// **'파형이 한쪽으로 치우쳐 있으면(0 Hz 성분) 가운데로 되돌려요. 들리는 소리는 바뀌지 않고, 헤드룸이 늘고 자른 곳의 딸깍 소리가 줄어요.'**
  String get filterDcRemoveHint;

  /// No description provided for @filterLowShelf.
  ///
  /// In ko, this message translates to:
  /// **'로우 셸프 (저음 전체)'**
  String get filterLowShelf;

  /// No description provided for @filterHighShelf.
  ///
  /// In ko, this message translates to:
  /// **'하이 셸프 (고음 전체)'**
  String get filterHighShelf;

  /// No description provided for @filterTilt.
  ///
  /// In ko, this message translates to:
  /// **'틸트 EQ (밝게·어둡게)'**
  String get filterTilt;

  /// No description provided for @filterDeEsser.
  ///
  /// In ko, this message translates to:
  /// **'디에서 (치찰음 줄이기)'**
  String get filterDeEsser;

  /// No description provided for @paramReduction.
  ///
  /// In ko, this message translates to:
  /// **'최대 감소'**
  String get paramReduction;

  /// No description provided for @presetVoiceEnhance.
  ///
  /// In ko, this message translates to:
  /// **'음성 강조'**
  String get presetVoiceEnhance;

  /// No description provided for @filterAiDenoise.
  ///
  /// In ko, this message translates to:
  /// **'AI 음성 노이즈 제거'**
  String get filterAiDenoise;

  /// No description provided for @filterAiDenoiseHint.
  ///
  /// In ko, this message translates to:
  /// **'말소리를 배운 작은 모델(RNNoise)이 목소리만 남기고 팬·키보드·거리 소음을 줄여요. 노이즈만 있는 구간이 없어도 돼요. 음악에는 쓰지 마세요 — 악기 소리도 잡음으로 보고 지워요.'**
  String get filterAiDenoiseHint;

  /// No description provided for @paramAmount.
  ///
  /// In ko, this message translates to:
  /// **'세기'**
  String get paramAmount;

  /// No description provided for @presetVoiceAi.
  ///
  /// In ko, this message translates to:
  /// **'AI 음성 정리'**
  String get presetVoiceAi;

  /// No description provided for @filterHumRemove.
  ///
  /// In ko, this message translates to:
  /// **'험 제거 (배음까지)'**
  String get filterHumRemove;

  /// No description provided for @filterGate.
  ///
  /// In ko, this message translates to:
  /// **'노이즈 게이트 (말 사이 낮추기)'**
  String get filterGate;

  /// No description provided for @filterGateHint.
  ///
  /// In ko, this message translates to:
  /// **'말 사이처럼 문턱보다 조용한 곳을 더 조용하게 해요. 비율이 크면 게이트처럼 거의 끊고, 작으면 부드럽게 줄여요. 말끝이 잘리면 문턱을 낮추거나 유지를 늘리세요.'**
  String get filterGateHint;

  /// No description provided for @paramHarmonics.
  ///
  /// In ko, this message translates to:
  /// **'배음 수'**
  String get paramHarmonics;

  /// No description provided for @paramHold.
  ///
  /// In ko, this message translates to:
  /// **'유지'**
  String get paramHold;

  /// No description provided for @humDetect.
  ///
  /// In ko, this message translates to:
  /// **'자동으로 찾기'**
  String get humDetect;

  /// No description provided for @humDetectHint.
  ///
  /// In ko, this message translates to:
  /// **'파일에서 전원 험의 정확한 주파수를 찾아 넣어요.'**
  String get humDetectHint;

  /// No description provided for @humDetecting.
  ///
  /// In ko, this message translates to:
  /// **'찾는 중…'**
  String get humDetecting;

  /// No description provided for @humFound.
  ///
  /// In ko, this message translates to:
  /// **'{freq}에서 찾았어요'**
  String humFound(String freq);

  /// No description provided for @humNotFound.
  ///
  /// In ko, this message translates to:
  /// **'뚜렷한 험이 없어요.'**
  String get humNotFound;

  /// No description provided for @humDetectFailed.
  ///
  /// In ko, this message translates to:
  /// **'파일을 읽지 못했어요.'**
  String get humDetectFailed;

  /// No description provided for @filterLimiterHint.
  ///
  /// In ko, this message translates to:
  /// **'샘플 사이에서 솟는 봉우리(트루 피크)까지 보고 천장 아래로 지켜요. 손실 압축·재생 장치에서 찌그러지지 않게 보통 −1 dBTP로 둬요.'**
  String get filterLimiterHint;

  /// No description provided for @normalizeLoudnessHint.
  ///
  /// In ko, this message translates to:
  /// **'목표까지 올리다 트루 피크가 −1 dBTP에 닿으면 거기서 멈춰요. 더 크게 하려면 필터의 컴프레서·리미터로 봉우리를 먼저 눌러 두세요.'**
  String get normalizeLoudnessHint;

  /// No description provided for @filterNoiseHint.
  ///
  /// In ko, this message translates to:
  /// **'가장 조용한 곳(또는 고른 구간)에서 잰 노이즈로 시작해, 배경 소리가 커지거나 작아지면 따라가요. 노이즈만 1–2초 이어지는 곳이 가끔 있어야 잘 따라가요.'**
  String get filterNoiseHint;

  /// No description provided for @playerSelectionSpectrum.
  ///
  /// In ko, this message translates to:
  /// **'이 구간의 스펙트럼 보기'**
  String get playerSelectionSpectrum;

  /// No description provided for @spectrumTitle.
  ///
  /// In ko, this message translates to:
  /// **'구간 스펙트럼'**
  String get spectrumTitle;

  /// No description provided for @spectrumMeasuring.
  ///
  /// In ko, this message translates to:
  /// **'주파수를 재는 중…'**
  String get spectrumMeasuring;

  /// No description provided for @spectrumFailed.
  ///
  /// In ko, this message translates to:
  /// **'스펙트럼을 재지 못했어요. 구간이 너무 짧으면(1024프레임보다 짧으면) 잴 수 없어요.'**
  String get spectrumFailed;

  /// No description provided for @spectrumHint.
  ///
  /// In ko, this message translates to:
  /// **'곡선이나 봉우리를 눌러 주파수를 고르면 필터에 넘길 수 있어요. 험은 말소리가 쉬는 곳을 골라야 잘 보여요.'**
  String get spectrumHint;

  /// No description provided for @spectrumReadout.
  ///
  /// In ko, this message translates to:
  /// **'{hz} · {db} dB'**
  String spectrumReadout(String hz, String db);

  /// No description provided for @spectrumResolution.
  ///
  /// In ko, this message translates to:
  /// **'창 {fft} · {hz} Hz 간격'**
  String spectrumResolution(int fft, String hz);

  /// No description provided for @spectrumPeaks.
  ///
  /// In ko, this message translates to:
  /// **'두드러진 봉우리 (주변보다 솟은 정도)'**
  String get spectrumPeaks;

  /// No description provided for @spectrumNoPeaks.
  ///
  /// In ko, this message translates to:
  /// **'주변보다 6 dB 넘게 솟은 곳이 없어요.'**
  String get spectrumNoPeaks;

  /// No description provided for @spectrumPeakTip.
  ///
  /// In ko, this message translates to:
  /// **'크기 {db} dB'**
  String spectrumPeakTip(String db);

  /// No description provided for @spectrumPickFirst.
  ///
  /// In ko, this message translates to:
  /// **'주파수를 먼저 고르세요'**
  String get spectrumPickFirst;

  /// No description provided for @spectrumPicked.
  ///
  /// In ko, this message translates to:
  /// **'고른 주파수 {hz}'**
  String spectrumPicked(String hz);

  /// No description provided for @spectrumToNotch.
  ///
  /// In ko, this message translates to:
  /// **'노치로 깎기'**
  String get spectrumToNotch;

  /// No description provided for @spectrumToPeak.
  ///
  /// In ko, this message translates to:
  /// **'EQ 밴드로 {db} dB'**
  String spectrumToPeak(String db);

  /// No description provided for @spectrumToHum.
  ///
  /// In ko, this message translates to:
  /// **'험 제거 기본음으로'**
  String get spectrumToHum;

  /// No description provided for @spectrumApplied.
  ///
  /// In ko, this message translates to:
  /// **'{filter} — {hz}에 맞추고 켰어요. 미리듣기로 들어 보고 [변경 저장]으로 파일에 넣어요.'**
  String spectrumApplied(String filter, String hz);

  /// No description provided for @playerSpeedTip.
  ///
  /// In ko, this message translates to:
  /// **'재생 속도 — 음높이는 그대로 ([ / ] 키)'**
  String get playerSpeedTip;

  /// No description provided for @playerSpeedNormal.
  ///
  /// In ko, this message translates to:
  /// **'{speed} (원래 빠르기)'**
  String playerSpeedNormal(String speed);

  /// No description provided for @shortcutsTooltip.
  ///
  /// In ko, this message translates to:
  /// **'단축키'**
  String get shortcutsTooltip;

  /// No description provided for @shortcutsTitle.
  ///
  /// In ko, this message translates to:
  /// **'단축키'**
  String get shortcutsTitle;

  /// No description provided for @shortcutsGroupApp.
  ///
  /// In ko, this message translates to:
  /// **'앱'**
  String get shortcutsGroupApp;

  /// No description provided for @shortcutsGroupPlay.
  ///
  /// In ko, this message translates to:
  /// **'재생'**
  String get shortcutsGroupPlay;

  /// No description provided for @shortcutsGroupView.
  ///
  /// In ko, this message translates to:
  /// **'확대·이동'**
  String get shortcutsGroupView;

  /// No description provided for @shortcutsGroupSelect.
  ///
  /// In ko, this message translates to:
  /// **'구간 선택·편집'**
  String get shortcutsGroupSelect;

  /// No description provided for @scOpen.
  ///
  /// In ko, this message translates to:
  /// **'파일 열기'**
  String get scOpen;

  /// No description provided for @scRecord.
  ///
  /// In ko, this message translates to:
  /// **'녹음'**
  String get scRecord;

  /// No description provided for @scBatch.
  ///
  /// In ko, this message translates to:
  /// **'여러 파일 처리'**
  String get scBatch;

  /// No description provided for @scSettings.
  ///
  /// In ko, this message translates to:
  /// **'설정'**
  String get scSettings;

  /// No description provided for @scShortcuts.
  ///
  /// In ko, this message translates to:
  /// **'이 단축키 표'**
  String get scShortcuts;

  /// No description provided for @scCloseTab.
  ///
  /// In ko, this message translates to:
  /// **'탭 닫기'**
  String get scCloseTab;

  /// No description provided for @scNextTab.
  ///
  /// In ko, this message translates to:
  /// **'다음 탭'**
  String get scNextTab;

  /// No description provided for @scPrevTab.
  ///
  /// In ko, this message translates to:
  /// **'이전 탭'**
  String get scPrevTab;

  /// No description provided for @scHome.
  ///
  /// In ko, this message translates to:
  /// **'홈 탭으로'**
  String get scHome;

  /// No description provided for @scPlayPause.
  ///
  /// In ko, this message translates to:
  /// **'재생 / 일시정지'**
  String get scPlayPause;

  /// No description provided for @scBack5.
  ///
  /// In ko, this message translates to:
  /// **'5초 뒤로'**
  String get scBack5;

  /// No description provided for @scFwd5.
  ///
  /// In ko, this message translates to:
  /// **'5초 앞으로'**
  String get scFwd5;

  /// No description provided for @scStart.
  ///
  /// In ko, this message translates to:
  /// **'처음으로'**
  String get scStart;

  /// No description provided for @scSlower.
  ///
  /// In ko, this message translates to:
  /// **'재생 속도 한 단계 느리게'**
  String get scSlower;

  /// No description provided for @scFaster.
  ///
  /// In ko, this message translates to:
  /// **'재생 속도 한 단계 빠르게'**
  String get scFaster;

  /// No description provided for @scZoomTime.
  ///
  /// In ko, this message translates to:
  /// **'시간 확대·축소 (가리킨 지점 고정)'**
  String get scZoomTime;

  /// No description provided for @scPan.
  ///
  /// In ko, this message translates to:
  /// **'좌우 이동'**
  String get scPan;

  /// No description provided for @scZoomFreq.
  ///
  /// In ko, this message translates to:
  /// **'세로 확대·축소 (파형은 진폭, 스펙트로그램은 주파수)'**
  String get scZoomFreq;

  /// No description provided for @scPanFreq.
  ///
  /// In ko, this message translates to:
  /// **'주파수 위아래 이동'**
  String get scPanFreq;

  /// No description provided for @scPinch.
  ///
  /// In ko, this message translates to:
  /// **'트랙패드 모으기 / 밀기'**
  String get scPinch;

  /// No description provided for @scDragPan.
  ///
  /// In ko, this message translates to:
  /// **'그림을 끌어 이동'**
  String get scDragPan;

  /// No description provided for @scSelect.
  ///
  /// In ko, this message translates to:
  /// **'구간 선택'**
  String get scSelect;

  /// No description provided for @scEdge.
  ///
  /// In ko, this message translates to:
  /// **'구간 끝 조절'**
  String get scEdge;

  /// No description provided for @scCut.
  ///
  /// In ko, this message translates to:
  /// **'선택 구간 잘라내기'**
  String get scCut;

  /// No description provided for @scWheel.
  ///
  /// In ko, this message translates to:
  /// **'휠'**
  String get scWheel;

  /// No description provided for @scDrag.
  ///
  /// In ko, this message translates to:
  /// **'끌기'**
  String get scDrag;

  /// No description provided for @scDragEdge.
  ///
  /// In ko, this message translates to:
  /// **'구간 끝 끌기'**
  String get scDragEdge;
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
