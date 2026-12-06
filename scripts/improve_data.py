"""EXIT ON - 기존 정제 결과의 품질 개선 및 추가 전처리 (2차 작업).

기존 data/processed 의 파일은 읽기만 하고 덮어쓰지 않는다. 결과는 새 파일명으로 저장한다.

입력
  - data/processed/{subway_hourly, concerts_clean, concerts_daily, park_vehicle_weather_hourly,
                    calendar_2025, exit_on_bus_master, bus_route_hourly, bus_hourly,
                    _park_missing_hours, _quarantine_subway9_duplicates}.csv
  - data/raw/api/675_xml/*.xml (원본 재검증)
  - data/raw/kspo_event_schedule/eventInfoListAjax_YYYYMM.json
      한국체육산업개발(KSPO&CO) 올림픽공원 공식 누리집 '공연/행사 일정안내'가 사용하는 목록 데이터
      (https://www.ksponco.or.kr/olympicpark/eventInfo/eventInfoList?mid=a20301010100 →
       POST /olympicpark/eventInfo/eventInfoListAjax.es {"nowYM": "YYYYMM", "plcCd": ""})
출력(모두 신규 파일)
  - data/processed/kspo_events_2025.csv, kspo_event_dates_2025.csv
  - data/processed/concerts_daily_enhanced.csv, concerts_enhanced.csv
  - data/processed/park_observation_coverage.csv
  - data/processed/subway_common_hours.csv
  - data/processed/bus_monthly_ready.csv
  - data/processed/exit_on_subway_ready.csv
  - data/processed/subway9_duplicate_verification.csv, concert_name_verification.csv
  - data/processed/_improve_stats.json

원칙: 결측 대체 금지, 공식 근거가 있는 경우에만 보완, 미등록을 미개최 증거로 쓰지 않음, 분석·모델링 금지.
실행: .venv/bin/python scripts/improve_data.py
"""
from __future__ import annotations

import difflib
import glob
import json
import re
import unicodedata
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
P = ROOT / "data" / "processed"
KSPO_DIR = RAW / "kspo_event_schedule"
KSPO_SRC = "KSPO&CO 올림픽공원 누리집 공연/행사 일정안내 (eventInfoListAjax.es)"
LONG_RUN_DAYS = 14        # 이보다 긴 기간 행사(장기 뮤지컬 등)는 날짜별 개최를 특정할 수 없어 검증에 사용하지 않음
CONCERT_WINDOW = range(9, 24)  # API 675 에서 공연명이 기록된 적이 있는 시간대(9~23시) — 정보 제공용
MATCH_THRESHOLD = 0.9
S: dict = {}

KO_WD = "월화수목금토일"


def log(k, **kv):
    S.setdefault(k, {}).update(kv)


def rd(name, **kw):
    return pd.read_csv(P / name, **kw)


def tkey(s: str) -> str:
    s = unicodedata.normalize("NFKC", str(s))
    return re.sub(r"[\s\W_]+", "", s).lower()


# =====================================================================================
# A. KSPO 공식 일정
# =====================================================================================
def load_kspo_events() -> pd.DataFrame:
    rows = []
    files = sorted(KSPO_DIR.glob("eventInfoListAjax_*.json"))
    for f in files:
        data = json.loads(f.read_text(encoding="utf-8"))
        for part_no, part in enumerate(data):
            for it in part:
                it = dict(it)
                it["_file"] = f.name
                rows.append(it)
    raw = pd.DataFrame(rows)
    log("kspo", files=[f.name for f in files], raw_rows=len(raw), unique_evt=int(raw.evtSeq.nunique()),
        collected_at=(KSPO_DIR / "_collected_at.txt").read_text().strip()
        if (KSPO_DIR / "_collected_at.txt").exists() else None)
    files_of = raw.groupby("evtSeq")["_file"].agg(lambda s: ",".join(sorted(set(s))))
    e = raw.drop_duplicates("evtSeq").copy()
    e["source_files"] = e.evtSeq.map(files_of)
    e = e.rename(columns={"evtSeq": "evt_seq", "beginDt": "begin_date", "endDt": "end_date", "tm": "time_text",
                          "plc": "venue_raw", "plcCd": "venue_code", "ndTm": "duration_text", "spns": "organizer",
                          "regDate": "reg_date", "delYn": "del_yn"})
    for c in ["title", "time_text", "venue_raw", "venue_code"]:
        e[c] = e[c].astype("string").str.replace("​", "", regex=False).str.strip()
    e["begin_date"] = pd.to_datetime(e.begin_date)
    e["end_date"] = pd.to_datetime(e.end_date)
    e = e[(e.end_date >= "2025-01-01") & (e.begin_date <= "2025-12-31")]
    e["span_days"] = (e.end_date - e.begin_date).dt.days + 1
    e["long_run"] = (e.span_days > LONG_RUN_DAYS).astype(int)
    e = e[["evt_seq", "title", "begin_date", "end_date", "span_days", "long_run", "time_text", "venue_raw",
           "venue_code", "duration_text", "organizer", "reg_date", "del_yn", "source_files"]].sort_values(
        ["begin_date", "evt_seq"]).reset_index(drop=True)
    e["source"] = KSPO_SRC
    log("kspo", events_overlapping_2025=len(e), long_run_events=int(e.long_run.sum()),
        del_yn=e.del_yn.value_counts().to_dict())
    return e


def _mk_date(y, m, d):
    try:
        return pd.Timestamp(year=int(y), month=int(m), day=int(d))
    except ValueError:
        return None


