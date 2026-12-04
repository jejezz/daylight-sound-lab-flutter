# 사용 설명서 — 이어서 할 일 (2026-12-04 저녁)

브랜치 `docs/manual`. 본문은 1–18장 모두 썼다(PDF 55쪽, `python3 tool/manual/build_pdf.py`).

## 된 것
- 필터 카드 17개(16가지 + 셸프 한 카드, 이펙트 3개)를 표 순서대로. 곡선 SVG 9개(`make_curves.py`)를 카드 안 `figure.curve`로 넣었다.
- 11–18장: 프리셋(기본 9개 표), 변경 기록과 보관함, 구간 편집과 무음 정리, 녹음, 여러 파일 처리, 내보내기, 따라 해 보기 4개, FAQ + 용어 풀이.
- 목차의 `later`·`.draft` 없앰. `build_pdf.py`가 Python 3.9·Whale(macOS)에서도 돈다.

## 남은 것
1. 그림 더 찍기 — **Windows에서** (README 순서: 앱 데이터 백업 → Release 앱 → 되돌리기). 11–18장은 지금 그림이 거의 없다:
   구간 편집 메뉴, 무음 정리 창 + 자를 곳 미리보기(붉은 빗금), 녹음 화면, 여러 파일 처리 화면, 내보내기 창, 설정의 변경 보관함 구역,
   프리셋 저장 창. 전후 그림: 디에서(uneven, 로그 스펙트로그램), 게이트(lecture, 노이즈 억제 + 게이트, 파형).
   넣을 자리: 각 장의 첫 표 앞(`figure.dlg` 또는 `figure.w82`), 디에서·게이트 카드는 `.ba` 블록을 표 뒤에.
2. 그림을 넣은 뒤 PDF 다시 만들고 쪽 검토(빈 쪽: 10장 끝 페이드 카드, 9장 끝 팁이 넘어가 있다).
3. 이 파일 지우고 커밋 → main으로 PR. README에 설명서 링크(선택).

## 쓰다가 나온 것 (docs/TODO.md에 적음)
- 험 [자동으로 찾기]가 50.00 Hz 험을 50.1 Hz로 찾는다(`hum.rs` ② 단계 치우침).
- `historyHint`·`historyBlockedCount` 문구가 예전 동작("뒤가 지워져요")을 말한다. 설명서는 지금 동작(새 칸은 맨 뒤, 앞 칸은 남음)으로 썼다.

## 주의
- 사용자의 Debug 앱은 건드리지 않는다. 띄운 PID만 끈다. 창만 찍는다(PrintWindow).
- Release exe는 작업 폴더를 `build\windows\x64\runner\Release`로 띄운다.
- 견본 소리는 `python tool/manual/make_samples.py <폴더>`로 다시 만든다.
