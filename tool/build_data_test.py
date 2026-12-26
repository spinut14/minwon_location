import unittest

from build_data import convert, parse_hours

HEADERS = ["설치장소", "설치위치", "소재지도로명주소", "위도", "경도",
           "평일운영시작시각", "평일운영종료시각", "주말운영시간", "발급가능민원"]


def row(**changes):
    base = dict(zip(HEADERS, ["시험용 센터", "1층", "서울", "37.5", "127.0",
                              "0900", "18:00", "휴무", "주민등록등본+토지대장"]))
    return base | changes


class BuildDataTest(unittest.TestCase):
    def test_convert(self):
        kiosks, missing = convert(HEADERS, [row(), row(), row(위도=""), row(위도="450000")])
        self.assertEqual((len(kiosks), len(missing)), (1, 2))
        self.assertEqual(kiosks[0]["weekday"], ["09:00", "18:00"])
        self.assertTrue(kiosks[0]["weekendClosed"])
        self.assertEqual(kiosks[0]["documents"], ["주민등록등본", "토지대장"])

    def test_missing_column(self):
        with self.assertRaises(SystemExit):
            convert(["설치장소"], [])

    def test_hours(self):
        self.assertEqual(parse_hours("", "", "24시간"), (["00:00", "24:00"], False))
        self.assertEqual(parse_hours("", "", "09:00~18:00"), (["09:00", "18:00"], False))
        self.assertEqual(parse_hours("00:00", "23:59", ""), (["00:00", "24:00"], False))
        self.assertEqual(parse_hours("", "", "기관 사정에 따름"), (None, False))
        self.assertEqual(parse_hours("00:00", "00:00", ""), (None, False))


if __name__ == "__main__":
    unittest.main()
