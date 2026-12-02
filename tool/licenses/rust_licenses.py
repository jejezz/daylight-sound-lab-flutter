#!/usr/bin/env python3
"""Rust 엔진이 링크하는 크레이트의 라이선스를 앱의 오픈소스 라이선스 화면용으로 모은다 (licensing.md §2–3).

앱 저장소 루트에서, Rust 의존성을 바꾼 뒤마다:

    cargo install cargo-about --locked --features cli     # PC마다 한 번
    python3 tool/licenses/rust_licenses.py

읽는 것:   rust/about.toml (받아들이는 라이선스, 대상 플랫폼)
만드는 것: assets/licenses/rust-crates.json
           [{"packages": ["cpal", ...], "license": "Apache-2.0", "text": "<원문>\n\nSource: ..."}, ...]
           같은 원문을 쓰는 크레이트를 한 항목으로 묶는다. lib/about/rust_licenses.dart가 항목마다
           LicenseEntry 하나로 등록해 라이선스 화면에 크레이트 이름별로 보인다.
           MPL-2.0(symphonia)은 소스를 어디서 받는지 알려야 하므로 모든 항목에 크레이트 저장소를 적는다.
라이선스 원문은 크레이트에 들어 있는 파일을 그대로 쓴다. 직접 쓰지 않는다 (licensing.md §3).
"""
import json
import subprocess
import sys
from pathlib import Path

RUST = Path('rust')
OUT = Path('assets/licenses/rust-crates.json')
OWN_CRATE = 'sound_lab_engine'


def main() -> int:
    raw = subprocess.run(
        ['cargo', 'about', 'generate', '--format', 'json', '-c', 'about.toml'],
        cwd=RUST, check=True, capture_output=True, text=True, encoding='utf-8',
    ).stdout
    data = json.loads(raw)

    entries = []
    covered = set()
    for group in data['licenses']:
        crates = {}
        for use in group['used_by']:
            c = use['crate']
            if c['name'] == OWN_CRATE:
                continue
            crates[(c['name'], c['version'])] = c.get('repository') or c.get('homepage') or ''
        if not crates:
            continue
        covered.update(crates)
        sources = '\n'.join(
            f'  {name} {version}' + (f' - {repo}' if repo else '')
            for (name, version), repo in sorted(crates.items())
        )
        entries.append({
            'packages': sorted({name for name, _ in crates}),
            'license': group['id'],
            'text': group['text'].strip() + f'\n\nSource code:\n{sources}',
        })

    every = {(c['package']['name'], c['package']['version']) for c in data['crates']
             if c['package']['name'] != OWN_CRATE}
    missing = sorted(every - covered)
    if missing:
        print('no license text found for:', ', '.join(f'{n} {v}' for n, v in missing), file=sys.stderr)
        return 1

    entries.sort(key=lambda e: (e['packages'][0], e['license']))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(entries, ensure_ascii=False, indent=1) + '\n', encoding='utf-8', newline='\n')
    print(f'wrote {OUT}: {len(covered)} crates in {len(entries)} license texts')
    return 0


if __name__ == '__main__':
    sys.exit(main())
