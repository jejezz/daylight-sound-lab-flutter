# 사용 설명서 만들기

원본은 `docs/manual/manual.ko.html`, 배포용은 `docs/manual/DaylightSoundLab-UserGuide-ko.pdf`다.

```powershell
python tool/manual/build_pdf.py
```

설치된 Chrome 또는 Edge의 헤드리스 인쇄로 A4 PDF를 만든다(`CHROME` 환경 변수로 실행 파일을 지정할 수 있다).
틀과 CSS는 daylight-broom의 설명서와 같다.

## 화면 그림

파형·스펙트로그램은 실제 소리여야 뜻이 있으므로, 그림은 위젯 테스트가 아니라 **Release 앱을 띄워 창만 찍는다**
(PrintWindow — 화면 전체를 찍지 않는다).

1. 견본 소리를 만든다. 합성음이라 저작권·개인정보 걱정이 없고 시드가 고정이라 늘 같다.
   ```powershell
   python tool/manual/make_samples.py "C:\Users\Public\Documents\Sound Lab Manual"
   ```
   `interview.wav`(말소리 + 50 Hz 험), `lecture.wav`(팬 소음 + 30 Hz 울림, 띄엄띄엄한 말),
   `uneven.wav`(크기가 들쭉날쭉, 클립, 치찰음, DC 치우침).
2. 앱 데이터 폴더(`%APPDATA%\Jongyun Ahn\Daylight Sound Lab`)를 통째로 백업하고, `edits/`를 비우고
   `shared_preferences.json`을 한국어·라이트 테마·창 1280×800·기록에 견본 세 파일로 바꾼다.
3. `build\windows\x64\runner\Release`를 작업 폴더로 앱을 띄운다(그래야 그 폴더의 엔진 DLL을 읽는다).
4. 찍은 뒤 앱을 닫고 백업한 폴더로 되돌린다.

전체 화면 그림은 1280×800 창 그대로, 독·메뉴·카드는 잘라서 쓴다. 100 KB 넘는 그림은 JPEG(품질 90)로 둔다.
그림 위의 분홍 번호는 HTML의 `<span class="m" style="left:…%;top:…%">`로 얹는다.

찍을 때는 사용자가 띄운 Debug 앱은 건드리지 않고, 띄운 Release 앱의 PID만 끈다.
macOS에는 Chrome이 없으면 `CHROME` 대신 Whale도 찾는다(`build_pdf.py`의 후보 목록).
