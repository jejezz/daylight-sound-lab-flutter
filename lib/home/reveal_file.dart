import 'dart:io';

import 'package:path/path.dart' as p;

/// 운영체제 파일 관리자에서 [path]를 보인다: 파일이 있으면 그 파일을 고른 채로, 없으면 들어 있던 폴더를 연다.
/// 폴더도 없으면 false.
Future<bool> revealInFileManager(String path) async {
  final file = File(path);
  final dir = Directory(p.dirname(path));
  final exists = file.existsSync();
  if (!exists && !dir.existsSync()) return false;
  if (Platform.isWindows) {
    // explorer는 성공해도 1을 돌려주므로 결과 코드는 보지 않는다.
    await Process.start('explorer.exe', exists ? ['/select,', p.normalize(path)] : [p.normalize(dir.path)]);
  } else if (Platform.isMacOS) {
    await Process.start('open', exists ? ['-R', path] : [dir.path]);
  } else {
    // 리눅스 파일 관리자마다 "골라 보이기"가 달라 폴더만 연다.
    await Process.start('xdg-open', [dir.path]);
  }
  return true;
}