MD_PAT = r"(\d{1,2})\s*월\s*(\d{1,2})\s*일"
DOT_PAT = r"(?<!\d)(\d{1,2})\s*[./]\s*(\d{1,2})\s*\("
DAY_ONLY_PAT = r"(?<![\d월./])(\d{1,2})\s*일\s*\("
WD_AFTER_DATE = r"\s*\([월화수목금토일]\)"


def _date_spans(text: str, b: pd.Timestamp, e: pd.Timestamp):
    """(시작위치, 끝위치, 날짜) 목록. 'M월 D일', 'M.D(', 그리고 앞선 월을 이어받는 'D일(' 형식."""
    text = text or ""
    spans = []
    for pat in (MD_PAT, DOT_PAT):
        for m in re.finditer(pat, text):
            spans.append((m.start(), m.end(), int(m.group(1)), int(m.group(2))))
    for m in re.finditer(DAY_ONLY_PAT, text):
        if any(st <= m.start() < en for st, en, _, _ in spans):
            continue
        prev = [x for x in spans if x[1] <= m.start()]
        if not prev:
            continue
        mo = max(prev, key=lambda x: x[1])[2]
        spans.append((m.start(), m.end() - 1, mo, int(m.group(1))))
    out = []
    for st, en, mo, d in spans:
        y = b.year + (1 if mo < b.month else 0)
        dt = _mk_date(y, mo, d)
        if dt is not None and b <= dt <= e:
            w = re.match(WD_AFTER_DATE, text[en:])
            out.append((st, en + (w.end() if w else 0), dt))
    return sorted(set(out))


def date_mentions(text: str, b: pd.Timestamp, e: pd.Timestamp) -> list[tuple[int, pd.Timestamp]]:
    """시간 안내문에 명시된 날짜(행사 공식 기간 안의 날짜만)와 그 위치. 연도는 시작일 기준."""
    return [(st, dt) for st, _, dt in _date_spans(text, b, e)]


WD_PAT = (r"(?<![가-힣\d])\(?((?:[월화수목금토일](?:요일)?\s*[,·/]\s*)*[월화수목금토일])(?:요일)?\)?"
          r"\s*(?=오후|오전|저녁|낮|\d)")


def weekday_mentions(text: str, b=None, e=None) -> list[tuple[int, int]]:
    """'토 오후 6시', '금, 토, 일 오후 5시', '(토) 오후 6시', '금요일 오후 8시' 형태의 (위치, 요일번호).
    날짜 바로 뒤의 '(요일)'은 날짜 표기의 일부이므로 제외(마스킹)."""
    text = text or ""
    if b is not None:
        for st, en, _ in _date_spans(text, b, e):
            text = text[:st] + " " * (en - st) + text[en:]
    out = []
    for m in re.finditer(WD_PAT, text):
        for ch in re.findall(r"[월화수목금토일]", m.group(1)):
            out.append((m.start(), KO_WD.index(ch)))
    return sorted(out)


def event_dates(row) -> list[tuple[pd.Timestamp, str]]:
    if row.long_run:
        return []
    b, e, tm = row.begin_date, row.end_date, row.time_text or ""
    found = {}
    for _, dt in date_mentions(tm, b, e):
        found.setdefault(dt, "explicit_date_in_time_text")
    for dt in (b, e):
        found.setdefault(dt, "begin_or_end_date")
    explicit = date_mentions(tm, b, e)
    wds = {w for _, w in weekday_mentions(tm, b, e)}
    # 요일 일정은 날짜가 따로 열거되지 않았거나 'A ~ B' 범위 표기일 때만 기간 내 날짜로 펼침
    if wds and (not explicit or "~" in tm):
        for dt in pd.date_range(b, e):
            if dt.dayofweek in wds:
                found.setdefault(dt, "weekday_schedule_in_time_text")
    return sorted(found.items())


TIME_PATTERNS = [
    (r"(오후|오전|저녁|낮)\s*(\d{1,2})\s*시(?:\s*(\d{1,2})\s*분)?", "ko_ampm"),
    (r"(?<!\d)(\d{1,2}):(\d{2})(?::\d{2})?\s*(PM|AM|pm|am)?", "colon"),
    (r"(?<![\d.:])(\d{1,2})\s*(PM|AM|pm|am)", "en_ampm"),
    (r"(?<![\d.:])(\d{1,2})\s*시(?:\s*(\d{1,2})\s*분)?", "ko_24h"),
]


def first_time(seg: str):
    """구간 문자열에서 가장 앞에 나오는 시각(HH:MM). 오전/오후 표기가 없고 9시 미만이면 해석을 보류(None)."""
    cands = []
    for pat, kind in TIME_PATTERNS:
        for m in re.finditer(pat, seg or ""):
            g = m.groups()
            if kind == "ko_ampm":
                h, mi = int(g[1]), int(g[2] or 0)
                if g[0] in ("오후", "저녁") and h < 12:
                    h += 12
            elif kind == "colon":
                h, mi = int(g[0]), int(g[1])
                if g[2] and g[2].lower() == "pm" and h < 12:
                    h += 12
                elif not g[2] and h < 9:
                    continue
            elif kind == "en_ampm":
                h, mi = int(g[0]), 0
                if g[1].lower() == "pm" and h < 12:
                    h += 12
            else:
                h, mi = int(g[0]), int(g[1] or 0)
                if h < 9:
                    continue
            if 0 <= h <= 23 and 0 <= mi <= 59:
                cands.append((m.start(), f"{h:02d}:{mi:02d}"))
    return min(cands)[1] if cands else None


