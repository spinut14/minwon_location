#!/usr/bin/env python3
"""무인민원발급기 표준데이터 CSV를 앱용 JSON으로 정제한다.

사용법: python3 tool/build_data.py 위치.csv [--certificates 발급제증명.csv] [--out 출력.json]

발급제증명 파일은 (개방자치단체코드, 발급기번호)로 위치 데이터와 연결한다.

좌표가 없거나 한국 범위를 벗어난 행은 앱 데이터에서 빼고
현재 폴더의 <출력 이름>.no_coords.csv에 모아 둔다. (지오코딩 대상)
"""

import argparse
import csv
import hashlib
import io
import json
import re
from collections import Counter, defaultdict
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
    "regionCode": ["개방자치단체코드"],
    "machineNumber": ["발급기번호"],
    "category": ["시설구분", "설치장소구분", "설치장소유형"],
}

# 원본에 있는 오타
CERTIFICATE_TYPOS = {"유di족": "유족"}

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


def load_certificates(path):
    """(서류 목록, {(자치단체코드, 발급기번호): 서류 번호 목록})"""
    headers, rows = read_rows(path)
    needed = ["개방자치단체코드", "발급기번호", "초기메뉴번호", "초기메뉴명", "민원사무분류명"]
    if missing := [h for h in needed if h not in headers]:
        raise SystemExit(f"발급제증명 파일에 컬럼이 없습니다: {missing}\n원본 컬럼: {headers}")
    names, menus = defaultdict(set), defaultdict(Counter)
    for row in rows:
        region, number, menu_number, menu, name = (row[h].strip() for h in needed)
        for typo, fixed in CERTIFICATE_TYPOS.items():
            name = name.replace(typo, fixed)
        if name:
            names[region, number].add(name)
            menus[name][menu_number, menu] += 1
    # 같은 서류가 여러 메뉴에 있으면 가장 많이 쓰인 메뉴를 따른다.
    top = {name: counts.most_common(1)[0][0] for name, counts in menus.items()}
    ordered = sorted(top, key=lambda name: (top[name], name))
    index = {name: i for i, name in enumerate(ordered)}
    documents = [{"name": name, "category": top[name][1]} for name in ordered]
    return documents, {k: sorted(index[n] for n in v) for k, v in names.items()}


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
    kiosks, keys, no_coords, seen = [], [], [], set()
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
        key = (get("regionCode"), get("machineNumber"))
        # 한 장소에 여러 대가 있을 수 있어 발급기번호가 있으면 그것으로 구분한다.
        identity = "|".join(
            key if all(key) else [name, address, get("locationDetail"), *map(str, coordinate)]
        )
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
        }
        keys.append(key)
        kiosks.append({k: v for k, v in kiosk.items() if v or v == 0})
    return kiosks, keys, no_coords


def attach_certificates(kiosks, keys, certificates):
    """발급기에 서류 묶음 번호를 붙이고 (묶음 목록, 연결된 수)를 돌려준다.

    서류 구성이 같은 발급기가 많아 묶음을 공유해 파일 크기를 줄인다.
    """
    sets, matched = {}, 0
    for kiosk, key in zip(kiosks, keys, strict=True):
        if numbers := certificates.get(key):
            kiosk["documentSet"] = sets.setdefault(tuple(numbers), len(sets))
            matched += 1
    return [list(s) for s in sets], matched


def main():
    parser = argparse.ArgumentParser(description="무인민원발급기 CSV를 앱용 JSON으로 정제")
    parser.add_argument("locations", help="위치 데이터 CSV")
    parser.add_argument("--certificates", help="발급제증명 CSV")
    parser.add_argument("--out", type=Path, default=Path("assets/data/kiosks.json"))
    args = parser.parse_args()

    headers, rows = read_rows(args.locations)
    kiosks, keys, no_coords = convert(headers, rows)
    if not kiosks:
        raise SystemExit("변환된 행이 없어 파일을 쓰지 않았습니다.")
    result = {"documents": [], "documentSets": [], "kiosks": kiosks}
    if args.certificates:
        if not any(all(key) for key in keys):
            raise SystemExit(
                "위치 데이터에 개방자치단체코드와 발급기번호가 없어 "
                f"발급제증명과 연결할 수 없습니다.\n원본 컬럼: {headers}"
            )
        documents, certificates = load_certificates(args.certificates)
        sets, matched = attach_certificates(kiosks, keys, certificates)
        result |= {"documents": documents, "documentSets": sets}
        print(f"발급 서류 연결 {matched}/{len(kiosks)}건")

    args.out.write_text(
        json.dumps(result, ensure_ascii=False, separators=(",", ":")), encoding="utf-8"
    )
    if no_coords:
        # 앱에 포함되지 않도록 현재 폴더에 쓴다.
        with open(f"{args.out.stem}.no_coords.csv", "w", encoding="utf-8-sig", newline="") as f:
            writer = csv.DictWriter(f, headers, extrasaction="ignore")
            writer.writeheader()
            writer.writerows(no_coords)
    print(f"원본 {len(rows)}행 → {len(kiosks)}건, 좌표 없음 {len(no_coords)}건")
    print(f"평일 시간 있음 {sum('weekday' in k for k in kiosks)}건, "
          f"주말 시간 있음 {sum('weekend' in k for k in kiosks)}건")


if __name__ == "__main__":
    main()
