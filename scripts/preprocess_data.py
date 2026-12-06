"""EXIT ON - 전처리 및 결합 스크립트.

입력 : data/raw/ (원본은 읽기만 하고 수정하지 않음)
출력 : data/processed/*.csv, data/processed/_preprocess_stats.json

원칙
  - 결측값은 대체하지 않는다(평균/0/최빈값 대체 금지). 원본 공백은 NaN 으로 유지.
  - 원본이 제공하지 않는 정보(입차/출차 구분, 공연장소, 공연 시작·종료 시각 등)는 만들지 않는다.
  - 분석·통계·모델링은 하지 않는다. 품질검사용 단순 집계만 기록한다.

실행: .venv/bin/python scripts/preprocess_data.py
"""
from __future__ import annotations

import glob
import hashlib
import json
import math
import re
import unicodedata
import xml.etree.ElementTree as ET
from pathlib import Path

import holidays
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
OUT = ROOT / "data" / "processed"
OUT.mkdir(parents=True, exist_ok=True)

YEAR = 2025
DATE_MIN, DATE_MAX = pd.Timestamp("2025-01-01"), pd.Timestamp("2025-12-31")

# 올림픽공원 기준점: 서울 열린데이터광장 OA-394 '서울시 주요 공원현황(2026 하반기)' 의 올림픽공원 행
#   주소 '서울특별시 송파구 올림픽로 424 (방이동)', 경도 127.122959, 위도 37.520934 (WGS84)
PARK_LON, PARK_LAT = 127.122959, 37.520934
RADIUS_M = 1000  # 분석상 설정한 기준(공식 기준 아님)

# 대상 지하철역 (원본 데이터에서 확인한 역번호)
SUBWAY_TARGETS = {
    # (호선, 역번호) : 정규화 역명
    ("5", "2556"): "올림픽공원",   # 1~8호선 파일, 원본 역명 '올림픽공원(한국체대)'
    ("8", "2814"): "몽촌토성",     # 1~8호선 파일, 원본 역명 '몽촌토성(평화의문)'
    ("9", "4136"): "올림픽공원",   # 9호선 2·3단계 파일, 원본 역명 '올림픽공원'
    ("9", "4135"): "한성백제",     # 9호선 2·3단계 파일, 원본 역명 '한성백제'
}

STATS: dict = {}


def find(folder: Path, pattern: str) -> list[str]:
    """macOS 파일명(NFD)과 코드 문자열(NFC) 차이를 피하기 위해 NFC 로 정규화해 정규식으로 찾는다."""
    out = []
    for p in folder.iterdir():
        if re.fullmatch(pattern, unicodedata.normalize("NFC", p.name)):
            out.append(str(p))
    return sorted(out, key=lambda x: unicodedata.normalize("NFC", x))


def nfc(path: str) -> str:
    return unicodedata.normalize("NFC", Path(path).name)


def log(key: str, **kv) -> None:
    STATS.setdefault(key, {}).update(kv)


def read_csv_any(path: str | Path, **kw) -> tuple[pd.DataFrame, str]:
    for enc in ("utf-8-sig", "cp949"):
        try:
            return pd.read_csv(path, encoding=enc, dtype=str, **kw), enc
        except UnicodeDecodeError:
            continue
    raise UnicodeDecodeError(f"인코딩 판별 실패: {path}")


def to_num(s: pd.Series) -> pd.Series:
    return pd.to_numeric(s.astype("string").str.strip().replace({"": pd.NA}), errors="coerce")


def wide_by_direction(long: pd.DataFrame, idx: list[str]) -> pd.DataFrame:
    """승차/하차 long -> wide. 키에 NaN(예: hour 가 없는 '06시이전')이 있어도 행이 사라지지 않도록 merge 로 결합."""
    base = long[idx].drop_duplicates()
    out = base
    for d in ("boarding_count", "alighting_count"):
        part = long.loc[long.direction == d, idx + ["count"]]
        assert not part.duplicated(idx).any(), f"{d} 키 중복"
        out = out.merge(part.rename(columns={"count": d}), on=idx, how="left")
    assert len(out) == len(base)
    return out


def haversine_m(lat1, lon1, lat2, lon2):
    r = 6371008.8
    p1, p2 = np.radians(lat1), np.radians(lat2)
    dphi = p2 - p1
    dl = np.radians(lon2) - np.radians(lon1)
    a = np.sin(dphi / 2) ** 2 + np.cos(p1) * np.cos(p2) * np.sin(dl / 2) ** 2
    return 2 * r * np.arcsin(np.sqrt(a))