def start_time_for_date(row, dt: pd.Timestamp):
    """해당 날짜의 공식 시작 시각. 날짜·요일 언급 구간에서만 추출하고, 근거가 불명확하면 None."""
    tm = row.time_text or ""
    dm = date_mentions(tm, row.begin_date, row.end_date)
    wm = weekday_mentions(tm, row.begin_date, row.end_date)
    marks = sorted([(p, ("d", d)) for p, d in dm] + [(p, ("w", w)) for p, w in wm])
    # 1) 날짜가 명시된 구간 (다음 날짜/요일 언급 전까지)
    for i, (p, (kind, v)) in enumerate(marks):
        if kind == "d" and v == dt:
            end = next((q for q, _ in marks[i + 1:] if q > p), len(tm))
            # 'A일 ~ B일' 처럼 시각 없이 날짜만 이어지면 건너뜀
            t = first_time(tm[p:end])
            if t:
                return t, "time_after_date_mention"
    # 2) 요일 일정 구간
    for i, (p, (kind, v)) in enumerate(marks):
        if kind == "w" and v == dt.dayofweek:
            end = next((q for q, _ in marks[i + 1:] if q > p), len(tm))
            t = first_time(tm[p:end])
            if t:
                return t, "time_after_weekday_mention"
    # 3) 하루짜리 행사이고 안내문 전체에서 시각이 하나로 정해지는 경우
    if row.span_days == 1:
        t = first_time(tm)
        if t:
            return t, "single_day_event_first_time"
    return None, None


def build_event_dates(ev: pd.DataFrame) -> pd.DataFrame:
    rows = []
    for _, r in ev.iterrows():
        for dt, basis in event_dates(r):
            if not (pd.Timestamp("2025-01-01") <= dt <= pd.Timestamp("2025-12-31")):
                continue
            t, tb = start_time_for_date(r, dt)
            rows.append({"evt_seq": r.evt_seq, "date": dt, "title": r.title, "venue_raw": r.venue_raw,
                         "venue_code": r.venue_code, "date_basis": basis, "official_start_time": t,
                         "start_time_basis": tb, "time_text": r.time_text, "source": KSPO_SRC})
    d = pd.DataFrame(rows).sort_values(["date", "evt_seq"]).reset_index(drop=True)
    log("kspo", event_date_rows=len(d), date_basis=d.date_basis.value_counts().to_dict(),
        start_time_found=int(d.official_start_time.notna().sum()))
    return d


def match_concerts(cc: pd.DataFrame, ev: pd.DataFrame) -> pd.DataFrame:
    """API 675 공연명 ↔ 공식 일정 행사. 날짜가 행사 기간과 겹치는 후보 중 제목 유사도 최고값."""
    ev = ev.assign(k=ev.title.map(tkey))
    out = []
    for cid, g in cc.groupby("concert_id"):
        name = g.concert_name.iloc[0]
        k = tkey(name)
        best = (0.0, None)
        for _, x in ev.iterrows():
            if not ((g.date >= x.begin_date) & (g.date <= x.end_date)).any():
                continue
            s = difflib.SequenceMatcher(None, k, x.k).ratio()
            if k and (k in x.k or x.k in k):
                s = max(s, 0.95)
            if s > best[0]:
                best = (s, x.evt_seq)
        out.append({"concert_id": cid, "concert_name": name, "match_score": round(best[0], 4),
                    "evt_seq": best[1] if best[0] >= MATCH_THRESHOLD else None})
    m = pd.DataFrame(out)
    log("concert_match", concerts=len(m), matched=int(m.evt_seq.notna().sum()),
        unmatched=m.loc[m.evt_seq.isna(), "concert_name"].tolist())
    return m


# =====================================================================================
# B. 공연 날짜 보완
# =====================================================================================
def build_concerts_enhanced(cc, ev, ed, match):
    e = cc.merge(match[["concert_id", "evt_seq", "match_score"]], on="concert_id", how="left")
    e = e.merge(ev[["evt_seq", "title", "venue_raw", "venue_code", "time_text", "begin_date", "end_date"]].rename(
        columns={"title": "official_title", "venue_raw": "official_venue", "venue_code": "official_venue_code",
                 "time_text": "official_time_text", "begin_date": "official_begin_date",
                 "end_date": "official_end_date"}), on="evt_seq", how="left", validate="many_to_one")
    e = e.merge(ed[["evt_seq", "date", "official_start_time", "start_time_basis", "date_basis"]].rename(
        columns={"date_basis": "official_date_basis"}), on=["evt_seq", "date"], how="left", validate="many_to_one")
    e["official_date_listed"] = e.official_date_basis.notna().astype(int)
    e["venue_enhanced"] = e.official_venue
    e["venue_enhanced_source"] = np.where(e.official_venue.notna(), KSPO_SRC, None)
    log("concerts_enhanced", rows=len(e), venue_filled=int(e.venue_enhanced.notna().sum()),
        start_time_filled=int(e.official_start_time.notna().sum()),
        sessions_date_listed_in_official=int(e.official_date_listed.sum()))
    cols = list(cc.columns) + ["evt_seq", "match_score", "official_title", "official_venue", "official_venue_code",
                               "official_begin_date", "official_end_date", "official_time_text",
                               "official_date_listed", "official_date_basis", "official_start_time",
                               "start_time_basis", "venue_enhanced", "venue_enhanced_source"]
    return e[cols]


