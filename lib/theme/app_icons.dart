// 생성한 파일 — 고치지 말고 tool/icon/phosphor.json을 고친 뒤
// `python3 tool/icon/phosphor_icons.py`를 다시 실행한다.
//
// From jejezz/application-release-templates common/ (conventions/icons.md).

import 'package:flutter/material.dart';

/// 앱 안의 UI 아이콘은 Phosphor Icons의 Duotone 세트다. 앱 아이콘과 트레이 아이콘은 따로다.
@immutable
class AppIconData {
  const AppIconData(this.primary, this.secondary);

  /// 진하게 그리는 선.
  final IconData primary;

  /// 뒤에 옅게 까는 면.
  final IconData secondary;
}

abstract final class AppIcons {
  static const _family = 'PhosphorDuotone';

  /// `arrowLeft`
  static const back = AppIconData(
    IconData(0xe059, fontFamily: _family),
    IconData(0xe058, fontFamily: _family),
  );

  /// `x`
  static const close = AppIconData(
    IconData(0xe4f7, fontFamily: _family),
    IconData(0xe4f6, fontFamily: _family),
  );

  /// `check`
  static const check = AppIconData(
    IconData(0xe183, fontFamily: _family),
    IconData(0xe182, fontFamily: _family),
  );

  /// `gear`
  static const settings = AppIconData(
    IconData(0xe271, fontFamily: _family),
    IconData(0xe270, fontFamily: _family),
  );

  /// `info`
  static const info = AppIconData(
    IconData(0xe2cf, fontFamily: _family),
    IconData(0xe2ce, fontFamily: _family),
  );

  /// `keyboard`
  static const keyboard = AppIconData(
    IconData(0xe2d9, fontFamily: _family),
    IconData(0xe2d8, fontFamily: _family),
  );

  /// `palette`
  static const appearance = AppIconData(
    IconData(0xe6c9, fontFamily: _family),
    IconData(0xe6c8, fontFamily: _family),
  );

  /// `globe`
  static const language = AppIconData(
    IconData(0xe289, fontFamily: _family),
    IconData(0xe288, fontFamily: _family),
  );

  /// `monitor`
  static const themeSystem = AppIconData(
    IconData(0xe32f, fontFamily: _family),
    IconData(0xe32e, fontFamily: _family),
  );

  /// `sun`
  static const themeLight = AppIconData(
    IconData(0xe473, fontFamily: _family),
    IconData(0xe472, fontFamily: _family),
  );

  /// `moon`
  static const themeDark = AppIconData(
    IconData(0xe331, fontFamily: _family),
    IconData(0xe330, fontFamily: _family),
  );

  /// `circleHalf`
  static const highContrast = AppIconData(
    IconData(0xe18d, fontFamily: _family),
    IconData(0xe18c, fontFamily: _family),
  );

  /// `folderOpen`
  static const openFile = AppIconData(
    IconData(0xe257, fontFamily: _family),
    IconData(0xe256, fontFamily: _family),
  );

  /// `waveform`
  static const waveform = AppIconData(
    IconData(0xe803, fontFamily: _family),
    IconData(0xe802, fontFamily: _family),
  );

  /// `fileArrowUp`
  static const drop = AppIconData(
    IconData(0xe61f, fontFamily: _family),
    IconData(0xe61e, fontFamily: _family),
  );

  /// `fileAudio`
  static const audioFile = AppIconData(
    IconData(0xea21, fontFamily: _family),
    IconData(0xea20, fontFamily: _family),
  );

  /// `clockCounterClockwise`
  static const history = AppIconData(
    IconData(0xe1a1, fontFamily: _family),
    IconData(0xe1a0, fontFamily: _family),
  );

  /// `trash`
  static const clear = AppIconData(
    IconData(0xe4a7, fontFamily: _family),
    IconData(0xe4a6, fontFamily: _family),
  );

  /// `x`
  static const remove = AppIconData(
    IconData(0xe4f7, fontFamily: _family),
    IconData(0xe4f6, fontFamily: _family),
  );

  /// `warningCircle`
  static const missing = AppIconData(
    IconData(0xe4e3, fontFamily: _family),
    IconData(0xe4e2, fontFamily: _family),
  );

