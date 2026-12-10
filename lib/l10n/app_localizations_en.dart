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
  String get homeRecordAction => 'Record';

  @override
  String get recordTitle => 'Record';

  @override
  String get recordStart => 'Start recording';

  @override
  String get recordStop => 'Stop and open';

  @override
  String get recordIdleHint =>
      'Check the level, then start recording · 24-bit WAV';

  @override
  String recordFormat(String rate, String channels) {
    return '$rate kHz · $channels · 24-bit WAV';
  }

  @override
  String get recordMono => 'mono';

  @override
  String get recordStereo => 'stereo';

  @override
  String get recordSaveTo => 'Saved to';

  @override
  String recordDropped(String seconds) {
    return '$seconds s were lost because the disk could not keep up';
  }

  @override
  String recordStartFailed(String message) {
    return 'Could not start recording: $message';
  }

  @override
  String recordStopFailed(String message) {
    return 'Could not save the recording: $message';
  }

  @override
  String recordDeviceStopped(String message) {
    return 'The input stopped; saved up to that point: $message';
  }

  @override
  String get recordDiscardTitle => 'Discard the recording?';

  @override
  String get recordDiscardBody =>
      'What you have recorded so far will not be saved.';

  @override
  String get recordDiscard => 'Discard';

  @override
  String get recordKeep => 'Keep recording';

  @override
  String get recordClip => 'Clip';

  @override
  String get recordFilePrefix => 'Recording';

  @override
  String get recordDevice => 'Input';

  @override
  String recordDefaultDevice(String name) {
    return '$name (default)';
  }

  @override
  String get recordNoDevices => 'No input devices';

  @override
  String recordFellBack(String name) {
    return 'The chosen device was not found; opened $name instead';
  }

  @override
  String recordDeviceFailed(String message) {
    return 'Could not open the input device: $message';
  }

  @override
  String get recordPause => 'Pause';

  @override
  String get recordResume => 'Resume';

  @override
  String get recordPausedLabel => 'Paused — resuming continues the same file';

  @override
  String get recordChangeFolder => 'Change';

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
  String get historyShowInFolder => 'Show in folder';

  @override
  String get historyPlayPreview => 'Listen';

  @override
  String get historyStopPreview => 'Stop';

  @override
  String historyPlayFailed(String message) {
    return 'Could not play: $message';
  }

  @override
  String get historyFolderMissing => 'The folder is gone too';

  @override
  String get recordListen => 'Listen to what was recorded';

  @override
  String get recordListenStop => 'Stop';

  @override
  String recordListenFailed(String message) {
    return 'Could not open the recording: $message';
  }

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
      'Space play/pause  ·  ←/→ 5 s  ·  [ / ] speed  ·  Home start  ·  Del cut selection  ·  Esc back';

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
  String get playerAmpAxis => 'Amplitude';

  @override
  String get spectrogramScaleTip =>
      'Frequency axis: linear ↔ log (log gives low sounds more room)';

  @override
  String get spectrogramScaleLinear => 'Linear';

  @override
  String get spectrogramScaleLog => 'Log';

  @override
  String get spectrogramSettings => 'FFT size and window';

  @override
  String get spectrogramFftSize =>
      'FFT size (longer: finer frequency, blurrier time)';

  @override
  String get spectrogramFftAuto => 'Auto (follows zoom)';

  @override
  String get spectrogramWindow => 'Window function';

  @override
  String get spectrogramWindowRect => 'Rectangular (none)';

  @override
  String get playerHintTime =>
      'Wheel zoom · Alt+wheel vertical zoom · Shift+wheel pan · Shift+drag to select · drag its ends to adjust';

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
  String get playerSelectionSnapOn =>
      'Snap to zero crossings: on (no clicks at the edges)';

  @override
  String get playerSelectionSnapOff => 'Snap to zero crossings: off';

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
  String get exportEffects => 'Apply effects';

  @override
  String exportEffectsBaked(String effects) {
    return '$effects — already in this version, so left off';
  }

  @override
  String playerExportedGain(String name, String gain) {
    return 'Exported $name (normalized $gain)';
  }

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

  @override
  String get editHistoryTitle => 'Edit history';

  @override
  String get dockCollapse => 'Collapse';

  @override
  String get dockExpand => 'Expand';

  @override
  String get dockPresets => 'Presets';

  @override
  String get dockFilters => 'Filters';

  @override
  String get historyOriginal => 'Original';

  @override
  String historyEditName(int n) {
    return 'Edit $n';
  }

  @override
  String historyCount(int n, int max) {
    return '$n / max $max';
  }

  @override
  String get historyHint =>
      'Pick one to go back to that sound and its settings. [Save change] always builds a new edit from the original at the end; the other edits stay.';

  @override
  String historyBlockedCount(int max) {
    return 'The history holds up to $max edits. Delete one you no longer need to make room.';
  }

  @override
  String get historyBlockedDisk =>
      'Not enough free disk space for another edit.';

  @override
  String historyDisk(String size) {
    return 'Working copies $size';
  }

  @override
  String get presetVoice => 'Voice cleanup';

  @override
  String get presetHum50 => 'Hum removal 50 Hz';

  @override
  String get presetHum60 => 'Hum removal 60 Hz';

  @override
  String get presetRadio => 'Radio voice';

  @override
  String get presetMuffled => 'Muffled';

  @override
  String get presetLevel => 'Even out volume';

  @override
  String get presetsBuiltIn => 'Built in';

  @override
  String get presetsYours => 'Your presets';

  @override
  String get presetsEmpty =>
      'None yet. Set up the filters below and save them.';

  @override
  String get presetHint =>
      'Picking one only fills in the filter values. Press Save change to change the sound.';

  @override
  String get presetSave => 'Save current settings as a preset';

  @override
  String get presetNameLabel => 'Preset name';

  @override
  String get presetSaveAction => 'Save';

  @override
  String get presetDelete => 'Delete preset';

  @override
  String get presetNothingToSave => 'No filters to save. Turn on at least one.';

  @override
  String presetSaved(String name) {
    return 'Saved the $name preset';
  }

  @override
  String presetFull(int max) {
    return 'You can save up to $max presets.';
  }

  @override
  String get filterNoise => 'Noise suppression';

  @override
  String get filterGain => 'Gain';

  @override
  String get filterHighPass => 'High-pass (cut lows)';

  @override
  String get filterLowPass => 'Low-pass (cut highs)';

  @override
  String get filterBandPass => 'Band-pass';

  @override
  String get filterNotch => 'Notch (hum removal)';

  @override
  String get filterPeak => 'EQ band';

  @override
  String get filterCompressor => 'Compressor';

  @override
  String get filterLimiter => 'Limiter';

  @override
  String get paramFreq => 'Frequency';

  @override
  String get paramOrder => 'Slope';

  @override
  String get paramQ => 'Q';

  @override
  String get paramGain => 'Gain';

  @override
  String get paramThreshold => 'Threshold';

  @override
  String get paramRatio => 'Ratio';

  @override
  String get paramAttack => 'Attack';

  @override
  String get paramRelease => 'Release';

  @override
  String get paramKnee => 'Knee';

  @override
  String get paramMakeup => 'Makeup';

  @override
  String get paramCeiling => 'Ceiling';

  @override
  String get paramStrength => 'Strength';

  @override
  String get filterApply => 'Save change';

  @override
  String get filterApplyHint =>
      'Changes the sound right away, without playing it. You can go back from the history on the left.';

  @override
  String get filterPreview => 'Preview';

  @override
  String get filterPreviewHint =>
      'Turn on to hear filter changes in playback as you make them.';

  @override
  String get filterPreviewOn =>
      'Playing through the filters. The file changes only with Save change.';

  @override
  String filterPreviewFailed(String message) {
    return 'Couldn\'t preview the filters: $message';
  }

  @override
  String get dockTitle => 'Sound shaping';

  @override
  String get dockEffects => 'Effects';

  @override
  String get effectsHint =>
      'These measure the whole file first, so they\'re applied with Save change or when exporting.';

  @override
  String get effectsPreviewHint =>
      'Not heard in the preview. Press Save change to apply them.';

  @override
  String get filterNormalizePeak => 'Peak normalize';

  @override
  String get filterNormalizeLoudness => 'Loudness normalize (LUFS)';

  @override
  String get filterFade => 'Fade in/out';

  @override
  String get paramTarget => 'Target';

  @override
  String get paramFadeIn => 'Fade in';

  @override
  String get paramFadeOut => 'Fade out';

  @override
  String get presetPodcast => 'Podcast';

  @override
  String normalizeGain(String db) {
    return '$db dB';
  }

  @override
  String normalizeGainLimited(String db) {
    return '$db dB, true-peak-limited';
  }

  @override
  String filterApplying(int percent) {
    return 'Applying… $percent%';
  }

  @override
  String get filterApplyNone =>
      'No filters are on. Turn one on or pick a preset.';

  @override
  String filterApplied(int n) {
    return 'Created edit $n';
  }

  @override
  String filterApplyFailed(String message) {
    return 'Couldn\'t apply: $message';
  }

  @override
  String get filterApplyCancelled => 'Apply stopped';

  @override
  String get filterReset => 'Turn all off';

  @override
  String memoryLabel(String size) {
    return 'Memory $size';
  }

  @override
  String memoryTooltip(String current, String peak) {
    return 'Now $current · peak $peak';
  }

  @override
  String get historySave => 'Save';

  @override
  String get historyDelete => 'Delete';

  @override
  String historyDeleteTitle(String name) {
    return 'Delete $name?';
  }

  @override
  String get historyDeleteBody =>
      'This removes this edit\'s audio file and its history entry. It can\'t be undone. Later edits are kept.';

  @override
  String get historyDeleteConfirm => 'Delete';

  @override
  String historyDeleted(String name) {
    return 'Deleted $name';
  }

  @override
  String historyRestored(int n) {
    return 'Restored $n edits from the archive. Continuing from the latest one.';
  }

  @override
  String get settingsSectionArchive => 'Edit archive';

  @override
  String get archiveHint =>
      'Edits made with Save change are kept here. Opening the original again brings its edit history back.';

  @override
  String archiveUsage(String size, int n) {
    return '$size · $n originals';
  }

  @override
  String get archiveEmpty => 'No archived edits.';

  @override
  String archiveSourceEdits(int n, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n edits',
      one: '1 edit',
    );
    return '$_temp0 · $size';
  }

  @override
  String get archiveMissing => 'Original missing';

  @override
  String get archiveDeleteSource => 'Delete this file\'s edits';

  @override
  String get archiveDeleteMissing => 'Delete all with a missing original';

  @override
  String archiveDeleteTitle(String name, int n) {
    return 'Delete $n edits of $name?';
  }

  @override
  String archiveDeleteMissingTitle(int n) {
    return 'Delete $n histories whose original is missing?';
  }

  @override
  String get archiveDeleteBody =>
      'This removes the archived audio files and their history. It can\'t be undone.';

  @override
  String archiveFolder(String path) {
    return 'Location: $path';
  }

  @override
  String get archiveLimit => 'Size limit';

  @override
  String get archiveLimitNone => 'None';

  @override
  String get archiveLimitHint =>
      'Above it, the histories of the originals edited longest ago are deleted first (the file open now is kept).';

  @override
  String archiveLimitConfirmTitle(String limit) {
    return 'Lower the size limit to $limit?';
  }

  @override
  String archiveLimitConfirmBody(int count, String size) {
    return 'The edit histories of $count originals ($size) will be deleted now. This can\'t be undone.';
  }

  @override
  String get archiveLimitApply => 'Lower and delete';

  @override
  String archivePruned(int count) {
    return 'The archive went over its limit; deleted the histories of $count older originals';
  }

  @override
  String get archiveImport => 'Import…';

  @override
  String get archiveExport => 'Export to move to another computer';

  @override
  String archiveExportTitle(String name) {
    return 'Export the edit history of $name';
  }

  @override
  String archiveExportBody(String summary) {
    return 'Packs $summary into one zip file. Import it on another computer from Settings → Edit archive → Import to carry on there.';
  }

  @override
  String archiveIncludeSource(String size) {
    return 'Include the original file ($size)';
  }

  @override
  String get archiveIncludeSourceMissing =>
      'Include the original file (original not found)';

  @override
  String get archiveIncludeSourceHint =>
      'Include it if the other computer doesn\'t have the original. It is unpacked next to the zip on import.';

  @override
  String get archiveExportAction => 'Export';

  @override
  String archiveBundleName(String name) {
    return '$name edits.zip';
  }

  @override
  String get archiveExporting => 'Exporting…';

  @override
  String get archiveImporting => 'Importing…';

  @override
  String archiveExported(String path) {
    return 'Exported: $path';
  }

  @override
  String archiveExportFailed(String message) {
    return 'Could not export: $message';
  }

  @override
  String archiveImported(String name, int count) {
    return '$name: imported $count edits.';
  }

  @override
  String archiveImportSkipped(int count) {
    return 'Skipped $count already here.';
  }

  @override
  String archiveImportExtracted(String path) {
    return 'Unpacked the original to $path. Open that file to carry on.';
  }

  @override
  String archiveImportLinked(String path) {
    return 'Linked to the original on this computer ($path).';
  }

  @override
  String get archiveImportNoSource =>
      'The original isn\'t on this computer. Open the same original file and this history continues.';

  @override
  String archiveImportFailed(String message) {
    return 'Could not import: $message';
  }

  @override
  String get archiveImportCancelled => 'Import stopped';

  @override
  String get tabHome => 'Home';

  @override
  String get tabPlaying => 'Playing — click to pause';

  @override
  String tabClose(String shortcut) {
    return 'Close tab ($shortcut)';
  }

  @override
  String get noiseBakedHint =>
      'Built into this version. Changing the strength or switching it off rebuilds it from the original';

  @override
  String noiseRebuilt(int number) {
    return 'Rebuilt edit $number from the original';
  }

  @override
  String get tabList => 'Open tabs';

  @override
  String get editMenu => 'Edit segments';

  @override
  String get editCut => 'Cut';

  @override
  String get editKeep => 'Keep only the selection';

  @override
  String get editSilence => 'Replace with silence';

  @override
  String get editInsertSilence => 'Insert silence…';

  @override
  String editCutLabel(String range) {
    return 'Cut $range';
  }

  @override
  String editKeepLabel(String range) {
    return 'Keep $range';
  }

  @override
  String editSilenceLabel(String range) {
    return 'Silence $range';
  }

  @override
  String editInsertLabel(String at, String seconds) {
    return 'Insert silence at $at ($seconds s)';
  }

  @override
  String editTimelineCount(int n) {
    return '$n segment edits';
  }

  @override
  String get editNothingLeft => 'That would leave no sound';

  @override
  String get editBusy => 'You can\'t edit while a change is being applied';

  @override
  String get insertSilenceTitle => 'Insert silence';

  @override
  String insertSilenceBody(String at) {
    return 'Length of silence to insert at $at';
  }

  @override
  String get insertSilenceSeconds => 's';

  @override
  String get insertSilenceInvalid => 'Enter 0.01–600 seconds';

  @override
  String get insertSilenceConfirm => 'Insert';

  @override
  String get previewBaseMaking => 'Preparing the edited timeline for preview…';

  @override
  String get editTrimSilence => 'Trim silence at the ends…';

  @override
  String get editShortenSilence => 'Shorten long silences…';

  @override
  String get silenceTrimTitle => 'Trim silence at the ends';

  @override
  String get silenceShortenTitle => 'Shorten long silences';

  @override
  String get silenceThreshold => 'Silence threshold';

  @override
  String get silencePad => 'Padding to keep around the sound';

  @override
  String get silenceLonger => 'Silences longer than';

  @override
  String get silenceKeep => 'Shorten them to';

  @override
  String get silenceInvalid =>
      'Threshold −90–−10 dBFS, lengths 0–60 s (shortened length below the limit)';

  @override
  String get silenceConfirm => 'Find and cut';

  @override
  String get silenceScanning => 'Looking for silence…';

  @override
  String editTrimLabel(String removed) {
    return 'Trim silence at the ends ($removed s)';
  }

  @override
  String editShortenLabel(String count, String removed) {
    return 'Shorten $count silences ($removed s shorter)';
  }

  @override
  String silenceLevels(String floor, String median) {
    return 'This sound: noise floor about $floor dBFS · typical level about $median dBFS';
  }

  @override
  String get silenceLevelsPending =>
      'The waveform is still being measured, so the levels aren\'t known yet';

  @override
  String silenceUseSuggested(String threshold) {
    return 'Use the suggested $threshold dBFS';
  }

  @override
  String silenceNoneEnds(String threshold) {
    return 'Nothing at the very start or end is quieter than $threshold dBFS — the file starts and ends with sound. Use Shorten long silences for the gaps in between.';
  }

  @override
  String silenceNoneLong(String threshold, String longer, String longest) {
    return 'Nothing stays quieter than $threshold dBFS for more than $longer s (longest $longest s). Try a shorter limit or a higher threshold.';
  }

  @override
  String cutPreviewSummary(
    String count,
    String removed,
    String before,
    String after,
  ) {
    return '$count cuts · $removed s shorter ($before → $after)';
  }

  @override
  String get cutPreviewPrev => 'Previous cut (listen from 1 s before)';

  @override
  String get cutPreviewNext => 'Next cut (listen from 1 s before)';

  @override
  String get cutPreviewCancel => 'Cancel';

  @override
  String get cutPreviewConfirm => 'Cut';

  @override
  String get waveChannelsToggle =>
      'Show left and right channels separately or combined';

  @override
  String get paneSplitterHint =>
      'Drag to resize the waveform and spectrogram (double-click to reset)';

  @override
  String get loudnessToggle => 'Show or hide loudness';

  @override
  String get loudnessScopeFile => 'Whole file';

  @override
  String get loudnessScopeSelection => 'Selection';

  @override
  String get loudnessMeasuring => 'Measuring…';

  @override
  String get loudnessUnknown => 'Could not measure';

  @override
  String get loudnessIntegrated => 'Integrated';

  @override
  String get loudnessIntegratedTip =>
      'Integrated loudness (ITU-R BS.1770): the level of the whole, weighted like the ear hears it. Podcasts often aim for −16, broadcast for −23 LUFS.';

  @override
  String get loudnessShortTerm => 'Short-term max';

  @override
  String get loudnessShortTermTip =>
      'Highest loudness over a 3 s window (LUFS)';

  @override
  String get loudnessMomentary => 'Momentary max';

  @override
  String get loudnessMomentaryTip =>
      'Highest loudness over a 0.4 s window (LUFS)';

  @override
  String get loudnessRange => 'LRA';

  @override
  String get loudnessRangeTip =>
      'Loudness range (EBU Tech 3342): how far apart the loud and quiet parts are (LU). Speech is usually 3–8 LU; a compressor narrows it.';

  @override
  String get loudnessSamplePeak => 'Sample peak';

  @override
  String get loudnessSamplePeakTip => 'The largest sample value (dBFS)';

  @override
  String get loudnessTruePeak => 'True peak';

  @override
  String get loudnessClips => 'Clipping';

  @override
  String get loudnessNoClips => 'none';

  @override
  String get loudnessClipsTip =>
      'Places where more than 3 samples in a row hit full scale (0 dBFS) — the sound may be cut off and distorted. Click a red mark on the waveform to go there.';

  @override
  String get loudnessClipPrev => 'Previous clip (listen from 1 s before)';

  @override
  String get loudnessClipNext => 'Next clip (listen from 1 s before)';

  @override
  String loudnessTruePeakTip(String ceiling) {
    return 'The real peak including between samples (dBTP, 4× oversampled). Above $ceiling dBTP the sound may distort after conversion or compression.';
  }

  @override
  String loudnessClipCount(String count) {
    return '$count';
  }

  @override
  String get batchTitle => 'Process many files';

  @override
  String get batchHomeAction => 'Process many files';

  @override
  String get batchLeaveTitle => 'Stop processing?';

  @override
  String get batchLeaveBody =>
      'The current file stops and the rest are not processed. Files already made stay.';

  @override
  String get batchLeaveKeep => 'Keep going';

  @override
  String get batchLeaveStop => 'Stop and leave';

  @override
  String get batchAddFiles => 'Add files…';

  @override
  String get batchClear => 'Remove all';

  @override
  String get batchEmpty =>
      'Drop audio files here or choose them with Add files.\nThe same preset is applied to every file, one after another.';

  @override
  String get batchNoiseSkipped =>
      'no noise-only part, so noise reduction was left out';

  @override
  String get batchMissing => 'File not found';

  @override
  String get batchCancelledItem => 'Stopped';

  @override
  String get batchRemove => 'Remove from the list';

  @override
  String get batchPreset => 'Preset';

  @override
  String get batchConvertOnly => 'Convert only (no filters)';

  @override
  String get batchPresetNone => 'No filters or effects';

  @override
  String get batchNoise => 'Noise reduction';

  @override
  String get batchNoiseHint =>
      'Measures the quietest part of each file as its noise and follows the background as it changes';

  @override
  String get batchStrength => 'Strength';

  @override
  String get batchSaveTo => 'Save to';

  @override
  String get batchBesideOriginal => 'Next to each original';

  @override
  String get batchOneFolder => 'One folder';

  @override
  String get batchSuffix => 'Add to the name';

  @override
  String get batchStop => 'Stop';

  @override
  String get batchRestart => 'Process all again';

  @override
  String batchSkippedFiles(String count) {
    return 'Left out $count files that aren\'t audio';
  }

  @override
  String batchFileCount(String count) {
    return '$count files';
  }

  @override
  String batchClips(String count) {
    return '$count clips';
  }

  @override
  String batchFailed(String message) {
    return 'Failed: $message';
  }

  @override
  String batchSuffixHint(String example) {
    return 'e.g. $example · a number is added if the name is taken';
  }

  @override
  String batchRunning(String current, String total) {
    return 'Processing $current of $total…';
  }

  @override
  String batchDone(String done, String failed) {
    return 'Finished — $done done, $failed failed';
  }

  @override
  String batchStart(String count) {
    return 'Process $count files';
  }

  @override
  String get batchStartEmpty => 'Start processing';

  @override
  String get filterDcRemove => 'DC offset removal';

  @override
  String get filterDcRemoveHint =>
      'Recenters a waveform that sits off zero (0 Hz). You won\'t hear a difference, but it frees headroom and softens clicks at cuts.';

  @override
  String get filterLowShelf => 'Low shelf (all lows)';

  @override
  String get filterHighShelf => 'High shelf (all highs)';

  @override
  String get filterTilt => 'Tilt EQ (brighter / darker)';

  @override
  String get filterDeEsser => 'De-esser (tame sibilance)';

  @override
  String get paramReduction => 'Max cut';

  @override
  String get presetVoiceEnhance => 'Voice enhance';

  @override
  String get filterAiDenoise => 'AI voice denoise';

  @override
  String get filterAiDenoiseHint =>
      'A small speech model (RNNoise) keeps the voice and removes fans, keyboards and street noise. No noise-only section is needed. Don\'t use it on music — it treats instruments as noise.';

  @override
  String get paramAmount => 'Amount';

  @override
  String get presetVoiceAi => 'AI voice cleanup';

  @override
  String get filterHumRemove => 'Hum removal (with harmonics)';

  @override
  String get filterGate => 'Noise gate (quieter pauses)';

  @override
  String get filterGateHint =>
      'Makes parts quieter than the threshold, like pauses between words, even quieter. A high ratio nearly shuts them off like a gate; a low one eases them down. If word endings get cut, lower the threshold or raise the hold.';

  @override
  String get paramHarmonics => 'Harmonics';

  @override
  String get paramHold => 'Hold';

  @override
  String get humDetect => 'Find automatically';

  @override
  String get humDetectHint =>
      'Finds the exact mains hum frequency in the file.';

  @override
  String get humDetecting => 'Searching…';

  @override
  String humFound(String freq) {
    return 'Found at $freq';
  }

  @override
  String get humNotFound => 'No clear hum.';

  @override
  String get humDetectFailed => 'Could not read the file.';

  @override
  String get filterLimiterHint =>
      'Keeps even the peaks between samples (true peak) under the ceiling. −1 dBTP is the usual choice so lossy encoding and playback devices don\'t distort.';

  @override
  String get normalizeLoudnessHint =>
      'Stops raising the level once the true peak reaches −1 dBTP. To get louder, tame the peaks first with the compressor or limiter in Filters.';

  @override
  String get filterNoiseHint =>
      'Starts from the noise measured in the quietest part (or the chosen range) and follows the background as it gets louder or quieter. It follows best when there are occasional moments of noise alone, a second or two long.';

  @override
  String get playerSelectionSpectrum => 'Show the spectrum of this range';

  @override
  String get spectrumTitle => 'Range spectrum';

  @override
  String get spectrumMeasuring => 'Measuring frequencies…';

  @override
  String get spectrumFailed =>
      'Could not measure the spectrum. A range shorter than 1024 frames is too short.';

  @override
  String get spectrumHint =>
      'Click the curve or a peak to pick a frequency and hand it to a filter. Hum shows best in a pause between words.';

  @override
  String spectrumReadout(String hz, String db) {
    return '$hz · $db dB';
  }

  @override
  String spectrumResolution(int fft, String hz) {
    return '$fft-point window · $hz Hz apart';
  }

  @override
  String get spectrumPeaks =>
      'Prominent peaks (how far above their surroundings)';

  @override
  String get spectrumNoPeaks =>
      'Nothing stands more than 6 dB above its surroundings.';

  @override
  String spectrumPeakTip(String db) {
    return 'Level $db dB';
  }

  @override
  String get spectrumPickFirst => 'Pick a frequency first';

  @override
  String spectrumPicked(String hz) {
    return 'Picked $hz';
  }

  @override
  String get spectrumToNotch => 'Notch it out';

  @override
  String spectrumToPeak(String db) {
    return 'EQ band $db dB';
  }

  @override
  String get spectrumToHum => 'Use as hum base';

  @override
  String spectrumApplied(String filter, String hz) {
    return '$filter set to $hz and turned on. Listen with Preview, then Save changes to put it in the file.';
  }

  @override
  String get playerSpeedTip =>
      'Playback speed — pitch stays the same ([ / ] keys)';

  @override
  String playerSpeedNormal(String speed) {
    return '$speed (normal)';
  }

  @override
  String get shortcutsTooltip => 'Shortcuts';

  @override
  String get shortcutsTitle => 'Keyboard shortcuts';

  @override
  String get shortcutsGroupApp => 'App';

  @override
  String get shortcutsGroupPlay => 'Playback';

  @override
  String get shortcutsGroupView => 'Zoom and scroll';

  @override
  String get shortcutsGroupSelect => 'Selection and editing';

  @override
  String get scOpen => 'Open file';

  @override
  String get scRecord => 'Record';

  @override
  String get scBatch => 'Process many files';

  @override
  String get scSettings => 'Settings';

  @override
  String get scShortcuts => 'This shortcut list';

  @override
  String get scCloseTab => 'Close tab';

  @override
  String get scNextTab => 'Next tab';

  @override
  String get scPrevTab => 'Previous tab';

  @override
  String get scHome => 'Back to the Home tab';

  @override
  String get scPlayPause => 'Play / pause';

  @override
  String get scBack5 => 'Back 5 seconds';

  @override
  String get scFwd5 => 'Forward 5 seconds';

  @override
  String get scStart => 'Jump to start';

  @override
  String get scSlower => 'Playback speed down one step';

  @override
  String get scFaster => 'Playback speed up one step';

  @override
  String get scZoomTime => 'Zoom time (keeps the pointed spot)';

  @override
  String get scPan => 'Scroll left / right';

  @override
  String get scZoomFreq =>
      'Vertical zoom (amplitude on the waveform, frequency on the spectrogram)';

  @override
  String get scPanFreq => 'Scroll frequency up / down';

  @override
  String get scPinch => 'Trackpad pinch / swipe';

  @override
  String get scDragPan => 'Drag the view to move';

  @override
  String get scSelect => 'Select a range';

  @override
  String get scEdge => 'Adjust a range edge';

  @override
  String get scCut => 'Cut the selection';

  @override
  String get scWheel => 'Wheel';

  @override
  String get scDrag => 'Drag';

  @override
  String get scDragEdge => 'Drag a range edge';
}