def parser_check(cc, ed, match, daily):
    """공식 일정 날짜 파서의 일치도(품질 확인용): 675 공연과 매칭된 행사에 대해, 675 가 24시간 모두 관측된 날만 비교."""
    full = set(pd.to_datetime(daily.loc[daily.hours_observed_675 == 24, "date"]))
    m = match.dropna(subset=["evt_seq"])
    a = cc.merge(m[["concert_id", "evt_seq"]], on="concert_id")[["evt_seq", "date"]].drop_duplicates()
    b = ed[ed.evt_seq.isin(m.evt_seq)][["evt_seq", "date"]].drop_duplicates()
    a = a[a.date.isin(full)]
    b = b[b.date.isin(full)]
    A = set(map(tuple, a.values))
    B = set(map(tuple, b.values))
    log("parser_check", n_675_event_dates=len(A), n_official_event_dates=len(B), both=len(A & B),
        only_675=len(A - B), only_official=len(B - A),
        only_official_examples=[(int(x), str(d.date())) for x, d in sorted(B - A)[:15]],
        only_675_examples=[(int(x), str(d.date())) for x, d in sorted(A - B)[:15]])


def build_daily_enhanced(daily, ed, matched_codes):
    miss = rd("_park_missing_hours.csv", parse_dates=["missing_datetime"])
    miss["date"] = miss.missing_datetime.dt.normalize()
    miss["hour"] = miss.missing_datetime.dt.hour
    mh = miss.groupby("date").hour.agg(lambda s: ",".join(map(str, sorted(s)))).rename("missing_hours_675")
    mw = miss[miss.hour.isin(CONCERT_WINDOW)].groupby("date").hour.size().rename("missing_hours_in_9_23")

    comp = ed[ed.venue_code.isin(matched_codes)]
    off = comp.groupby("date").agg(official_event_count=("evt_seq", "nunique"),
                                   official_evt_seqs=("evt_seq", lambda s: ",".join(map(str, sorted(set(s))))),
                                   official_events=("title", lambda s: " | ".join(sorted(set(s)))),
                                   official_date_basis=("date_basis", lambda s: ",".join(sorted(set(s))))).reset_index()

    d = daily.copy()
    d["date"] = pd.to_datetime(d.date)
    d = d.merge(mh, on="date", how="left").merge(mw, on="date", how="left").merge(off, on="date", how="left")
    d["missing_hours_in_9_23"] = d.missing_hours_in_9_23.fillna(0).astype(int)
    d["official_event_count"] = d.official_event_count.fillna(0).astype(int)

    d["is_concert_day_original"] = d.is_concert_day
    d["concert_count_original"] = d.concert_count
    d["concert_status_original"] = d.concert_status
    enh, cnt, st, src, note, lb, conflict = [], [], [], [], [], [], []
    for _, r in d.iterrows():
        has_off = r.official_event_count > 0
        if r.concert_status == "concert_recorded":
            enh.append(1); cnt.append(r.concert_count); st.append("concert_recorded")
            src.append("KCISA OpenAPI 675" + (f"; {KSPO_SRC}" if has_off else ""))
            note.append("API 675 공연 기록" + (f" / 공식 일정 행사 {r.official_event_count}건 동일일 등재" if has_off else " / 공식 일정 동일일 등재 없음"))
            lb.append(int(r.missing_hours_in_9_23 > 0)); conflict.append(0)
        elif r.concert_status == "no_concert_full_coverage":
            enh.append(0); cnt.append(0); st.append("no_concert_full_coverage")
            src.append("KCISA OpenAPI 675")
            note.append("API 675 24시간 관측, 공연 기록 없음" + (f" / 단, 공식 일정에 행사 {r.official_event_count}건 등재(불일치, 값은 변경하지 않음)" if has_off else ""))
            lb.append(0); conflict.append(int(has_off))
        else:  # unknown_partial_coverage
            if has_off:
                enh.append(1); cnt.append(r.official_event_count); st.append("concert_confirmed_official_schedule")
                src.append(KSPO_SRC)
                note.append(f"API 675 관측 {r.hours_observed_675}/24시간·공연 기록 없음 → 공식 일정에 해당 날짜 개최 등재"
                            f"(근거: {r.official_date_basis}). 건수는 공식 일정 등재 건수(하한)")
                lb.append(1); conflict.append(0)
            else:
                enh.append(np.nan); cnt.append(np.nan); st.append("unknown_partial_coverage")
                src.append(f"KCISA OpenAPI 675; {KSPO_SRC} (확인 결과 등재 없음)")
                note.append(f"API 675 관측 {r.hours_observed_675}/24시간(9~23시 누락 {r.missing_hours_in_9_23}시간)·"
                            "공식 일정에 해당 날짜 행사 없음. 미등록은 미개최 근거가 아니므로 미확정 유지")
                lb.append(np.nan); conflict.append(0)
    d["is_concert_day_enhanced"] = enh
    d["concert_count_enhanced"] = cnt
    d["concert_status_enhanced"] = st
    d["concert_count_is_lower_bound"] = lb
    d["official_schedule_conflict"] = conflict
    d["verification_source"] = src
    d["verification_note"] = note
    out = d[["date", "year", "month", "day", "day_of_week", "is_weekend", "is_holiday",
             "is_concert_day_original", "is_concert_day_enhanced", "concert_count_original", "concert_count_enhanced",
             "concert_count_is_lower_bound", "concert_status_original", "concert_status_enhanced",
             "hours_observed_675", "missing_hours_675", "missing_hours_in_9_23", "concert_names",
             "official_event_count", "official_evt_seqs", "official_events", "official_date_basis",
             "official_schedule_conflict", "verification_source", "verification_note"]]
    log("concerts_daily_enhanced", rows=len(out),
        status_original=out.concert_status_original.value_counts().to_dict(),
        status_enhanced=out.concert_status_enhanced.value_counts().to_dict(),
        changed_dates=out.loc[out.concert_status_original != out.concert_status_enhanced, "date"].dt.strftime("%Y-%m-%d").tolist(),
        still_unknown=out.loc[out.concert_status_enhanced == "unknown_partial_coverage", "date"].dt.strftime("%Y-%m-%d").tolist(),
        full_coverage_conflicts=out.loc[out.official_schedule_conflict == 1, "date"].dt.strftime("%Y-%m-%d").tolist(),
        recorded_without_official=int(((out.concert_status_original == "concert_recorded") & (out.official_event_count == 0)).sum()))
    return out


