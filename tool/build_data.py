#!/usr/bin/env python3
"""무인민원발급기 표준데이터 CSV를 앱용 JSON으로 정제한다.

사용법: python3 tool/build_data.py 위치.csv --areas tool/seoul_areas.csv
         [--certificates 발급제증명.csv] [--out 출력.json]

정확한 좌표는 앱이 실행 중에 국토교통부 지오코더로 조회한다(결과 저장 금지 조건).
여기서는 가까운 발급기부터 조회할 수 있도록 동 중심의 대략적인 위치만 넣는다.
발급제증명 파일은 (개방자치단체코드, 발급기번호)로 위치 데이터와 연결한다.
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
    "locationDetail": ["설치위치", "상세위치", "설치위치상세", "설치장소상세위치"],
    "roadAddress": ["소재지도로명주소", "도로명주소"],
    "lotAddress": ["소재지지번주소", "지번주소", "설치주소", "설치장소주소"],
    "agency": ["관리기관명"],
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
}

# 원본에 있는 오타
CERTIFICATE_TYPOS = {"유di족": "유족"}

DONG = re.compile(r"(?<![가-힣])([가-힣]{1,5}\d*(?:동\d*가|동|가))(?![가-힣])")
ROAD_ADDRESS = re.compile(r"\S+시 \S+구 \S+(?:로|길) (?:지하\s*)?\d+(?:-\d+)?")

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
    missing = [f for f in ("name", "agency") if not found[f]]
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


def closed_days(note):
    """참고 문구에서 (주말 전체 휴무, 일요일만 휴무)를 읽는다."""
    if WEEKEND_CLOSED.search(note):
        return True, False
    # "둘째 일요일 휴관"처럼 일부 주만 쉬는 경우는 판단하지 않는다.
    # "가족관계 관련은 일요일 불가"처럼 일부 서류만 안 되는 경우도 마찬가지다.
    partial = re.search(r"째|가족관계|등기", note)
    return False, not partial and bool(SUNDAY_CLOSED.search(note))


def load_areas(path):
    """{(구, 동): (위도, 경도)}. 동이 빈 행은 구의 중심이다."""
    with open(path, encoding="utf-8", newline="") as f:
        return {
            (row["구"], row["동"]): (float(row["위도"]), float(row["경도"]))
            for row in csv.DictReader(f)
        }


def find_area(agency, raw_address, areas):
    """주소 괄호 안의 법정동으로 대략적인 위치를 찾고, 없으면 구 중심을 쓴다."""
    district = agency.split()[-1] if agency else ""
    in_brackets = " ".join(re.findall(r"[(\[]([^)\]]*)", raw_address))
    for dong in DONG.findall(in_brackets):
        if (district, dong) in areas:
            return areas[district, dong]
    return areas.get((district, ""))


def geocode_query(address):
    """지오코더에 보낼 도로명주소. 건물번호 뒤의 건물명과 동 이름은 뺀다."""
    match = ROAD_ADDRESS.match(address)
    return match[0] if match else re.sub(r"\s*[,(].*$", "", address)


def convert(headers, rows, areas):
    columns = match_columns(headers)
    kiosks, keys, no_area, seen = [], [], [], set()
    for row in rows:

        def get(field):
            return " ".join((row.get(columns[field]) or "").split()) if columns[field] else ""

        name = get("name")
        raw_address = get("roadAddress") or get("lotAddress")
        # 뒤에 붙는 "[지번주소]"는 뺀다.
        address = re.sub(r"\s*\[.*\]$", "", raw_address)
        if not name or get("inUse") not in ("", "사용"):
            continue
        area = find_area(get("agency"), raw_address, areas)
        if not area:
            no_area.append(raw_address)
            continue
        key = (get("regionCode"), get("machineNumber"))
        # 한 장소에 여러 대가 있을 수 있어 발급기번호가 있으면 그것으로 구분한다.
        identity = "|".join(
            key if all(key) else [name, address, get("locationDetail")]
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
            "query": geocode_query(address),
            "area": area,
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
    return kiosks, keys, no_area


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
    parser.add_argument("--areas", required=True, help="구·동 중심 좌표 CSV")
    parser.add_argument("--certificates", help="발급제증명 CSV")
    parser.add_argument("--out", type=Path, default=Path("assets/data/kiosks.json"))
    args = parser.parse_args()

    headers, rows = read_rows(args.locations)
    kiosks, keys, no_area = convert(headers, rows, load_areas(args.areas))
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
    print(f"원본 {len(rows)}행 → {len(kiosks)}건, 구를 찾지 못해 뺀 행 {no_area}")
    print(f"평일 시간 있음 {sum('weekday' in k for k in kiosks)}건, "
          f"주말 시간 있음 {sum('weekend' in k for k in kiosks)}건")


if __name__ == "__main__":
    main()