# =====================================================================================
# 1. 달력 / 공휴일
# =====================================================================================
def build_calendar() -> pd.DataFrame:
    """holidays 라이브러리(KR) 2025 목록 + API 675 '휴일' 필드로 교차검증."""
    kr = holidays.country_holidays("KR", years=YEAR, language="ko")
    hol = pd.DataFrame(sorted(kr.items()), columns=["date", "holiday_name"])
    hol["date"] = pd.to_datetime(hol["date"])
    hol["source"] = f"python holidays {holidays.__version__} (KR)"
    hol.to_csv(OUT / "holidays_2025.csv", index=False, encoding="utf-8-sig")

    cal = pd.DataFrame({"date": pd.date_range(DATE_MIN, DATE_MAX, freq="D")})
    cal["year"] = cal.date.dt.year
    cal["month"] = cal.date.dt.month
    cal["day"] = cal.date.dt.day
    cal["day_of_week"] = cal.date.dt.day_of_week  # 0=월 ... 6=일
    cal["day_name"] = cal["day_of_week"].map(dict(enumerate("월화수목금토일")))
    cal["is_weekend"] = (cal.day_of_week >= 5).astype(int)
    cal = cal.merge(hol[["date", "holiday_name"]], on="date", how="left")
    cal["is_holiday"] = cal.holiday_name.notna().astype(int)
    log("holidays", n_holidays=int(len(hol)), dates=[d.strftime("%Y-%m-%d") for d in hol.date])
    return cal


# =====================================================================================
# 2. API 675 : 시간대별 공연명·관람객수 + 주차대수·방문객·기상
# =====================================================================================
DESC_KEYS = {"주차대수": "parking_count", "방문객": "visitor_count", "기온": "temperature_c",
             "풍향": "wind_direction_raw", "강수량": "precipitation_mm", "습도": "humidity_pct",
             "휴일": "holiday_name_675"}


def load_675() -> pd.DataFrame:
    rows = []
    files = sorted(glob.glob(str(RAW / "api" / "675_xml" / "page_*.xml")))
    for f in files:
        for it in ET.parse(f).getroot().findall("body/items/item"):
            rows.append({c.tag: c.text for c in it})
    df = pd.DataFrame(rows)
    log("api675", raw_rows=len(df), raw_files=len(files))

    t = df["TITLE"].str.extract(r"^공연명:(.*),공연관람객수:(\d*)\s*$", flags=re.S)
    df["concert_names_raw"] = t[0].str.strip()
    df["concert_audience_count"] = to_num(t[1])
    log("api675", title_parse_fail=int(t[0].isna().sum()))

    d = df["DESCRIPTION"].fillna("")
    for k, col in DESC_KEYS.items():
        v = d.str.extract(rf"{k}:([^,]*)")[0].str.strip()
        df[col] = v.replace({"": pd.NA}) if col == "holiday_name_675" else to_num(v)
    df["datetime"] = pd.to_datetime(df["ISSUED_DATE"])
    df["date"] = df.datetime.dt.normalize()
    df["hour"] = df.datetime.dt.hour
    df = df.rename(columns={"LOCAL_ID": "local_id_675", "COLLECTED_DATE": "collected_date_675"})
    df["concert_names_raw"] = df["concert_names_raw"].replace({"": pd.NA})
    return df


OPEN_BR, CLOSE_BR = "［[〈<(（「『{", "］]〉>)）」』}"


# 공연명 자체에 '쉼표+공백'이 포함되어 자동 분리 규칙으로 판별할 수 없는 공연명(원본 문자열을 직접 확인해 등록).
# '2025 정승환의 안녕' 과 '겨울' 은 원본 15개 시간대 모두에서 항상 연속으로만 등장하며 '겨울' 단독 등장이 없음.
KNOWN_COMMA_TITLES = ["2025 정승환의 안녕, 겨울"]


def _bracket_split(raw: str) -> list[str]:
    """괄호 밖에 있고 뒤에 공백이 오는 쉼표에서만 자른다('3,2,1', '［ja, daumm］' 보호)."""
    toks, buf, depth = [], [], 0
    for i, ch in enumerate(raw):
        if ch in OPEN_BR:
            depth += 1
        elif ch in CLOSE_BR:
            depth = max(0, depth - 1)
        if ch == "," and depth == 0 and (i + 1 < len(raw) and raw[i + 1].isspace()):
            toks.append("".join(buf))
            buf = []
            continue
        buf.append(ch)
    toks.append("".join(buf))
    return [re.sub(r"\s+", " ", t).strip() for t in toks if t.strip()]