# =====================================================================================
# C. API 675 재검증 + 관측 커버리지
# =====================================================================================
def verify_675():
    rows, pages = [], []
    for f in sorted(glob.glob(str(RAW / "api" / "675_xml" / "page_*.xml"))):
        root = ET.parse(f).getroot()
        items = root.findall("body/items/item")
        pages.append({"file": Path(f).name, "pageNo": root.findtext("body/pageNo"),
                      "resultCode": root.findtext("header/resultCode"), "items": len(items),
                      "totalCount": root.findtext("body/totalCount")})
        rows += [{c.tag: c.text for c in it} for it in items]
    df = pd.DataFrame(rows)
    df["local_id"] = df.LOCAL_ID.astype(int)
    df["ts"] = pd.to_datetime(df.ISSUED_DATE, errors="coerce")
    s = df.sort_values("ts")
    full = pd.date_range("2025-01-01", "2025-12-31 23:00", freq="h")
    log("api675_verify", pages=pages, records=len(df), unique_local_id=int(df.local_id.nunique()),
        local_id_min=int(df.local_id.min()), local_id_max=int(df.local_id.max()),
        local_id_contiguous=bool(df.local_id.max() - df.local_id.min() + 1 == df.local_id.nunique()),
        local_id_increasing_with_time=bool((s.local_id.diff().dropna() > 0).all()),
        unparsed_issued_date=int(df.ts.isna().sum()), non_hourly=int((df.ts.dt.minute != 0).sum()),
        duplicate_datetime=int(df.ts.duplicated().sum()), missing_hours=int(len(full.difference(df.ts))),
        collected_date_values=df.COLLECTED_DATE.str[:10].value_counts().to_dict(),
        api_recheck="2026-12-06 numOfRows=1 재호출: resultCode 0000, totalCount 7803 (신규 레코드 없음)",
        collection_log=json.loads((RAW / "collection_log.json").read_text(encoding="utf-8")).get("675_xml"))
    return df


def build_coverage(park, daily_enh, ed_dates):
    full = pd.DataFrame({"datetime": pd.date_range("2025-01-01", "2025-12-31 23:00", freq="h")})
    full["date"] = full.datetime.dt.normalize()
    full["hour"] = full.datetime.dt.hour
    p = park.copy()
    p["datetime"] = pd.to_datetime(p.datetime)
    c = full.merge(p[["datetime", "local_id_675", "parking_count", "visitor_count", "temperature_c", "humidity_pct",
                      "precipitation_mm", "wind_direction_raw", "concert_names_raw"]], on="datetime", how="left",
                   validate="one_to_one")
    c["api675_observed"] = c.local_id_675.notna().astype(int)
    c["vehicle_data_present"] = c.parking_count.notna().astype(int)
    c["visitor_data_present"] = c.visitor_count.notna().astype(int)
    c["temperature_present"] = c.temperature_c.notna().astype(int)
    c["humidity_present"] = c.humidity_pct.notna().astype(int)
    c["wind_raw_present"] = c.wind_direction_raw.notna().astype(int)
    c["precipitation_value_present"] = c.precipitation_mm.notna().astype(int)
    c["concert_info_675"] = np.select([c.api675_observed == 0, c.concert_names_raw.notna()],
                                      ["not_observed", "concert_recorded"], "no_concert_recorded")
    d = daily_enh[["date", "concert_status_enhanced", "official_event_count"]].copy()
    d["date"] = pd.to_datetime(d.date)
    c = c.merge(d, on="date", how="left", validate="many_to_one").rename(
        columns={"concert_status_enhanced": "concert_day_status_enhanced",
                 "official_event_count": "official_events_on_date"})
    c["supplementary_source"] = np.where(c.official_events_on_date > 0, f"{KSPO_SRC} (날짜 단위 공연 일정)", None)
    c["recovered_record"] = 0
    c["recovery_note"] = np.where(c.api675_observed == 0,
                                  "API 675 재확인(2026-12-06) totalCount 7803·LOCAL_ID 1~7803 연속 → 원천 미제공, 결측 유지", None)
    out = c[["datetime", "date", "hour", "api675_observed", "local_id_675", "vehicle_data_present",
             "visitor_data_present", "temperature_present", "humidity_present", "wind_raw_present",
             "precipitation_value_present", "concert_info_675", "concert_day_status_enhanced",
             "official_events_on_date", "supplementary_source", "recovered_record", "recovery_note"]]
    log("coverage", rows=len(out), observed=int(out.api675_observed.sum()),
        not_observed=int((out.api675_observed == 0).sum()), recovered=0,
        precipitation_blank_among_observed=int(((out.api675_observed == 1) & (out.precipitation_value_present == 0)).sum()))
    return out


