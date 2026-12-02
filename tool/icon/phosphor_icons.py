#!/usr/bin/env python3
"""Phosphor Duotone 아이콘을 Flutter 앱에 넣는다 (conventions/icons.md).

phosphor_flutter 패키지는 IconData(final class)를 상속해서 지금 Flutter에서 컴파일되지 않는다.
그래서 pubspec 의존성으로 넣지 않고, pub 캐시에 받은 패키지에서 Duotone 글꼴과 라이선스, 글자 번호만 가져온다.

앱 저장소 루트에서:

    dart pub cache add phosphor_flutter --version 2.1.0     # PC마다 한 번
    python3 tool/icon/phosphor_icons.py

읽는 것:   tool/icon/phosphor.json  {"앱에서 부르는 이름": "Phosphor 이름", ...}
           Phosphor 이름은 패키지의 camelCase 이름이다 (pencil-simple -> pencilSimple).
만드는 것: assets/fonts/phosphor_duotone.ttf, assets/licenses/phosphor.txt, lib/theme/app_icons.dart
아이콘을 더할 때는 json에 한 줄을 더하고 다시 실행한다. app_icons.dart는 손으로 고치지 않는다.
"""
import json
import os
import re
import shutil
import sys
from pathlib import Path

VERSION = '2.1.0'
CONFIG = Path('tool/icon/phosphor.json')
FONT = Path('assets/fonts/phosphor_duotone.ttf')
LICENSE = Path('assets/licenses/phosphor.txt')
DART = Path('lib/theme/app_icons.dart')

HEADER = """// 생성한 파일 — 고치지 말고 tool/icon/phosphor.json을 고친 뒤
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

"""

FOOTER = """}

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
"""


def package_dir() -> Path:
    roots = []
    if os.environ.get('PUB_CACHE'):
        roots.append(Path(os.environ['PUB_CACHE']))
    if os.name == 'nt' and os.environ.get('LOCALAPPDATA'):
        roots.append(Path(os.environ['LOCALAPPDATA']) / 'Pub' / 'Cache')
    roots.append(Path.home() / '.pub-cache')
    for root in roots:
        found = root / 'hosted' / 'pub.dev' / f'phosphor_flutter-{VERSION}'
        if found.is_dir():
            return found
    sys.exit(f'phosphor_flutter {VERSION}가 pub 캐시에 없습니다. 먼저 실행하세요:\n'
             f'    dart pub cache add phosphor_flutter --version {VERSION}')


def main() -> None:
    if not Path('pubspec.yaml').is_file():
        sys.exit('앱 저장소 루트(pubspec.yaml이 있는 곳)에서 실행하세요.')
    if not CONFIG.is_file():
        sys.exit(f'{CONFIG}가 없습니다. {{"settings": "gear"}} 같은 형태로 만드세요.')
    icons = json.loads(CONFIG.read_text(encoding='utf-8'))
    package = package_dir()
    source = (package / 'lib/src/phosphor_icons_duotone.dart').read_text(encoding='utf-8')

    blocks, missing = [], []
    for name, phosphor in icons.items():
        found = re.search(
            r'static const %s = PhosphorDuotoneIconData\(\s*(0x[0-9a-f]+),\s*PhosphorIconData\((0x[0-9a-f]+),'
            % re.escape(phosphor), source)
        if not found:
            missing.append(phosphor)
            continue
        blocks.append(f'  /// `{phosphor}`\n'
                      f'  static const {name} = AppIconData(\n'
                      f'    IconData({found.group(1)}, fontFamily: _family),\n'
                      f'    IconData({found.group(2)}, fontFamily: _family),\n'
                      f'  );\n')
    if missing:
        sys.exit('Phosphor에 없는 이름: ' + ', '.join(missing))

    for target in (FONT, LICENSE, DART):
        target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(package / 'lib/fonts/Phosphor-Duotone.ttf', FONT)
    shutil.copyfile(package / 'LICENSE', LICENSE)
    DART.write_text(HEADER + '\n'.join(blocks) + FOOTER, encoding='utf-8', newline='\n')

    print(f'아이콘 {len(blocks)}개: {DART}')
    pubspec = Path('pubspec.yaml').read_text(encoding='utf-8')
    if FONT.as_posix() not in pubspec:
        print('\npubspec.yaml의 flutter.fonts에 더하세요:\n'
              '    - family: PhosphorDuotone\n'
              '      fonts:\n'
              f'        - {{ asset: {FONT.as_posix()} }}')
    registry = Path('lib/about/extra_licenses.dart')
    if registry.is_file() and LICENSE.as_posix() not in registry.read_text(encoding='utf-8'):
        print(f"\n{registry}의 _entries에 더하고 pubspec flutter.assets에 assets/licenses/가 있는지 확인하세요:\n"
              f"  (['Phosphor Icons'], '{LICENSE.as_posix()}'),")


if __name__ == '__main__':
    main()
