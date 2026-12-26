#!/usr/bin/env python3
"""무인민원발급기 표준데이터 CSV를 앱용 JSON으로 정제한다.

사용법: python3 tool/build_data.py 위치.csv [--coordinates 위치정보요약DB.txt]
         [--certificates 발급제증명.csv] [--out 출력.json]

발급제증명 파일은 (개방자치단체코드, 발급기번호)로 위치 데이터와 연결한다.
위치 데이터에 좌표가 없으면 도로명주소 위치정보 요약DB에서 도로코드와
건물번호가 같은 건물의 출입구 좌표를 가져온다.

좌표가 없거나 한국 범위를 벗어난 행은 앱 데이터에서 빼고
현재 폴더의 <출력 이름>.no_coords.csv에 모아 둔다. (지오코딩 대상)
"""

import argparse
import csv
import hashlib
import io
import json
import math
import re
from collections import Counter, defaultdict
from pathlib import Path

# 앱 필드 → 원본 컬럼 이름 후보. 공백과 괄호 안 내용은 무시하고 비교한다.
COLUMNS = {
    "name": ["설치장소", "설치장소명", "무인민원발급기명", "발급기명"],
    "locationDetail": ["설치위치", "상세위치", "설치위치상세", "설치장소상세위치"],
    "roadAddress": ["소재지도로명주소", "도로명주소"],
    "lotAddress": ["소재지지번주소", "지번주소", "설치주소", "설치장소주소"],
    "lat": ["위도", "WGS84위도"],
    "lng": ["경도", "WGS84경도"],
    "weekdayOpen": ["평일운영시작시각", "평일운영시작시간"],
    "weekdayClose": ["평일운영종료시각", "평일운영종료시간"],
    "weekendOpen": ["주말운영시작시각", "휴일운영시작시각", "공휴일운영시작시각"],
    "weekendClose": ["주말운영종료시각", "휴일운영종료시각", "공휴일운영종료시각"],
    "weekday": ["평일운영시간", "운영시간"],
    "weekend": ["주말운영시간", "휴일운영시간", "공휴일운영시간"],
    "regionCode": ["개방자치단체코드"],
    "machineNumber": ["발급기번호", "관리번호"],
    "category": ["시설구분", "설치장소구분", "설치장소유형", "설치장소위치"],
    "note": ["운영시간참고내용"],
    "inUse": ["사용여부명"],
    "roadRegion": ["도로시군구코드"],
    "roadCode": ["도로코드"],
    "underground": ["도로건물층구분"],
    "buildingMain": ["도로건물본번호"],
    "buildingSub": ["도로건물부번호"],
}

# 원본에 있는 오타
CERTIFICATE_TYPOS = {"유di족": "유족"}

ROAD_FIELDS = ["roadRegion", "roadCode", "underground", "buildingMain", "buildingSub"]

CLOSED = re.compile(r"휴무|미운영|운영\s*안\s*함")
_NEGATIVE = r"(휴무|휴관|미운영|미가동|미발급|불가|(이용|운영|발급)\s*(안\s*함|불가|x))"
# "주말 휴무", "토,일,공휴일 발급불가"처럼 주말 전체를 쉬는 경우
WEEKEND_CLOSED = re.compile(
    r"(주[말밀]|토(요일)?\s*[,.]\s*일)(?:(?!가능|\d{1,2}:\d{2}).)*" + _NEGATIVE
)
# "일,공휴일 운영 안함"처럼 토요일은 열고 일요일만 쉬는 경우
SUNDAY_CLOSED = re.compile(
    r"(?<![가-힣])일(요일)?[은\s,·및]*(공휴일)?[은\s]*(정기)?\s*" + _NEGATIVE
)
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
    missing = [] if found["name"] else ["name"]
    has_road = all(found[f] for f in ROAD_FIELDS)
    if not (found["lat"] and found["lng"]) and not has_road:
        missing.append("좌표 또는 도로코드")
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


def closed_days(note):
    """참고 문구에서 (주말 전체 휴무, 일요일만 휴무)를 읽는다."""
    if WEEKEND_CLOSED.search(note):
        return True, False
    # "둘째 일요일 휴관"처럼 일부 주만 쉬는 경우는 판단하지 않는다.
    # "가족관계 관련은 일요일 불가"처럼 일부 서류만 안 되는 경우도 마찬가지다.
    partial = re.search(r"째|가족관계|등기", note)
    return False, not partial and bool(SUNDAY_CLOSED.search(note))