# =====================================================================================
# D. 지하철 공통 시간대
# =====================================================================================
def build_subway_common(sub):
    n0 = len(sub)
    sub = sub.copy()
    c = sub[sub.hour.between(6, 23)].copy()
    c["hour"] = c.hour.astype(int)
    c = c[["date", "hour", "line", "station_name", "station_code", "boarding_count", "alighting_count",
           "count_definition", "source_file"]].sort_values(["line", "station_code", "date", "hour"]).reset_index(drop=True)
    key = ["date", "line", "station_code", "hour"]
    # 값 보존 검증: 원본 정제본과 키로 다시 붙여 비교
    ref = sub[sub.hour.between(6, 23)].assign(hour=lambda x: x.hour.astype(int))[key + ["boarding_count", "alighting_count"]]
    cmp_ = c.merge(ref, on=key, suffixes=("", "_ref"), validate="one_to_one")
    same_b = ((cmp_.boarding_count == cmp_.boarding_count_ref) | (cmp_.boarding_count.isna() & cmp_.boarding_count_ref.isna())).all()
    same_a = ((cmp_.alighting_count == cmp_.alighting_count_ref) | (cmp_.alighting_count.isna() & cmp_.alighting_count_ref.isna())).all()
    days = c.groupby(["line", "station_code"]).date.nunique()
    log("subway_common_hours", source_rows=n0, excluded_rows=int(n0 - len(c)),
        excluded_slots=sub.loc[~sub.hour.between(6, 23), "time_slot"].value_counts(dropna=False).to_dict(),
        rows=len(c), hour_min=int(c.hour.min()), hour_max=int(c.hour.max()), dup_keys=int(c.duplicated(key).sum()),
        values_identical_boarding=bool(same_b), values_identical_alighting=bool(same_a),
        na_boarding=int(c.boarding_count.isna().sum()), na_alighting=int(c.alighting_count.isna().sum()),
        na_alighting_in_source_same_hours=int(ref.alighting_count.isna().sum()),
        days_per_station={f"{l}-{s}": int(v) for (l, s), v in days.items()},
        date_min=str(c.date.min()), date_max=str(c.date.max()), rows_per_station=c.groupby("station_code").size().to_dict())
    return c


# =====================================================================================
# E. 버스 월별 분석용
# =====================================================================================
def build_bus_ready(bm, daily_enh):
    d = daily_enh.copy()
    d["date"] = pd.to_datetime(d.date)
    mon = d.groupby("month").agg(
        concert_days_in_month_enhanced=("is_concert_day_enhanced", lambda x: int((x == 1).sum())),
        concert_unknown_days_in_month_enhanced=("is_concert_day_enhanced", lambda x: int(x.isna().sum())),
        no_concert_confirmed_days_in_month=("is_concert_day_enhanced", lambda x: int((x == 0).sum())),
    ).reset_index()
    n0 = len(bm)
    b = bm.merge(mon, on="month", how="left", validate="many_to_one")
    assert len(b) == n0
    b = b[["year_month", "year", "month", "hour", "stop_id", "ars_id", "stop_name", "lat", "lon", "distance_m",
           "boarding_count", "alighting_count", "n_routes", "routes", "days_in_month", "weekend_days_in_month",
           "holiday_days_in_month", "concert_days_in_month", "concert_unknown_days_in_month",
           "concert_days_in_month_enhanced", "concert_unknown_days_in_month_enhanced",
           "no_concert_confirmed_days_in_month", "observation_unit", "source"]]
    # 집계 보존 검증
    r = rd("bus_route_hourly.csv", dtype={"stop_id": str, "year_month": str, "route_no": str})
    rs = r.groupby(["year_month", "stop_id", "hour"])[["boarding_count", "alighting_count"]].sum(min_count=1).reset_index()
    chk = b.merge(rs, on=["year_month", "stop_id", "hour"], suffixes=("", "_route"), how="left", validate="one_to_one")
    bh = rd("bus_hourly.csv", dtype={"stop_id": str, "year_month": str})
    chk2 = b.merge(bh[["year_month", "stop_id", "hour", "boarding_count", "alighting_count"]],
                   on=["year_month", "stop_id", "hour"], suffixes=("", "_bh"), validate="one_to_one")
    ok_month = (b.concert_days_in_month_enhanced + b.concert_unknown_days_in_month_enhanced
                + b.no_concert_confirmed_days_in_month == b.days_in_month).all()
    log("bus_monthly_ready", rows=len(b), source_rows=n0,
        dup_keys=int(b.duplicated(["year_month", "hour", "stop_id"]).sum()),
        equals_route_sum_boarding=bool((chk.boarding_count == chk.boarding_count_route).all()),
        equals_route_sum_alighting=bool((chk.alighting_count == chk.alighting_count_route).all()),
        equals_bus_hourly=bool((chk2.boarding_count == chk2.boarding_count_bh).all()
                               and (chk2.alighting_count == chk2.alighting_count_bh).all()),
        month_day_partition_ok=bool(ok_month),
        unknown_days_by_month=mon.set_index("month").concert_unknown_days_in_month_enhanced.to_dict())
    return b


