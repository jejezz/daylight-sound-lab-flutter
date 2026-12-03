// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get aboutTooltip => 'About';

  @override
  String aboutVersion(String version, String build) {
    return 'Version $version (build $build)';
  }

  @override
  String get aboutOpenSourceLicenses => 'Open Source Licenses';

  @override
  String get aboutRepository => 'GitHub';

  @override
  String get commonClose => 'Close';

  @override
  String aboutMenuItem(String appName) {
    return 'About $appName';
  }

  @override
  String get themeSystem => 'Follow System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get languageSystemShort => 'System';

  @override
  String get settingsTooltip => 'Settings';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSectionAppearance => 'Appearance';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsMode => 'Mode';

  @override
  String get settingsModeSystem => 'System';

  @override
  String get settingsPalette => 'Color scheme';

  @override
  String get settingsPaletteSaturn => 'Saturn';

  @override
  String get settingsPaletteTeal => 'Teal';

  @override
  String get settingsPaletteAmber => 'Amber';

  @override
  String get settingsPaletteRose => 'Rose';

  @override
  String get settingsPaletteSlate => 'Slate';

  @override
  String get settingsPaletteHighContrast => 'High contrast';

  @override
  String get aboutTagline =>
      'An audio workbench for playback, recording, analysis, conversion and effects';

  @override
  String get aboutDescription =>
      'Play and record audio, and analyze sound through its waveform and spectrum. Convert formats and sample rates and apply effects in one place.';

  @override
  String get homeEmptyTitle => 'Drop audio files here';

  @override
  String get homeEmptyAction => 'Open file';

  @override
  String get updateCheckMenuItem => 'Check for Updates';

  @override
  String get updateChecking => 'Checking for updates…';

  @override
  String get updateAvailableTitle => 'A new version is available';

  @override
  String updateAvailableBody(String appName, String current, String latest) {
    return '$appName $latest is available. You have $current.';
  }

  @override
  String get updateReleaseNotes => 'What\'s new';

  @override
  String updateMoreChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'and $count more',
      one: 'and 1 more',
    );
    return '$_temp0';
  }

  @override
  String get updateViewReleaseNotes => 'Release notes';

  @override
  String get updateNow => 'Update now';

  @override
  String get updateLater => 'Later';

  @override
  String get updateSkipVersion => 'Skip this version';

  @override
  String get updateDownloading => 'Downloading…';

  @override
  String get updateVerifying => 'Verifying the file…';

  @override
  String updateDownloadProgress(String received, String total) {
    return '$received / $total';
  }

  @override
  String get updateCancel => 'Cancel';

  @override
  String get updateFailedTitle => 'Couldn\'t update';

  @override
  String get updateCheckFailedTitle => 'Couldn\'t check for updates';

  @override
  String get updateErrorNetwork =>
      'Couldn\'t reach the update server. Check your internet connection and try again.';

  @override
  String get updateErrorChecksum =>
      'The downloaded file didn\'t pass verification, so it was not installed. Please try again later.';

  @override
  String get updateErrorInstall => 'Couldn\'t start the installation.';

  @override
  String get updateErrorGeneric =>
      'The update server sent an unexpected response. Please try again later.';

  @override
  String get updateUpToDateTitle => 'You\'re up to date';

  @override
  String updateUpToDateBody(String version) {
    return 'You\'re using version $version.';
  }

  @override
  String get updateUnavailableTitle => 'Install it manually';

  @override
  String updateUnavailableBody(String latest) {
    return 'Version $latest is available, but the app can\'t install it automatically. Please download it from the release page.';
  }

  @override
  String get updateOpenReleasePage => 'Open release page';

  @override
  String get updateBrowserDownloadTitle => 'Downloading in your browser';

  @override
  String updateBrowserDownloadBody(String appName) {
    return 'Your browser is downloading the new version. Open the DMG and drag $appName to the Applications folder. If it\'s running, quit it first and replace the old copy.';
  }

  @override
  String get updateMacosOpenedTitle => 'The installer window is open';

  @override
  String updateMacosOpenedBody(String appName) {
    return 'In the window that opened, drag $appName to the Applications folder. If it\'s running, quit it first and replace the old copy.';
  }

  @override
  String get updateWindowsInstallTitle => 'The installer is open';

  @override
  String updateWindowsInstallBody(String appName) {
    return '$appName must quit before it can be updated. Follow the installer\'s instructions.';
  }

  @override
  String updateQuitApp(String appName) {
    return 'Quit $appName';
  }

  @override
  String get updateLinuxInstallTitle => 'Ready to install';

  @override
  String updateLinuxInstallBody(String appName) {
    return '$appName will quit and install the update, then start again automatically.';
  }

  @override
  String get updateQuitAndInstall => 'Quit and install';

  @override
  String get updateBusyTitle => 'Can\'t update right now';

  @override
  String get updateBusyBody =>
      'A task is in progress. Please try again when it has finished.';

  @override
  String get homeDropFormats =>
      'WAV · MP3 · FLAC · OGG · M4A · AAC · AIFF · CAF';

  @override
  String get fileTypeAudio => 'Audio files';

  @override
  String homeSkippedNonAudio(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Skipped $count items that aren\'t audio files',
      one: 'Skipped 1 item that isn\'t an audio file',
    );
    return '$_temp0';
  }

  @override
  String get historyTitle => 'History';

  @override
  String get historyClear => 'Clear';

  @override
  String get historyEmpty =>
      'No files opened yet. Drop one above or press Open file.';

  @override
  String get historyRemove => 'Remove from history';

  @override
  String get historyMissing => 'File not found';

  @override
  String historyMissingSnack(String name) {
    return 'Can\'t find $name';
  }

  @override
  String get historyCleared => 'History cleared';

  @override
  String get historyUndo => 'Undo';

  @override
  String get playerTitle => 'Player';

  @override
  String get playerPlay => 'Play';

  @override
  String get playerPause => 'Pause';

  @override
  String get playerStop => 'Stop';

  @override
  String get playerRestart => 'Back to start';

  @override
  String get playerVolume => 'Volume';

  @override
  String playerSampleRate(String khz) {
    return '$khz kHz';
  }

  @override
  String get playerMono => 'Mono';

  @override
  String get playerStereo => 'Stereo';

  @override
  String playerChannels(int count) {
    return '$count channels';
  }

  @override
  String playerBits(int bits) {
    return '$bits-bit';
  }

  @override
  String playerError(String message) {
    return 'Playback error: $message';
  }

  @override
  String playerOpenFailed(String name) {
    return 'Can\'t open $name';
  }

  @override
  String get playerBack => 'Back';

  @override
  String get playerShortcutsHint =>
      'Space play/pause  ·  ←/→ 5 s  ·  Home start  ·  Esc back';

  @override
  String get playerWaveform => 'Waveform — click to jump to that position';

  @override
  String get playerSpectrogram =>
      'Spectrogram — time across, frequency (Hz) up. Click to jump to that position';

  @override
  String get playerNoiseReduction => 'Noise reduction';

  @override
  String get playerNoiseStrength => 'Strength';

  @override
  String get playerNoiseAnalyzing => 'Measuring the noise…';

  @override
  String get playerNoiseFailed => 'Couldn\'t measure the noise in this file';

  @override
  String get playerZoomTime => 'Time';

  @override
  String get playerZoomFreq => 'Frequency';

  @override
  String get playerZoomIn => 'Zoom in';

  @override
  String get playerZoomOut => 'Zoom out';

  @override
  String get playerZoomFit => 'Fit all';

  @override
  String get playerFollow => 'Follow the playhead';

  @override
  String get playerWaveformTitle => 'Waveform';

  @override
  String get playerSpectrogramTitle => 'Spectrogram';

  @override
  String get playerHintTime =>
      'Wheel zoom · Shift+wheel pan · Shift+drag to select · drag its ends to adjust';

  @override
  String get playerHintFreq =>
      'Wheel time zoom · Alt+wheel frequency zoom · Shift+wheel pan · Shift+drag to select · drag its ends to adjust';

  @override
  String playerSelectionLength(String seconds) {
    return '$seconds s';
  }

  @override
  String get playerSelectionPlay => 'Play selection';

  @override
  String get playerSelectionLoop => 'Loop selection';

  @override
  String get playerSelectionAsNoise => 'Use as noise';

  @override
  String get playerSelectionClear => 'Clear selection';

  @override
  String get playerNoiseFromSelection => 'Based on your selection';

  @override
  String get playerNoiseAuto => 'Back to automatic';

  @override
  String get playerNoiseRangeFailed =>
      'The selection is too short or silent. Pick a longer stretch that has only noise.';

  @override
  String get playerExport => 'Export';

  @override
  String get playerExporting => 'Exporting…';

  @override
  String get exportTitle => 'Export';

  @override
  String get exportScope => 'Range';

  @override
  String get exportScopeAll => 'Whole file';

  @override
  String get exportScopeSelection => 'Selection';

  @override
  String get exportFormat => 'Format';

  @override
  String get exportBits16 => '16-bit';

  @override
  String get exportBits24 => '24-bit';

  @override
  String get exportBits32 => '32-bit float';

  @override
  String get exportHint16 =>
      'CD quality. Dither spreads out the quantization noise.';

  @override
  String get exportHint24 =>
      'High-quality working format. A 16-bit source is kept sample for sample.';

  @override
  String get exportHint32 => 'Float as is. Good for intermediate files.';

  @override
  String get exportDenoise => 'Apply noise reduction';

  @override
  String get exportAction => 'Export';

  @override
  String get exportCancel => 'Cancel';

  @override
  String playerExported(String name) {
    return 'Exported $name';
  }

  @override
  String playerExportFailed(String message) {
    return 'Couldn\'t export: $message';
  }

  @override
  String get playerExportSameFile =>
      'You can\'t overwrite the original. Choose another name.';

  @override
  String get exportFormatWav => 'WAV';

  @override
  String get exportFormatFlac => 'FLAC';

  @override
  String get exportFlacHint =>
      'Choosing FLAC saves with lossless compression: it sounds identical to WAV and is usually about half the size.';

  @override
  String get exportBitDepth => 'Bit depth';

  @override
  String get exportRate => 'Sample rate';

  @override
  String get exportRateOriginal => 'Original';

  @override
  String exportRateCurrent(String rate) {
    return 'Current: $rate kHz';
  }

  @override
  String get exportRateHint =>
      'Choosing a rate other than the original recalculates the audio. Going up loses nothing but adds no new detail.';

  @override
  String playerExportProgress(int percent) {
    return 'Exporting… $percent%';
  }

  @override
  String get playerExportStop => 'Stop';

  @override
  String get playerExportCancelled => 'Export stopped';

  @override
  String get exportScopeHas => 'Selection: yes';

  @override
  String get exportScopeNone => 'Selection: none';
}
