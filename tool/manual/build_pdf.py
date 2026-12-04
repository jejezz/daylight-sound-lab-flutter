#!/usr/bin/env python3
"""사용 설명서 HTML 을 PDF 로 만든다 (설치된 Chrome 또는 Edge 의 헤드리스 인쇄).

    python3 tool/manual/build_pdf.py

결과: docs/manual/DaylightSoundLab-UserGuide-ko.pdf
화면 그림은 실제 앱에서 찍는다 — tool/manual/README.md 참고.
"""
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "docs/manual/manual.ko.html"
OUTPUT = ROOT / "docs/manual/DaylightSoundLab-UserGuide-ko.pdf"

CANDIDATES = [
    os.environ.get("CHROME", ""),
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
    "/Applications/Whale.app/Contents/MacOS/Whale",
    shutil.which("google-chrome") or "",
    shutil.which("chromium") or "",
]


def main() -> int:
    browser = next((c for c in CANDIDATES if c and Path(c).is_file()), None)
    if browser is None:
        print("Chrome 또는 Edge 를 찾지 못했습니다. CHROME 환경 변수에 실행 파일 경로를 넣으세요.", file=sys.stderr)
        return 1
    if OUTPUT.exists():
        OUTPUT.unlink()  # 인쇄가 실패해도 옛 PDF 를 새 것으로 착각하지 않게
    # 쓰던 브라우저와 프로필을 섞지 않는다.
    # Python 3.9에도 돌게 TemporaryDirectory(ignore_cleanup_errors=…) 대신 직접 지운다.
    profile = tempfile.mkdtemp()
    try:
        subprocess.run(
            [
                browser,
                "--headless=new",
                "--disable-gpu",
                f"--user-data-dir={profile}",
                "--no-pdf-header-footer",
                "--generate-pdf-document-outline",
                "--allow-file-access-from-files",
                "--virtual-time-budget=10000",
                f"--print-to-pdf={OUTPUT}",
                SOURCE.as_uri(),
            ],
            check=True,
            timeout=180,
        )
    finally:
        shutil.rmtree(profile, ignore_errors=True)
    if not OUTPUT.is_file():
        print("PDF 가 만들어지지 않았습니다.", file=sys.stderr)
        return 1
    print(f"{OUTPUT.relative_to(ROOT)} ({OUTPUT.stat().st_size / 1e6:.1f} MB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
