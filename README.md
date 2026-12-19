# MOA (모아)

MOA는 ‘모아’라는 뜻을 담은 개인 가계부입니다. 수입과 지출을 직접 기록하고, 어디서 돈이 들어오고 어디에 쓰였는지와 매달 얼마나 남았는지를 그래프로 확인할 수 있습니다.

PC와 휴대폰에 설치하는 Flutter 앱으로 개발합니다. 거래는 각 기기의 CSV에 저장하고, 기기 간에는 CSV 내보내기와 가져오기로 옮깁니다.

## 프로젝트 문서

- [제품 요구사항 문서](docs/PRD.md)
- [기술 설계 초안](docs/TECHNICAL_DESIGN.md)

## 첫 구현 실행

Flutter SDK와 macOS 개발용 Xcode를 설정한 뒤 프로젝트 루트에서 실행합니다.

```sh
flutter pub get
flutter run -d macos
```

첫 실행 시 앱 데이터 폴더에 빈 `moa.csv`를 만들고, 앱에서 입력한 거래를 같은 파일에 저장합니다.

```sh
flutter analyze
flutter test
```
