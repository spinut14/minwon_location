# 무인민원발급기 찾기

전국 무인민원발급기 위치를 조회하는 Flutter 앱 (iOS 우선, 이후 Android).

## 실행

1. `env.example.json`을 `env.json`으로 복사하고 지도 SDK 키를 넣는다. `env.json`은 커밋하지 않는다.
2. `flutter pub get`
3. `flutter run --dart-define-from-file=env.json`

## 확인

`flutter analyze`, `flutter test`, `python3 tool/build_data_test.py`

## 데이터 갱신

[전국무인민원발급정보표준데이터](https://www.data.go.kr/data/15012893/standard.do) CSV를 받아 정제한다.

`python3 tool/build_data.py 위치.csv --coordinates entrc_seoul.txt --certificates 발급제증명.csv`

좌표는 행정안전부 [위치정보 요약DB](https://www.data.go.kr/data/15050410/fileData.do)(출처 표시 조건)에서 가져온다.

## 폴더

- `lib/models`: 발급기와 운영 시간
- `lib/services`: 운영 여부, 거리 계산
- `lib/screens`, `lib/widgets`: 화면
- `lib/theme`: 색과 글꼴