def split_concert_names(df675: pd.DataFrame) -> dict[str, list[str]]:
    """API 675 '공연명' 필드에는 동시간대 공연이 ', ' 로 이어 붙어 있다(순서는 시간대마다 바뀜).
    공연명 자체에도 쉼표가 있을 수 있으므로
      1) 괄호 밖 '쉼표+공백'에서만 분리
      2) 단독 등장 공연명(어휘집)과 일치하도록 인접 토큰을 다시 합침
      3) 수동 확인 목록(KNOWN_COMMA_TITLES)에 있는 공연명만 다시 합침
    로 처리하고, 끝까지 확인되지 않는 토큰은 통계에 기록한다."""
    raws = list(df675["concert_names_raw"].dropna().unique())
    vocab = {re.sub(r"\s+", " ", r).strip() for r in raws if len(_bracket_split(r)) == 1}
    toks = {r: _bracket_split(r) for r in raws}

    def vocab_merge(ts):
        out, i = [], 0
        while i < len(ts):
            for j in range(len(ts), i, -1):
                cand = ", ".join(ts[i:j])
                if cand in vocab or j == i + 1:
                    out.append(cand)
                    i = j
                    break
        return out

    toks = {r: vocab_merge(t) for r, t in toks.items()}
    # 3) 공연명 안에 '쉼표+공백'이 들어 있는데 단독 등장 기록이 없어 자동 판별할 수 없는 경우(수동 확인 목록)
    merged_pairs = []
    for title in KNOWN_COMMA_TITLES:
        head, tail = title.rsplit(", ", 1)
        for r, ts in toks.items():
            nt, i = [], 0
            while i < len(ts):
                if i + 1 < len(ts) and ts[i] == head and ts[i + 1] == tail:
                    nt.append(title)
                    i += 2
                    merged_pairs.append(title)
                else:
                    nt.append(ts[i])
                    i += 1
            toks[r] = nt
    merged_pairs = sorted(set(merged_pairs))
    from collections import Counter
    cnt = Counter(p for ts in toks.values() for p in set(ts))
    unverified = sorted({p for ts in toks.values() for p in ts if p not in vocab and cnt[p] < 2})
    log("concerts", n_raw_name_strings=len(raws), n_vocab_solo=len(vocab), merged_comma_titles=merged_pairs,
        unverified_tokens_single_occurrence=unverified)
    return toks


