#!/usr/bin/env python3
"""무인민원발급기 표준데이터 CSV를 앱용 JSON으로 정제한다.

사용법: python3 tool/build_data.py 원본.csv [assets/data/kiosks.json]

좌표가 없거나 한국 범위를 벗어난 행은 앱 데이터에서 빼고
현재 폴더의 <출력 이름>.no_coords.csv에 모아 둔다. (지오코딩 대상)
"""

import csv
import hashlib
import io
import json
import re
import sys
from pathlib import Path

# 앱 필드 → 원본 컬럼 이름 후보. 공백과 괄호 안 내용은 무시하고 비교한다.
COLUMNS = {
    "name": ["설치장소", "설치장소명", "무인민원발급기명", "발급기명"],
    "locationDetail": ["설치위치", "상세위치", "설치위치상세"],
    "roadAddress": ["소재지도로명주소", "도로명주소"],
    "lotAddress": ["소재지지번주소", "지번주소", "설치주소"],
    "lat": ["위도", "WGS84위도"],
    "lng": ["경도", "WGS84경도"],
    "weekdayOpen": ["평일운영시작시각", "평일운영시작시간"],
    "weekdayClose": ["평일운영종료시각", "평일운영종료시간"],
    "weekendOpen": ["주말운영시작시각", "휴일운영시작시각", "공휴일운영시작시각"],
    "weekendClose": ["주말운영종료시각", "휴일운영종료시각", "공휴일운영종료시각"],
    "weekday": ["평일운영시간", "운영시간"],
    "weekend": ["주말운영시간", "휴일운영시간", "공휴일운영시간"],
    "documents": ["발급가능민원", "발급가능서류", "발급민원종류", "발급가능민원종류"],
    "category": ["시설구분", "설치장소구분", "설치장소유형"],
}

CLOSED = re.compile(r"휴무|미운영|운영\s*안\s*함")
TIME = re.compile(r"(\d{1,2}):?(\d{2})(?::\d{2})?")


def read_rows(path):
    raw = Path(path).read_bytes()
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError:
        text = raw.decode("cp949")
    reader = csv.DictReader(io.StringIO(text, newline=""))
    return reader.fieldnames or [], list(reader)


def match_columns(headers):
    def key(name):
        return re.sub(r"\(.*?\)|\s", "", name or "")

    by_key = {key(h): h for h in headers}
    found = {
        field: next((by_key[n] for n in names if n in by_key), None)
        for field, names in COLUMNS.items()
    }
    missing = [f for f in ("name", "lat", "lng") if not found[f]]
    if not (found["roadAddress"] or found["lotAddress"]):
        missing.append("address")
    if missing:
        raise SystemExit(f"필수 컬럼을 찾지 못했습니다: {missing}\n원본 컬럼: {headers}")
    return found


def parse_time(text):
    match = TIME.fullmatch(text.strip())
    if not match:
        return None
    hour, minute = int(match[1]), int(match[2])
    if hour > 24 or minute > 59 or (hour == 24 and minute):
        return None
    return f"{hour:02}:{minute:02}"


def parse_hours(open_text, close_text, combined):
    """([시작, 종료] 또는 None, 휴무 여부)"""
    if CLOSED.search(f"{open_text} {close_text} {combined}"):
        return None, True
    if re.fullmatch(r"(연중무휴\s*)?24\s*시간?", combined.strip()):
        return ["00:00", "24:00"], False
    if not (open_text or close_text):
        parts = re.split(r"\s*[~\-–]\s*", combined.strip())
        if len(parts) != 2:
            return None, False
        open_text, close_text = parts
    start, end = parse_time(open_text), parse_time(close_text)
    if not start or not end or start == end:
        return None, False
    if start == "00:00" and end == "23:59":
        end = "24:00"
    return [start, end], False


def parse_coordinate(lat, lng):
    try:
        lat, lng = float(lat), float(lng)
    except ValueError:
        return None
    if 33 <= lat <= 39 and 124 <= lng <= 132:
        return round(lat, 6), round(lng, 6)
    return None


def convert(headers, rows):
    columns = match_columns(headers)
    kiosks, no_coords, seen = [], [], set()
    for row in rows:

        def get(field):
            return " ".join((row.get(columns[field]) or "").split())

        name = get("name")
        address = get("roadAddress") or get("lotAddress")
        if not name:
            continue
        coordinate = parse_coordinate(get("lat"), get("lng"))
        if not coordinate:
            no_coords.append(row)
            continue
        identity = "|".join([name, address, get("locationDetail"), *map(str, coordinate)])
        if identity in seen:
            continue
        seen.add(identity)

        weekday, _ = parse_hours(get("weekdayOpen"), get("weekdayClose"), get("weekday"))
        weekend, weekend_closed = parse_hours(
            get("weekendOpen"), get("weekendClose"), get("weekend")
        )
        kiosk = {
            "id": hashlib.sha1(identity.encode()).hexdigest()[:12],
            "name": name,
            "address": address,
            "lat": coordinate[0],
            "lng": coordinate[1],
            "locationDetail": get("locationDetail"),
            "category": get("category"),
            "weekday": weekday,
            "weekend": weekend,
            "weekendClosed": weekend_closed,
            "documents": [
                d.strip() for d in re.split(r"[+,;|]", get("documents")) if d.strip()
            ],
        }
        kiosks.append({k: v for k, v in kiosk.items() if v or v == 0})
    return kiosks, no_coords


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    out = Path(sys.argv[2] if len(sys.argv) == 3 else "assets/data/kiosks.json")
    headers, rows = read_rows(sys.argv[1])
    kiosks, no_coords = convert(headers, rows)
    if not kiosks:
        raise SystemExit("변환된 행이 없어 파일을 쓰지 않았습니다.")
    out.write_text(
        json.dumps(kiosks, ensure_ascii=False, separators=(",", ":")), encoding="utf-8"
    )
    if no_coords:
        # 앱에 포함되지 않도록 현재 폴더에 쓴다.
        with open(f"{out.stem}.no_coords.csv", "w", encoding="utf-8-sig", newline="") as f:
            writer = csv.DictWriter(f, headers, extrasaction="ignore")
            writer.writeheader()
            writer.writerows(no_coords)
    print(f"원본 {len(rows)}행 → {len(kiosks)}건, 좌표 없음 {len(no_coords)}건")
    print(f"평일 시간 있음 {sum('weekday' in k for k in kiosks)}건, "
          f"주말 시간 있음 {sum('weekend' in k for k in kiosks)}건")


if __name__ == "__main__":
    main()
