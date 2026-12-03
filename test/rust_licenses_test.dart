import 'dart:convert';
import 'dart:io';

import 'package:daylight_sound_lab/about/rust_licenses.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final entries = parseRustLicenses(File(rustLicensesAsset).readAsStringSync());

  String textOf(String crate) {
    final e = entries.firstWhere((e) => e.packages.contains(crate), orElse: () => fail('$crate has no license entry'));
    return e.paragraphs.map((p) => p.text).join('\n');
  }

  test('every direct dependency of the engine is listed', () {
    final toml = File('rust/Cargo.toml').readAsStringSync();
    final deps = RegExp(r'^\[dependencies\]\r?\n((?:[^\[\r\n].*\r?\n?)+)', multiLine: true).firstMatch(toml)!.group(1)!;
    final names = [for (final m in RegExp(r'^([a-z0-9_-]+)\s*=', multiLine: true).allMatches(deps)) m.group(1)!];
    expect(names, containsAll(['symphonia', 'cpal', 'rubato', 'rtrb', 'flutter_rust_bridge']));
    for (final n in names) {
      textOf(n);
    }
  });

  test('MPL-2.0 (symphonia) carries the full text and where the source is', () {
    final t = textOf('symphonia');
    expect(t, contains('Mozilla Public License Version 2.0'));
    expect(t, contains('https://github.com/pdeljanov/Symphonia'));
    expect(textOf('symphonia-bundle-flac'), t, reason: 'all symphonia crates share one entry');
  });

  test('the engine itself is not listed, and nothing is GPL', () {
    expect(entries.expand((e) => e.packages), isNot(contains('sound_lab_engine')));
    // 본문으로는 가릴 수 없다 (MPL-2.0 원문도 GPL을 언급한다). cargo-about이 정한 라이선스 ID로 본다.
    final ids = [for (final item in jsonDecode(File(rustLicensesAsset).readAsStringSync()) as List) item['license'] as String];
    expect(ids.where((id) => id.contains('GPL')), isEmpty);
  });

  test('registered entries reach the license registry', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerRustLicenses(bundle: _DiskBundle());
    final all = await LicenseRegistry.licenses.toList();
    expect(all.expand((e) => e.packages), containsAll(['cpal', 'symphonia', 'rubato']));
  });
}

/// 파일에서 바로 읽는다 (rootBundle의 큰 문자열 compute()를 피한다).
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());

  @override
  Future<String> loadString(String key, {bool cache = true}) async => File(key).readAsStringSync();
}