def utmk_to_wgs84(x, y):
    """UTM-K(EPSG:5179) → 위도·경도"""
    a, f = 6378137.0, 1 / 298.257222101
    k0, lat0, lng0 = 0.9996, math.radians(38), math.radians(127.5)
    e2 = f * (2 - f)
    ep2 = e2 / (1 - e2)

    def meridian(p):
        return a * (
            (1 - e2 / 4 - 3 * e2**2 / 64 - 5 * e2**3 / 256) * p
            - (3 * e2 / 8 + 3 * e2**2 / 32 + 45 * e2**3 / 1024) * math.sin(2 * p)
            + (15 * e2**2 / 256 + 45 * e2**3 / 1024) * math.sin(4 * p)
            - (35 * e2**3 / 3072) * math.sin(6 * p)
        )

    m = meridian(lat0) + (y - 2_000_000) / k0
    p = lat0
    for _ in range(10):
        p += (m - meridian(p)) / a
    s, c, t = math.sin(p), math.cos(p), math.tan(p) ** 2
    n = a / math.sqrt(1 - e2 * s * s)
    r = a * (1 - e2) / (1 - e2 * s * s) ** 1.5
    cc = ep2 * c * c
    d = (x - 1_000_000) / (n * k0)
    lat = p - (n * math.tan(p) / r) * (
        d**2 / 2
        - (5 + 3 * t + 10 * cc - 4 * cc**2 - 9 * ep2) * d**4 / 24
        + (61 + 90 * t + 298 * cc + 45 * t**2 - 252 * ep2 - 3 * cc**2) * d**6 / 720
    )
    lng = lng0 + (
        d
        - (1 + 2 * t + cc) * d**3 / 6
        + (5 - 2 * cc + 28 * t - 3 * cc**2 + 8 * ep2 + 24 * t**2) * d**5 / 120
    ) / c
    return math.degrees(lat), math.degrees(lng)


def road_key(region, road, underground, main, sub):
    """도로명주소 건물 키. 앞자리 0과 빈 부번의 차이를 없앤다."""
    try:
        return region + road.zfill(7), int(underground or 0), int(main), int(sub or 0)
    except ValueError:
        return None


def load_coordinates(path):
    """위치정보 요약DB(CP949, | 구분, 18열)를 {건물 키: (위도, 경도)}로 읽는다.

    열: 6 도로명코드(12자리), 8 지하여부, 9 본번, 10 부번, 16 X, 17 Y
    """
    result = {}
    with open(path, encoding="cp949", errors="replace", newline="") as f:
        for line_number, line in enumerate(f, 1):
            cells = line.rstrip("\r\n").split("|")
            if len(cells) != 18 or not re.fullmatch(r"\d{12}", cells[6]):
                raise SystemExit(
                    f"{line_number}번째 줄이 위치정보 요약DB 형식이 아닙니다: {line[:200]}"
                )
            if not (cells[16] and cells[17]):
                continue
            key = road_key(cells[6][:5], cells[6][5:], *cells[8:11])
            coordinate = parse_coordinate(*utmk_to_wgs84(float(cells[16]), float(cells[17])))
            if key and coordinate:
                result.setdefault(key, coordinate)
    return result


def convert(headers, rows, coordinates=None):
    columns = match_columns(headers)
    kiosks, keys, no_coords, seen = [], [], [], set()
    for row in rows:

        def get(field):
            return " ".join((row.get(columns[field]) or "").split()) if columns[field] else ""

        name = get("name")
        # 뒤에 붙는 "[지번주소]"는 뺀다.
        address = re.sub(r"\s*\[.*\]$", "", get("roadAddress") or get("lotAddress"))
        if not name or get("inUse") not in ("", "사용"):
            continue
        coordinate = parse_coordinate(get("lat"), get("lng"))
        if not coordinate and coordinates:
            coordinate = coordinates.get(road_key(*map(get, ROAD_FIELDS)))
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
        note = get("note")
        note_weekend, sunday_closed = closed_days(note)
        if note_weekend:
            # 주말 시간이 있는데 쉰다고 적혀 있으면 어느 쪽이 맞는지 알 수 없다.
            weekend_closed = weekend is None
            weekend = None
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
            "sundayClosed": sunday_closed,
            "note": note,
        }
        keys.append(key)
        kiosks.append({k: v for k, v in kiosk.items() if v not in ("", None, False)})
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
    parser.add_argument("--coordinates", help="도로명주소 위치정보 요약DB (entrc_*.txt)")
    parser.add_argument("--certificates", help="발급제증명 CSV")
    parser.add_argument("--out", type=Path, default=Path("assets/data/kiosks.json"))
    args = parser.parse_args()

    headers, rows = read_rows(args.locations)
    kiosks, keys, no_coords = convert(
        headers, rows, load_coordinates(args.coordinates) if args.coordinates else None
    )
    if not kiosks:
        raise SystemExit("좌표가 있는 행이 없어 파일을 쓰지 않았습니다.")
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
