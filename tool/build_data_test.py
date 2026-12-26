import tempfile
import unittest
from pathlib import Path

from build_data import attach_certificates, convert, load_certificates, parse_hours

HEADERS = ["설치장소", "설치위치", "소재지도로명주소", "위도", "경도",
           "평일운영시작시각", "평일운영종료시각", "주말운영시간", "개방자치단체코드", "발급기번호"]


def row(**changes):
    base = dict(zip(HEADERS, ["시험용 센터", "1층", "서울", "37.5", "127.0",
                              "0900", "18:00", "휴무", "3000000", "520"]))
    return base | changes


class BuildDataTest(unittest.TestCase):
    def test_convert(self):
        kiosks, keys, missing = convert(HEADERS, [row(), row(), row(위도=""), row(위도="450000")])
        self.assertEqual((len(kiosks), len(missing)), (1, 2))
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