  /// `play`
  static const play = AppIconData(
    IconData(0xe3d1, fontFamily: _family),
    IconData(0xe3d0, fontFamily: _family),
  );

  /// `pause`
  static const pause = AppIconData(
    IconData(0xe39f, fontFamily: _family),
    IconData(0xe39e, fontFamily: _family),
  );

  /// `stop`
  static const stop = AppIconData(
    IconData(0xe46d, fontFamily: _family),
    IconData(0xe46c, fontFamily: _family),
  );

  /// `skipBack`
  static const skipBack = AppIconData(
    IconData(0xe5a5, fontFamily: _family),
    IconData(0xe5a4, fontFamily: _family),
  );

  /// `speakerHigh`
  static const speakerHigh = AppIconData(
    IconData(0xe44b, fontFamily: _family),
    IconData(0xe44a, fontFamily: _family),
  );

  /// `speakerLow`
  static const speakerLow = AppIconData(
    IconData(0xe44d, fontFamily: _family),
    IconData(0xe44c, fontFamily: _family),
  );

  /// `speakerSlash`
  static const speakerMute = AppIconData(
    IconData(0xe45b, fontFamily: _family),
    IconData(0xe45a, fontFamily: _family),
  );

  /// `magnifyingGlassPlus`
  static const zoomIn = AppIconData(
    IconData(0xe311, fontFamily: _family),
    IconData(0xe310, fontFamily: _family),
  );

  /// `magnifyingGlassMinus`
  static const zoomOut = AppIconData(
    IconData(0xe30f, fontFamily: _family),
    IconData(0xe30e, fontFamily: _family),
  );

  /// `arrowsInLineHorizontal`
  static const zoomFit = AppIconData(
    IconData(0xe531, fontFamily: _family),
    IconData(0xe530, fontFamily: _family),
  );

  /// `crosshairSimple`
  static const follow = AppIconData(
    IconData(0xe1d9, fontFamily: _family),
    IconData(0xe1d8, fontFamily: _family),
  );

  /// `equalizer`
  static const spectrogram = AppIconData(
    IconData(0xebbd, fontFamily: _family),
    IconData(0xebbc, fontFamily: _family),
  );

  /// `repeat`
  static const loop = AppIconData(
    IconData(0xe3f9, fontFamily: _family),
    IconData(0xe3f6, fontFamily: _family),
  );

  /// `ear`
  static const selectNoise = AppIconData(
    IconData(0xe70d, fontFamily: _family),
    IconData(0xe70c, fontFamily: _family),
  );

  /// `magnet`
  static const snapZero = AppIconData(
    IconData(0xe681, fontFamily: _family),
    IconData(0xe680, fontFamily: _family),
  );

  /// `export`
  static const export = AppIconData(
    IconData(0xeaf1, fontFamily: _family),
    IconData(0xeaf0, fontFamily: _family),
  );

  /// `downloadSimple`
  static const archiveImport = AppIconData(
    IconData(0xe20d, fontFamily: _family),
    IconData(0xe20c, fontFamily: _family),
  );

  /// `caretLeft`
  static const chevronLeft = AppIconData(
    IconData(0xe139, fontFamily: _family),
    IconData(0xe138, fontFamily: _family),
  );

  /// `caretRight`
  static const chevronRight = AppIconData(
    IconData(0xe13b, fontFamily: _family),
    IconData(0xe13a, fontFamily: _family),
  );

  /// `caretDown`
  static const chevronDown = AppIconData(
    IconData(0xe137, fontFamily: _family),
    IconData(0xe136, fontFamily: _family),
  );

  /// `sparkle`
  static const presets = AppIconData(
    IconData(0xe6a3, fontFamily: _family),
    IconData(0xe6a2, fontFamily: _family),
  );

  /// `slidersHorizontal`
  static const filters = AppIconData(
    IconData(0xe435, fontFamily: _family),
    IconData(0xe434, fontFamily: _family),
  );

  /// `memory`
  static const memory = AppIconData(
    IconData(0xe9c5, fontFamily: _family),
    IconData(0xe9c4, fontFamily: _family),
  );