def build_concerts(df675: pd.DataFrame, cal: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    split = split_concert_names(df675)
    c = df675.dropna(subset=["concert_names_raw"])[["date", "hour", "concert_names_raw", "concert_audience_count"]].copy()
    c["parts"] = c.concert_names_raw.map(split)
    c["n_concurrent"] = c.parts.str.len()
    e = c.explode("parts").rename(columns={"parts": "concert_name"})
    e["concert_id"] = "C" + e.concert_name.map(lambda s: hashlib.sha1(s.encode()).hexdigest()[:8])

    def agg(g):
        solo = (g.n_concurrent == 1).all()
        auds = g.concert_audience_count.dropna().unique()
        others = sorted({p for r in g.concert_names_raw for p in split[r]} - {g.name[1]})
        return pd.Series({
            "flag_first_hour": int(g.hour.min()),
            "flag_last_hour": int(g.hour.max()),
            "flag_hours": int(g.hour.nunique()),
            "audience_count": float(auds[0]) if solo and len(auds) == 1 else np.nan,
            "audience_shared_with_concurrent": int(not solo),
            "concurrent_concerts": " | ".join(others) if others else pd.NA,
        })

    sess = e.groupby(["date", "concert_name"]).apply(agg, include_groups=False).reset_index()
    sess["concert_id"] = "C" + sess.concert_name.map(lambda s: hashlib.sha1(s.encode()).hexdigest()[:8])
    per = sess.groupby("concert_id").date.agg(concert_start_date="min", concert_end_date="max", concert_days="nunique")
    sess = sess.merge(per, on="concert_id", how="left")
    sess["session_id"] = sess.concert_id + "_" + sess.date.dt.strftime("%Y%m%d")

    # 장소: API 675 는 장소를 제공하지 않음. 96/353 의 제목과 정확히 일치하는 경우에만 참고 장소를 붙인다.
    ref = load_reference_titles()
    sess["title_key"] = sess.concert_name.map(title_key)
    sess = sess.merge(ref, on="title_key", how="left")
    log("concerts", venue_matched_sessions=int(sess.venue.notna().sum()), sessions=int(len(sess)))
    sess["source"] = "KCISA OpenAPI 675 (API_CPM_009) TITLE 공연명·공연관람객수"
    sess = sess[["session_id", "concert_id", "concert_name", "date", "concert_start_date", "concert_end_date",
                 "concert_days", "flag_first_hour", "flag_last_hour", "flag_hours", "audience_count",
                 "audience_shared_with_concurrent", "concurrent_concerts", "venue", "venue_source", "source"]]
    sess = sess.sort_values(["date", "concert_name"]).reset_index(drop=True)
    log("concerts", n_concerts=int(sess.concert_id.nunique()), dup_sessions=int(sess.session_id.duplicated().sum()))

    # 날짜별 테이블
    hrs = df675.groupby("date").hour.nunique().rename("hours_observed_675")
    cnt = sess.groupby("date").agg(concert_count=("concert_id", "nunique"),
                                   concert_names=("concert_name", lambda s: " | ".join(sorted(s))))
    daily = cal[["date", "year", "month", "day", "day_of_week", "is_weekend", "is_holiday"]].merge(
        hrs, on="date", how="left").merge(cnt, on="date", how="left")
    daily["hours_observed_675"] = daily.hours_observed_675.fillna(0).astype(int)
    has = daily.concert_count.notna()
    full = daily.hours_observed_675 == 24
    # 공연 기록이 있으면 1, 24시간이 모두 관측되었는데 공연 기록이 없으면 0, 그 외(관측 누락 시간 존재)는 판단 보류(NaN)
    daily["is_concert_day"] = np.where(has, 1, np.where(full, 0, np.nan))
    daily["concert_count"] = np.where(has, daily.concert_count, np.where(full, 0, np.nan))
    daily["concert_status"] = np.select([has, full], ["concert_recorded", "no_concert_full_coverage"],
                                        "unknown_partial_coverage")
    daily["source"] = "KCISA OpenAPI 675"
    log("concerts_daily", rows=int(len(daily)), **{k: int(v) for k, v in daily.concert_status.value_counts().items()})
    return sess, daily


def title_key(s: str) -> str:
    return re.sub(r"[\s\W_]+", "", str(s)).lower()


def _load_json_items(api_dir: str) -> pd.DataFrame:
    items = []
    for f in sorted(glob.glob(str(RAW / "api" / api_dir / "page_*.json"))):
        it = json.loads(Path(f).read_text(encoding="utf-8"))["response"]["body"]["items"]["item"]
        items += it if isinstance(it, list) else [it]
    return pd.DataFrame(items)


def load_reference_titles() -> pd.DataFrame:
    a = _load_json_items("96")[["title", "spatial"]].assign(venue_source="API96 공연정보(참고)")
    b = _load_json_items("353")[["title", "spatial"]].assign(venue_source="API353 대관정보(참고)")
    r = pd.concat([a, b])
    r["title_key"] = r.title.map(title_key)
    r = r.rename(columns={"spatial": "venue"}).dropna(subset=["venue"])
    r = r.groupby("title_key").agg(venue=("venue", lambda s: " | ".join(sorted(set(map(str.strip, s))))),
                                   venue_source=("venue_source", lambda s: " | ".join(sorted(set(s))))).reset_index()
    return r


def build_reference_tables() -> None:
    """API 96(공연정보), 353(대관정보) 정제본. 두 API 모두 2025년 일자 정보를 제공하지 않아
    날짜별 결합에는 사용하지 않고 참고용으로만 저장한다."""
    strip_html = lambda s: re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", s)).strip() if isinstance(s, str) else s
    p = _load_json_items("96")
    raw96 = len(p)
    p = p.rename(columns={"title": "title", "spatial": "venue_raw", "temporalCoverage": "time_text_raw",
                          "extent": "duration_text_raw", "subjectKeyword": "keyword", "regDate": "db_reg_date"})
    p["title"] = p.title.str.strip()
    p["description_text"] = p.description.map(strip_html)
    p["years_in_title"] = p.title.str.findall(r"(?:19|20)\d\d").str.join(",").replace({"": pd.NA})
    p = p[["title", "venue_raw", "time_text_raw", "duration_text_raw", "keyword", "db_reg_date", "years_in_title",
           "description_text"]]
    p["is_weekly_plan_notice"] = p.title.str.contains("주간행사").astype(int)
    p["source"] = "KCISA OpenAPI 96 (KSCperf)"
    log("api96", raw_rows=raw96, rows=len(p), dup_full=int(p.duplicated().sum()),
        dup_title=int(p.title.duplicated().sum()), title_with_2025=int(p.title.str.contains("2025").sum()))
    p.to_csv(OUT / "concert_archive_api96.csv", index=False, encoding="utf-8-sig")

    r = _load_json_items("353")
    raw353 = len(r)
    r = r.rename(columns={"spatial": "venue_raw", "regDate": "db_reg_date"})
    r["title"] = r.title.str.strip()
    r = r[["title", "venue_raw", "db_reg_date", "url"]]
    r["source"] = "KCISA OpenAPI 353 (getKSCD0803)"
    log("api353", raw_rows=raw353, rows=len(r), dup_full=int(r.duplicated().sum()),
        has_date_field=0, title_with_2025=int(r.title.str.contains("2025").sum()))
    r.to_csv(OUT / "rentals_api353.csv", index=False, encoding="utf-8-sig")


def build_park_hourly(df675: pd.DataFrame, cal: pd.DataFrame) -> pd.DataFrame:
    cols = ["datetime", "date", "hour", "parking_count", "visitor_count", "temperature_c", "wind_direction_raw",
            "precipitation_mm", "humidity_pct", "holiday_name_675", "concert_names_raw", "concert_audience_count",
            "local_id_675", "collected_date_675"]
    p = df675[cols].copy()
    log("park_vehicle_weather", dup_datetime=int(p.datetime.duplicated().sum()),
        out_of_2025=int((~p.date.between(DATE_MIN, DATE_MAX)).sum()))
    p = p[p.date.between(DATE_MIN, DATE_MAX)].drop_duplicates()
    p = p.merge(cal[["date", "year", "month", "day", "day_of_week", "is_weekend", "is_holiday"]], on="date", how="left")
    p = p.sort_values("datetime").reset_index(drop=True)
    full = pd.date_range(DATE_MIN, DATE_MAX + pd.Timedelta(hours=23), freq="h")
    log("park_vehicle_weather", rows=len(p), expected_hours=len(full), missing_hours=int(len(full.difference(p.datetime))))
    pd.DataFrame({"missing_datetime": full.difference(p.datetime)}).to_csv(
        OUT / "_park_missing_hours.csv", index=False, encoding="utf-8-sig")
    p["source"] = "KCISA OpenAPI 675 (XML DESCRIPTION/TITLE)"
    return p


# =====================================================================================
# 3. 지하철
# =====================================================================================
def build_subway() -> pd.DataFrame:
    parts = []
    # ---- 1~8호선 (5호선 올림픽공원, 8호선 몽촌토성)
    f18 = find(RAW, r"서울교통공사_역별 일별 시간대별 승하차인원.*_20251231\.csv")
    # 동일 파일 2개(MD5 동일)가 존재 -> 하나만 사용
    md5 = {f: hashlib.md5(Path(f).read_bytes()).hexdigest() for f in f18}
    use18 = sorted(f18, key=lambda f: len(nfc(f)))[0]
    log("subway_1_8", files=[nfc(f) for f in f18], md5=list(md5.values()),
        identical=len(set(md5.values())) == 1, used=nfc(use18))
    a, enc = read_csv_any(use18)
    log("subway_1_8", encoding=enc, raw_rows=len(a), raw_cols=a.shape[1])
    empty = a.drop(columns=["연번"]).isna().all(axis=1)
    a = a[~empty]
    log("subway_1_8", empty_rows_removed=int(empty.sum()))
    a["line"] = a["호선"].str.replace("호선", "", regex=False).str.strip()
    a["station_code"] = a["역번호"].str.strip()
    a["date"] = pd.to_datetime(a["수송일자"])
    a = a[a.date.between(DATE_MIN, DATE_MAX)]
    keys18 = [k for k in SUBWAY_TARGETS if k[0] in ("5", "8")]
    sel = a.set_index(["line", "station_code"]).index.isin(keys18)
    a = a[sel].copy()
    log("subway_1_8", target_rows=len(a), dup_keys=int(a.duplicated(["date", "line", "station_code", "승하차구분"]).sum()))
    slot_cols = list(a.columns[6:26])
    m = a.melt(id_vars=["date", "line", "station_code", "역명", "승하차구분"], value_vars=slot_cols,
               var_name="time_slot_raw", value_name="count")

    def slot18(s):
        if s == "06시이전":
            return pd.NA, "before_06"
        if s == "24시이후":
            return pd.NA, "after_24"
        h = int(s[:2])
        return h, f"{h:02d}-{h + 1:02d}"

    mp = {s: slot18(s) for s in slot_cols}
    m["hour"] = m.time_slot_raw.map(lambda s: mp[s][0]).astype("Int64")
    m["time_slot"] = m.time_slot_raw.map(lambda s: mp[s][1])
    m["direction"] = m["승하차구분"].map({"승차": "boarding_count", "하차": "alighting_count"})
    m["count_definition"] = "승차/하차(1~8호선 원본 구분)"
    m["source_file"] = nfc(use18)
    m = m.rename(columns={"역명": "station_name_raw"})
    parts.append(m)

    # ---- 9호선 2·3단계 (올림픽공원, 한성백제)
    f9 = find(RAW, r"서울교통공사_9호선2_3단계.*\.csv")
    for f in f9:
        b, enc = read_csv_any(f)
        log("subway_9", **{nfc(f): {"encoding": enc, "raw_rows": len(b), "raw_cols": b.shape[1],
                                          "date_min": b["날짜"].min(), "date_max": b["날짜"].max()}})
        b["date"] = pd.to_datetime(b["날짜"])
        b = b[b.date.between(DATE_MIN, DATE_MAX)]
        if b.empty:
            continue
        b["line"] = b["호선"].str.strip()
        b["station_code"] = b["역번호"].str.strip()
        keys9 = [k for k in SUBWAY_TARGETS if k[0] == "9"]
        b = b[b.set_index(["line", "station_code"]).index.isin(keys9)].copy()
        k = ["date", "line", "station_code", "구분"]
        dk = b.duplicated(k, keep=False)
        full_dup = b.drop(columns=["연번"]).duplicated()
        log("subway_9", target_rows=len(b), dup_keys=int(b.duplicated(k).sum()),
            dup_full_excl_seq=int(full_dup.sum()))
        if dk.any():
            # (1) 값까지 완전히 같은 중복은 제거
            b = b[~full_dup]
            # (2) 값이 다른 중복 키: 연번 순서상 '같은 날짜의 순승차 바로 다음 행'인 순하차만 유지하고,
            #     순서가 맞지 않는 행은 날짜 라벨 오류 가능성이 있으므로 결합에서 제외하여 별도 파일로 격리.
            #     (날짜를 임의로 고치지 않음 -> 해당 전날의 순하차는 결측으로 남음)
            b = b.assign(_seq=to_num(b["연번"])).sort_values("_seq")
            src = read_csv_any(f)[0].assign(_seq=lambda x: to_num(x["연번"])).set_index("_seq")
            dup_rows = b[b.duplicated(k, keep=False)]
            bad = []
            for _, g in dup_rows.groupby(k):
                ok = [i for i, r in g.iterrows()
                      if (r["_seq"] - 1) in src.index and src.loc[r["_seq"] - 1, "날짜"] == r["날짜"]
                      and src.loc[r["_seq"] - 1, "구분"] != r["구분"] and src.loc[r["_seq"] - 1, "역번호"] == r["역번호"]]
                bad += [i for i in g.index if i not in ok[:1]]
            q = b.loc[bad].drop(columns="_seq")
            q.assign(source_file=nfc(f), reason="동일 (날짜,역,구분) 키에 값이 다른 행 존재; 연번 순서 불일치 행 격리").to_csv(
                OUT / "_quarantine_subway9_duplicates.csv", index=False, encoding="utf-8-sig")
            b = b.drop(index=bad).drop(columns="_seq")
            log("subway_9", quarantined_rows=len(q), quarantined_keys=q[k].astype(str).values.tolist(),
                conflicting_dup_keys_after=int(b.duplicated(k).sum()))
        slot_cols = list(b.columns[6:30])
        m = b.melt(id_vars=["date", "line", "station_code", "역사명", "구분"], value_vars=slot_cols,
                   var_name="time_slot_raw", value_name="count")
        m["hour"] = m.time_slot_raw.str[:2].astype(int).astype("Int64")
        m["time_slot"] = m.hour.map(lambda h: f"{h:02d}-{h + 1:02d}")
        m["direction"] = m["구분"].map({"순승차": "boarding_count", "순하차": "alighting_count"})
        m["count_definition"] = "순승차/순하차(9호선 2·3단계 원본 구분)"
        m["source_file"] = nfc(f)
        m = m.rename(columns={"역사명": "station_name_raw"})
        parts.append(m)

    s = pd.concat(parts, ignore_index=True)
    s["count"] = to_num(s["count"])
    s["station_name"] = [SUBWAY_TARGETS[(l, c)] for l, c in zip(s.line, s.station_code)]
    idx = ["date", "hour", "time_slot", "time_slot_raw", "line", "station_name", "station_code", "station_name_raw",
           "count_definition", "source_file"]
    w = wide_by_direction(s, idx)
    order = {"before_06": -1, "after_24": 24}
    w["_o"] = w.time_slot.map(lambda t: order.get(t, int(t[:2]) if t[:2].isdigit() else 99))
    w = w.sort_values(["line", "station_code", "date", "_o"]).drop(columns="_o").reset_index(drop=True)
    w = w[["date", "hour", "time_slot", "time_slot_raw", "line", "station_name", "station_code", "station_name_raw",
           "boarding_count", "alighting_count", "count_definition", "source_file"]]
    log("subway_hourly", rows=len(w), dup_keys=int(w.duplicated(["date", "time_slot", "line", "station_code"]).sum()),
        neg=int(((w.boarding_count < 0) | (w.alighting_count < 0)).sum()),
        na_boarding=int(w.boarding_count.isna().sum()), na_alighting=int(w.alighting_count.isna().sum()))
    return w


# =====================================================================================
# 4. 버스
# =====================================================================================
def load_stop_master() -> pd.DataFrame:
    files = find(RAW / "bus_stop_location", r"서울시버스정류소위치정보\(\d{8}\)\.xlsx")
    frames = []
    for f in files:
        x = pd.read_excel(f, dtype=str)
        ver = re.search(r"\((\d{8})\)", nfc(f)).group(1)
        x = x.rename(columns={"NODE_ID": "stop_id", "ARS_ID": "ars_id", "정류소명": "stop_name",
                              "X좌표": "lon", "Y좌표": "lat", "정류소타입": "stop_type"})
        x["lon"], x["lat"] = to_num(x.lon), to_num(x.lat)
        x["master_version"] = ver
        log("bus_stop_master", **{ver: {"rows": len(x), "dup_stop_id": int(x.stop_id.duplicated().sum()),
                                        "na_coord": int(x[["lon", "lat"]].isna().any(axis=1).sum())}})
        frames.append(x)
    return pd.concat(frames, ignore_index=True)


def nearby_stops(master: pd.DataFrame) -> pd.DataFrame:
    master = master.copy()
    master["distance_m"] = haversine_m(PARK_LAT, PARK_LON, master.lat, master.lon)
    within = master[master.distance_m <= RADIUS_M]
    versions = within.groupby("stop_id").master_version.agg(lambda s: ",".join(sorted(s)))
    all_versions = master.groupby("stop_id").master_version.agg(lambda s: ",".join(sorted(s)))
    # 좌표/이름은 2025년 중간 시점 버전(20250624) 우선, 없으면 가장 최근 버전
    pref = ["20250624", "20251209", "20241209"]
    within = within.assign(_r=within.master_version.map({v: i for i, v in enumerate(pref)}).fillna(9))
    best = within.sort_values("_r").drop_duplicates("stop_id").drop(columns="_r")
    best["versions_within_radius"] = best.stop_id.map(versions)
    best["versions_present"] = best.stop_id.map(all_versions)
    best = best.sort_values("distance_m").reset_index(drop=True)
    best["radius_m"] = RADIUS_M
    best["park_ref_lat"], best["park_ref_lon"] = PARK_LAT, PARK_LON
    best = best[["stop_id", "ars_id", "stop_name", "lat", "lon", "distance_m", "stop_type", "master_version",
                 "versions_within_radius", "versions_present", "radius_m", "park_ref_lat", "park_ref_lon"]]
    best.to_csv(OUT / "bus_stops_nearby.csv", index=False, encoding="utf-8-sig")
    log("bus_stop_master", nearby_stops=len(best))
    return best


def build_bus(near: pd.DataFrame, master: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    files = find(RAW / "bus_2025", r"2025년_버스노선별_정류장별_시간대별_승하차_인원_정보\(\d\d월\)\.csv")
    ids = set(near.stop_id)
    all_ids = set(master.stop_id)
    frames, info = [], {}
    hdr0 = None
    match_rate = {}
    for f in files:
        b, enc = read_csv_any(f)
        name = nfc(f)
        if hdr0 is None:
            hdr0 = list(b.columns)
        ym = sorted(b["사용년월"].dropna().unique())
        info[name] = {"encoding": enc, "raw_rows": len(b), "raw_cols": b.shape[1], "사용년월": ym,
                      "same_header_as_first": list(b.columns) == hdr0,
                      "dup_route_stop": int(b.duplicated(["사용년월", "노선번호", "표준버스정류장ID"]).sum())}
        sid = b["표준버스정류장ID"].str.strip()
        match_rate[name] = round(float(sid.isin(all_ids).mean()), 4)
        b = b[sid.isin(ids)].copy()
        b["source_file"] = name
        info[name]["nearby_rows"] = len(b)
        frames.append(b)
    log("bus_2025", files=info, stop_id_in_master_rate=match_rate)
    b = pd.concat(frames, ignore_index=True)
    hcols = [c for c in b.columns if re.match(r"^\d+시(승차|하차)총승객수$", c)]
    m = b.melt(id_vars=["사용년월", "노선번호", "노선명", "표준버스정류장ID", "버스정류장ARS번호", "역명", "source_file"],
               value_vars=hcols, var_name="col", value_name="count")
    m["hour"] = m.col.str.extract(r"^(\d+)시")[0].astype(int)
    m["dir"] = np.where(m.col.str.contains("승차"), "boarding_count", "alighting_count")
    m["count"] = to_num(m["count"])
    idx = ["사용년월", "노선번호", "노선명", "표준버스정류장ID", "버스정류장ARS번호", "역명", "source_file", "hour"]
    r = wide_by_direction(m.rename(columns={"dir": "direction"}), idx)
    r = r.rename(columns={"사용년월": "year_month", "노선번호": "route_no", "노선명": "route_name",
                          "표준버스정류장ID": "stop_id", "버스정류장ARS번호": "ars_id", "역명": "stop_name_raw"})
    r["year_month"] = r.year_month.str.strip()
    r["year"] = r.year_month.str[:4].astype(int)
    r["month"] = r.year_month.str[4:6].astype(int)
    r = r[r.year == YEAR]
    r = r[["year_month", "year", "month", "hour", "route_no", "route_name", "stop_id", "ars_id", "stop_name_raw",
           "boarding_count", "alighting_count", "source_file"]].sort_values(["year_month", "stop_id", "route_no", "hour"])
    log("bus_route_hourly", rows=len(r), dup_keys=int(r.duplicated(["year_month", "route_no", "stop_id", "hour"]).sum()),
        na_boarding=int(r.boarding_count.isna().sum()), neg=int(((r.boarding_count < 0) | (r.alighting_count < 0)).sum()))
    r.to_csv(OUT / "bus_route_hourly.csv", index=False, encoding="utf-8-sig")

    s = r.groupby(["year_month", "year", "month", "hour", "stop_id"]).agg(
        boarding_count=("boarding_count", lambda x: x.sum(min_count=1)),
        alighting_count=("alighting_count", lambda x: x.sum(min_count=1)),
        n_routes=("route_no", "nunique"),
        routes=("route_no", lambda x: ",".join(sorted(set(x)))),
    ).reset_index()
    s = s.merge(near[["stop_id", "ars_id", "stop_name", "lat", "lon", "distance_m"]], on="stop_id", how="left")
    s["observation_unit"] = "월(사용년월) x 시간대 x 정류장 (일별 아님)"
    s["source"] = "서울 열린데이터광장 OA-12913 (2025년 월별 CSV)"
    s = s.sort_values(["stop_id", "year_month", "hour"]).reset_index(drop=True)
    log("bus_hourly", rows=len(s), stops=int(s.stop_id.nunique()), months=sorted(s.year_month.unique()),
        nearby_stops_without_ridership=sorted(ids - set(s.stop_id)))
    return s, r


# =====================================================================================
# 5. 결합
# =====================================================================================
def build_subway_master(sub, cal, daily, park) -> pd.DataFrame:
    n0 = len(sub)
    m = sub.merge(cal[["date", "year", "month", "day", "day_of_week", "is_weekend", "is_holiday", "holiday_name"]],
                  on="date", how="left", validate="many_to_one")
    m = m.merge(daily[["date", "is_concert_day", "concert_count", "concert_status", "concert_names",
                       "hours_observed_675"]], on="date", how="left", validate="many_to_one")
    pk = park[["date", "hour", "parking_count", "visitor_count", "temperature_c", "wind_direction_raw",
               "precipitation_mm", "humidity_pct", "concert_names_raw", "concert_audience_count"]].rename(
        columns={"concert_names_raw": "concert_names_at_hour", "concert_audience_count": "concert_audience_at_hour"})
    pk["park_record_found"] = 1
    m = m.merge(pk, on=["date", "hour"], how="left", validate="many_to_one")
    m["park_record_found"] = m.park_record_found.fillna(0).astype(int)
    assert len(m) == n0, "subway master 행 수 변동"
    log("subway_master", rows_before=n0, rows_after=len(m),
        concert_daily_match=round(float(m.concert_status.notna().mean()), 4),
        weather_match_all_rows=round(float(m.park_record_found.mean()), 4),
        weather_match_hourly_slots=round(float(m.loc[m.hour.notna(), "park_record_found"].mean()), 4))
    return m


def build_bus_master(bus, cal, daily) -> pd.DataFrame:
    n0 = len(bus)
    d = cal.merge(daily[["date", "is_concert_day", "concert_count"]], on="date", how="left")
    mon = d.groupby("month").agg(
        days_in_month=("date", "size"),
        weekend_days_in_month=("is_weekend", "sum"),
        holiday_days_in_month=("is_holiday", "sum"),
        concert_days_in_month=("is_concert_day", lambda x: int((x == 1).sum())),
        concert_unknown_days_in_month=("is_concert_day", lambda x: int(x.isna().sum())),
        concert_count_in_month=("concert_count", lambda x: x.sum(min_count=1)),
    ).reset_index()
    m = bus.merge(mon, on="month", how="left", validate="many_to_one")
    assert len(m) == n0, "bus master 행 수 변동"
    log("bus_master", rows_before=n0, rows_after=len(m),
        calendar_match=round(float(m.days_in_month.notna().mean()), 4))
    return m


def main():
    cal = build_calendar()
    df675 = load_675()
    # 공휴일 교차검증: holidays 라이브러리 vs API 675 '휴일' 필드
    h675 = df675.dropna(subset=["holiday_name_675"]).groupby("date").holiday_name_675.first()
    lib = set(cal.loc[cal.is_holiday == 1, "date"])
    log("holidays", api675_dates=[d.strftime("%Y-%m-%d") for d in h675.index],
        lib_not_in_675=[d.strftime("%Y-%m-%d") for d in sorted(lib - set(h675.index))],
        in_675_not_lib=[d.strftime("%Y-%m-%d") for d in sorted(set(h675.index) - lib)])
    cal.to_csv(OUT / "calendar_2025.csv", index=False, encoding="utf-8-sig")

    build_reference_tables()
    sess, daily = build_concerts(df675, cal)
    sess.to_csv(OUT / "concerts_clean.csv", index=False, encoding="utf-8-sig")
    daily.to_csv(OUT / "concerts_daily.csv", index=False, encoding="utf-8-sig")

    park = build_park_hourly(df675, cal)
    park.to_csv(OUT / "park_vehicle_weather_hourly.csv", index=False, encoding="utf-8-sig")

    sub = build_subway()
    sub.to_csv(OUT / "subway_hourly.csv", index=False, encoding="utf-8-sig")

    master = load_stop_master()
    near = nearby_stops(master)
    bus, _ = build_bus(near, master)
    bus.to_csv(OUT / "bus_hourly.csv", index=False, encoding="utf-8-sig")

    sm = build_subway_master(sub, cal, daily, park)
    sm.to_csv(OUT / "exit_on_subway_master.csv", index=False, encoding="utf-8-sig")
    bm = build_bus_master(bus, cal, daily)
    bm.to_csv(OUT / "exit_on_bus_master.csv", index=False, encoding="utf-8-sig")

    (OUT / "_preprocess_stats.json").write_text(json.dumps(STATS, ensure_ascii=False, indent=2, default=str),
                                                encoding="utf-8")
    print(json.dumps(STATS, ensure_ascii=False, indent=1, default=str)[:6000])


if __name__ == "__main__":
    main()