# =====================================================================================
# F. 9호선 중복 재검증
# =====================================================================================
def verify_subway9():
    q = rd("_quarantine_subway9_duplicates.csv", dtype=str)
    f = [p for p in RAW.iterdir() if "9호선" in unicodedata.normalize("NFC", p.name) and "20251231" in p.name][0]
    raw = pd.read_csv(f, encoding="cp949", dtype=str)
    raw["_seq"] = raw["연번"].astype(int)
    rows = []
    for _, r in q.iterrows():
        seq = int(r["연번"])
        ctx = raw[(raw._seq >= seq - 2) & (raw._seq <= seq + 2)]
        for _, x in ctx.iterrows():
            rows.append({"quarantined_seq": seq, "seq": x._seq, "date": x["날짜"], "line": x["호선"],
                         "station_code": x["역번호"], "station_name": x["역사명"], "direction": x["구분"],
                         "is_quarantined_row": int(x._seq == seq),
                         "row_total": int(pd.to_numeric(x.iloc[6:30]).sum())})
    v = pd.DataFrame(rows)
    # 격리 행 직전 날짜에 '순하차' 행이 있는지
    gaps = []
    for _, r in q.iterrows():
        prev = (pd.Timestamp(r["날짜"]) - pd.Timedelta(days=1)).strftime("%Y-%m-%d")
        has = ((raw["날짜"] == prev) & (raw["역번호"] == r["역번호"]) & (raw["구분"] == "순하차")).any()
        gaps.append({"quarantined_date": r["날짜"], "station_code": r["역번호"], "prev_date": prev,
                     "prev_date_has_alighting_row": bool(has)})
    all_prev = raw.groupby(["날짜", "역번호"])["구분"].nunique()
    log("subway9_verify", quarantined=len(q), prev_date_checks=gaps,
        station_days_missing_a_direction_in_raw=int((all_prev < 2).sum()),
        portal_file_list="OA-22441 페이지(2026-12-06 확인): 2025년 파일은 '…_20251231.csv'(수정일 2026.10.02) 1개뿐, 정정본·정정 공지 없음",
        decision="근거 불충분 → 날짜 수정하지 않고 2025-03-21, 2025-06-21 하차 결측 유지")
    return v


# =====================================================================================
# G. 공연명 검증 (P2-1)
# =====================================================================================
def verify_names(cc, match, ev):
    pre = json.loads((P / "_preprocess_stats.json").read_text(encoding="utf-8"))
    unver = set(pre["concerts"].get("unverified_tokens_single_occurrence", []))
    m = match.merge(ev[["evt_seq", "title"]].rename(columns={"title": "official_title"}), on="evt_seq", how="left")
    m["was_unverified"] = m.concert_name.isin(unver).astype(int)
    m["official_title_has_comma_space"] = m.official_title.fillna("").str.contains(", ").astype(int)
    # 공식 제목 하나에 여러 공연명이 대응되면(=쉼표 공연명 오분리 의심) 표시
    m["n_concerts_same_official_event"] = m.groupby("evt_seq").concert_id.transform("nunique")

    def verdict(r):
        if pd.isna(r.evt_seq):
            return "공식 일정 미매칭 — 판단 보류"
        if r.n_concerts_same_official_event > 1:
            return "동일 공식 행사에 공연명 2개 이상 대응 — 오분리 의심"
        return "공식 일정의 단일 행사와 일치 — 분리 정상"
    m["verdict"] = m.apply(verdict, axis=1)
    log("name_verify", unverified_total=len(unver),
        unverified_confirmed=int(((m.was_unverified == 1) & (m.verdict.str.contains("정상"))).sum()),
        suspected_mis_split=m.loc[m.verdict.str.contains("의심"), "concert_name"].tolist(),
        official_titles_with_comma=m.loc[m.official_title_has_comma_space == 1, "official_title"].unique().tolist(),
        corrections_applied=0)
    return m[["concert_id", "concert_name", "was_unverified", "evt_seq", "official_title", "match_score",
              "official_title_has_comma_space", "n_concerts_same_official_event", "verdict"]]


