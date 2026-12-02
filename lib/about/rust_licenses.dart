// Rust 엔진(rust/)이 링크하는 크레이트의 라이선스를 오픈소스 라이선스 화면에 더한다 (licensing.md §2–3).
// 원문은 tool/licenses/rust_licenses.py가 cargo-about으로 모아 assets/licenses/rust-crates.json에 둔다.
// 같은 원문을 쓰는 크레이트는 한 항목이고, 화면에는 크레이트 이름마다 보인다.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const rustLicensesAsset = 'assets/licenses/rust-crates.json';

/// [registerExtraLicenses]처럼 `runApp` 전에 한 번 부른다.
void registerRustLicenses({AssetBundle? bundle}) {
  LicenseRegistry.addLicense(() async* {
    final raw = await (bundle ?? rootBundle).loadString(rustLicensesAsset);
    yield* Stream.fromIterable(parseRustLicenses(raw));
  });
}

List<LicenseEntry> parseRustLicenses(String raw) => [
      for (final item in jsonDecode(raw) as List)
        LicenseEntryWithLineBreaks(
          [for (final p in (item as Map)['packages'] as List) p as String],
          item['text'] as String,
        ),
    ];