  /// `plus`
  static const add = AppIconData(
    IconData(0xe3d5, fontFamily: _family),
    IconData(0xe3d4, fontFamily: _family),
  );

  /// `fileAudio`
  static const original = AppIconData(
    IconData(0xea21, fontFamily: _family),
    IconData(0xea20, fontFamily: _family),
  );

  /// `pencilSimple`
  static const edited = AppIconData(
    IconData(0xe3b5, fontFamily: _family),
    IconData(0xe3b4, fontFamily: _family),
  );

  /// `headphones`
  static const listen = AppIconData(
    IconData(0xe2a7, fontFamily: _family),
    IconData(0xe2a6, fontFamily: _family),
  );

  /// `magicWand`
  static const effects = AppIconData(
    IconData(0xe6b7, fontFamily: _family),
    IconData(0xe6b6, fontFamily: _family),
  );

  /// `record`
  static const record = AppIconData(
    IconData(0xe3f3, fontFamily: _family),
    IconData(0xe3ee, fontFamily: _family),
  );

  /// `microphone`
  static const microphone = AppIconData(
    IconData(0xe327, fontFamily: _family),
    IconData(0xe326, fontFamily: _family),
  );

  /// `house`
  static const home = AppIconData(
    IconData(0xe2c3, fontFamily: _family),
    IconData(0xe2c2, fontFamily: _family),
  );

  /// `scissors`
  static const editCut = AppIconData(
    IconData(0xeae1, fontFamily: _family),
    IconData(0xeae0, fontFamily: _family),
  );

  /// `crop`
  static const editKeep = AppIconData(
    IconData(0xe1d5, fontFamily: _family),
    IconData(0xe1d4, fontFamily: _family),
  );

  /// `speakerSimpleSlash`
  static const editSilence = AppIconData(
    IconData(0xe457, fontFamily: _family),
    IconData(0xe456, fontFamily: _family),
  );

  /// `arrowsOutLineHorizontal`
  static const editInsertSilence = AppIconData(
    IconData(0xe535, fontFamily: _family),
    IconData(0xe534, fontFamily: _family),
  );

  /// `arrowsInSimple`
  static const editTrimSilence = AppIconData(
    IconData(0xe09f, fontFamily: _family),
    IconData(0xe09e, fontFamily: _family),
  );

  /// `timer`
  static const editShortenSilence = AppIconData(
    IconData(0xe493, fontFamily: _family),
    IconData(0xe492, fontFamily: _family),
  );

  /// `gauge`
  static const loudness = AppIconData(
    IconData(0xe629, fontFamily: _family),
    IconData(0xe628, fontFamily: _family),
  );

  /// `warningOctagon`
  static const clip = AppIconData(
    IconData(0xe4e5, fontFamily: _family),
    IconData(0xe4e4, fontFamily: _family),
  );

  /// `stack`
  static const batch = AppIconData(
    IconData(0xe467, fontFamily: _family),
    IconData(0xe466, fontFamily: _family),
  );

  /// `circleDashed`
  static const waiting = AppIconData(
    IconData(0xe603, fontFamily: _family),
    IconData(0xe602, fontFamily: _family),
  );

  /// `chartLine`
  static const spectrum = AppIconData(
    IconData(0xe155, fontFamily: _family),
    IconData(0xe154, fontFamily: _family),
  );

  /// `gauge`
  static const speed = AppIconData(
    IconData(0xe629, fontFamily: _family),
    IconData(0xe628, fontFamily: _family),
  );

  /// `rows`
  static const channels = AppIconData(
    IconData(0xe5a3, fontFamily: _family),
    IconData(0xe5a2, fontFamily: _family),
  );
}

/// Duotone 아이콘 하나. 크기와 색은 `Icon`처럼 주변 테마를 따른다.
class AppIcon extends StatelessWidget {
  const AppIcon(this.icon, {super.key, this.size, this.color, this.semanticLabel});

  static const secondaryOpacity = 0.2;

  final AppIconData icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Opacity(opacity: secondaryOpacity, child: Icon(icon.secondary, size: size, color: color)),
        Icon(icon.primary, size: size, color: color, semanticLabel: semanticLabel),
      ],
    );
  }
}