# =====================================================================================
# H. 분석 준비 데이터
# =====================================================================================
def build_subway_ready(common, cal, daily_enh, park, cov):
    n0 = len(common)
    c = common.copy()
    c["date"] = pd.to_datetime(c.date)
    cal = cal.copy()
    cal["date"] = pd.to_datetime(cal.date)
    m = c.merge(cal[["date", "year", "month", "day", "day_of_week", "day_name", "is_weekend", "is_holiday",
                     "holiday_name"]], on="date", how="left", validate="many_to_one")
    d = daily_enh.copy()
    d["date"] = pd.to_datetime(d.date)
    m = m.merge(d[["date", "is_concert_day_enhanced", "concert_count_enhanced", "concert_count_is_lower_bound",
                   "concert_status_enhanced", "is_concert_day_original", "concert_count_original",
                   "verification_source"]].rename(columns={"verification_source": "concert_verification_source"}),
                on="date", how="left", validate="many_to_one")
    p = park.copy()
    p["date"] = pd.to_datetime(p.date)
    p = p[["date", "hour", "temperature_c", "humidity_pct", "precipitation_mm", "wind_direction_raw",
           "parking_count", "visitor_count", "concert_audience_count", "concert_names_raw"]].rename(columns={
        "temperature_c": "temperature_c_675", "humidity_pct": "humidity_pct_675",
        "precipitation_mm": "precipitation_mm_675", "wind_direction_raw": "wind_direction_raw_675",
        "parking_count": "obs_parking_count_675", "visitor_count": "obs_visitor_count_675",
        "concert_audience_count": "obs_concert_audience_at_hour_675",
        "concert_names_raw": "obs_concert_names_at_hour_675"})
    m = m.merge(p, on=["date", "hour"], how="left", validate="many_to_one")
    cv = cov[["date", "hour", "api675_observed", "precipitation_value_present"]].copy()
    cv["date"] = pd.to_datetime(cv.date)
    m = m.merge(cv, on=["date", "hour"], how="left", validate="many_to_one")
    m["weather_source"] = np.where(m.api675_observed == 1, "KCISA OpenAPI 675 (현장 연계 기상, 관측소 미공개)", None)
    m["subway_source"] = m.source_file
    assert len(m) == n0, "ready 행 수 변동"
    m = m.drop(columns=["source_file"])
    order = ["date", "hour", "line", "station_name", "station_code", "boarding_count", "alighting_count",
             "count_definition", "year", "month", "day", "day_of_week", "day_name", "is_weekend", "is_holiday",
             "holiday_name", "is_concert_day_enhanced", "concert_count_enhanced", "concert_count_is_lower_bound",
             "concert_status_enhanced", "is_concert_day_original", "concert_count_original",
             "temperature_c_675", "humidity_pct_675", "precipitation_mm_675", "wind_direction_raw_675",
             "api675_observed", "precipitation_value_present",
             "obs_parking_count_675", "obs_visitor_count_675", "obs_concert_audience_at_hour_675",
             "obs_concert_names_at_hour_675", "subway_source", "concert_verification_source", "weather_source"]
    m = m[order]
    log("subway_ready", rows_before=n0, rows_after=len(m),
        dup_keys=int(m.duplicated(["date", "line", "station_code", "hour"]).sum()),
        concert_known_rate_original=round(float(m.is_concert_day_original.notna().mean()), 4),
        concert_known_rate_enhanced=round(float(m.is_concert_day_enhanced.notna().mean()), 4),
        weather_match_rate=round(float(m.api675_observed.mean()), 4),
        temperature_nonnull=round(float(m.temperature_c_675.notna().mean()), 4))
    return m


def main():
    cc = rd("concerts_clean.csv", parse_dates=["date"])
    daily = rd("concerts_daily.csv")
    park = rd("park_vehicle_weather_hourly.csv")
    cal = rd("calendar_2025.csv")
    sub = rd("subway_hourly.csv", dtype={"line": str, "station_code": str})
    bm = rd("exit_on_bus_master.csv", dtype={"stop_id": str, "ars_id": str, "year_month": str})

    ev = load_kspo_events()
    ed = build_event_dates(ev)
    ev.to_csv(P / "kspo_events_2025.csv", index=False, encoding="utf-8-sig")
    ed.to_csv(P / "kspo_event_dates_2025.csv", index=False, encoding="utf-8-sig")

    match = match_concerts(cc, ev)
    parser_check(cc, ed, match, daily)
    matched_codes = sorted(set(ev.loc[ev.evt_seq.isin(match.evt_seq.dropna()), "venue_code"]))
    log("concert_match", comparable_venue_codes=matched_codes)

    ce = build_concerts_enhanced(cc, ev, ed, match)
    ce.to_csv(P / "concerts_enhanced.csv", index=False, encoding="utf-8-sig")
    de = build_daily_enhanced(daily, ed, matched_codes)
    de.to_csv(P / "concerts_daily_enhanced.csv", index=False, encoding="utf-8-sig")

    verify_675()
    cov = build_coverage(park, de, ed)
    cov.to_csv(P / "park_observation_coverage.csv", index=False, encoding="utf-8-sig")

    common = build_subway_common(sub)
    common.to_csv(P / "subway_common_hours.csv", index=False, encoding="utf-8-sig")

    br = build_bus_ready(bm, de)
    br.to_csv(P / "bus_monthly_ready.csv", index=False, encoding="utf-8-sig")

    verify_subway9().to_csv(P / "subway9_duplicate_verification.csv", index=False, encoding="utf-8-sig")
    verify_names(cc, match, ev).to_csv(P / "concert_name_verification.csv", index=False, encoding="utf-8-sig")

    ready = build_subway_ready(common, cal, de, park, cov)
    ready.to_csv(P / "exit_on_subway_ready.csv", index=False, encoding="utf-8-sig")

    log("weather_enhancement", status="failed",
        reason="기상청 ASOS 시간자료는 API허브(apihub.kma.go.kr: 401 '유효한 인증키가 아닙니다')와 "
               "공공데이터포털(apis.data.go.kr AsosHourlyInfoService: SERVICE_KEY_IS_NULL) 모두 별도 인증키 필요, "
               "기상자료개방포털 파일 내려받기는 회원 로그인 필요 → 지시에 따라 진행하지 않음",
        output_created=False)
    (P / "_improve_stats.json").write_text(json.dumps(S, ensure_ascii=False, indent=2, default=str), encoding="utf-8")
    print(json.dumps({k: S[k] for k in ["concert_match", "parser_check", "concerts_daily_enhanced",
                                         "concerts_enhanced", "subway_common_hours", "bus_monthly_ready",
                                         "subway_ready", "name_verify"]}, ensure_ascii=False, indent=1, default=str))


if __name__ == "__main__":
    main()
