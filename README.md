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

`python3 tool/build_data.py 위치.csv --areas tool/seoul_areas.csv --certificates 발급제증명.csv`

## 좌표

위치 데이터에 좌표가 없어, 앱이 실행 중에 [국토교통부 지오코더](https://www.data.go.kr/data/15101106/openapi.do)로 주소를 조회한다. 이용 조건상 결과를 저장할 수 없어 앱이 켜져 있는 동안 메모리에만 둔다. 하루 40,000건 한도를 아끼려고 가까운 30곳씩 조회한다.

어느 발급기부터 조회할지는 `tool/seoul_areas.csv`의 동 중심(대략값)으로 정한다. 이 값은 Overture Maps Places(2026-12-16.0, CDLA-Permissive-2.0 및 Apache-2.0)에서 계산했다.

## iOS 빌드 (Codemagic)

`codemagic.yaml`의 `ios-check`가 분석, 테스트, 서명 없는 iOS 빌드를 실행한다. Codemagic의 환경 변수 그룹 `naver_map`에 `NAVER_MAP_CLIENT_ID`를, `vworld`에 `VWORLD_API_KEY`를 Secret으로 넣어야 한다. 브이월드 인증키에 서비스 URL을 등록했다면 `vworld`에 `VWORLD_DOMAIN`도 같은 값으로 넣는다. 결과물 ipa는 서명이 없어 그대로는 아이폰에 설치되지 않는다.
