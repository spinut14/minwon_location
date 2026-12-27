import tempfile
import unittest
from pathlib import Path

from build_data import (
    attach_certificates,
    closed_days,
    convert,
    find_area,
    geocode_query,
    load_certificates,
    parse_hours,
)

AREAS = {("종로구", ""): (37.57, 126.98)}
HEADERS = ["설치장소", "설치위치", "소재지도로명주소", "관리기관명",
           "평일운영시작시각", "평일운영종료시각", "주말운영시간", "개방자치단체코드", "발급기번호"]


def row(**changes):
    base = dict(zip(HEADERS, ["시험용 센터", "1층", "서울", "서울특별시 종로구",
                              "0900", "18:00", "휴무", "3000000", "520"]))
    return base | changes


class BuildDataTest(unittest.TestCase):
    def test_convert(self):
        kiosks, keys, missing = convert(
            HEADERS, [row(), row(), row(관리기관명="없는구")], AREAS
        )
        self.assertEqual((len(kiosks), len(missing)), (1, 1))
        self.assertEqual(kiosks[0]["area"], (37.57, 126.98))
        self.assertEqual(kiosks[0]["weekday"], ["09:00", "18:00"])
        self.assertTrue(kiosks[0]["weekendClosed"])
        self.assertEqual(keys, [("3000000", "520")])

    def test_certificates(self):
        text = (
            "개방자치단체코드,발급기번호,초기메뉴번호,초기메뉴명,민원사무분류명\n"
            "3000000,520,2,토지,토지대장\n"
            "3000000,520,1,보훈,유공자(유di족) 확인서\n"
            "3010000,520,2,토지,토지대장\n"
            "3010000,520,,,\n"
        )
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder, "c.csv")
            path.write_bytes(text.encode("cp949"))
            documents, certificates = load_certificates(path)
        self.assertEqual([d["name"] for d in documents], ["유공자(유족) 확인서", "토지대장"])
        kiosks = [{}, {}, {}]
        sets, matched = attach_certificates(
            kiosks, [("3000000", "520"), ("3010000", "520"), ("9", "9")], certificates
        )
        self.assertEqual((sets, matched), ([[0, 1], [1]], 2))
        self.assertEqual(kiosks, [{"documentSet": 0}, {"documentSet": 1}, {}])

    def test_closed_days(self):
        for note, expected in {
            "주말 및 휴일 이용불가": (True, False),
            "토.일요일 및 공휴일 미운영": (True, False),
            "토,일,공휴일 발급 불가": (True, False),
            "야간, 주말 및 공휴일 등 근무시간 외에는 이용 불가": (True, False),
            "일,공휴일 운영 안함": (False, True),
            "일요일 및 공휴일 운영x": (False, True),
            "토 09:00~18:00, 일요일·공휴일 미운영": (False, True),
            "일요일은 미운영": (False, True),
            "주말 발급가능(공휴일 불가)": (False, False),
            "토요일 08:00~18:00, 공휴일, 둘째넷째 일요일 휴관": (False, False),
            "평일05:00~익일01:00, 주말/공휴일05:00~24:00": (False, False),
            "주말가능": (False, False),
            "국경일 발급불가, 가족관계 관련은 일요일 불가": (False, False),
            "이마트 휴무일 미운영": (False, False),
            "": (False, False),
        }.items():
            self.assertEqual(closed_days(note), expected, note)

    def test_area(self):
        areas = {("종로구", "도렴동"): (1, 2), ("종로구", ""): (3, 4)}
        self.assertEqual(find_area("서울특별시 종로구", "길 60 (도렴동)", areas), (1, 2))
        self.assertEqual(find_area("서울특별시 종로구", "길 60 (없는동)", areas), (3, 4))
        self.assertIsNone(find_area("서울특별시 중구", "길 60 (도렴동)", areas))

    def test_geocode_query(self):
        for address, expected in {
            "서울특별시 종로구 사직로8길 60, 정부서울청사별관 (도렴동)": "서울특별시 종로구 사직로8길 60",
            "서울특별시 종로구 사직로 지하130, 3호선 경복궁역 (적선동)": "서울특별시 종로구 사직로 지하130",
            "서울특별시 중구 퇴계로 303-9(광희동1가)": "서울특별시 중구 퇴계로 303-9",
        }.items():
            self.assertEqual(geocode_query(address), expected)

    def test_missing_column(self):
        with self.assertRaises(SystemExit):
            convert(["설치장소"], [], AREAS)

    def test_hours(self):
        self.assertEqual(parse_hours("", "", "24시간"), (["00:00", "24:00"], False))
        self.assertEqual(parse_hours("", "", "09:00~18:00"), (["09:00", "18:00"], False))
        self.assertEqual(parse_hours("00:00", "23:59", ""), (["00:00", "24:00"], False))
        self.assertEqual(parse_hours("", "", "기관 사정에 따름"), (None, False))
        self.assertEqual(parse_hours("00:00", "00:00", ""), (None, False))


if __name__ == "__main__":
    unittest.main()
