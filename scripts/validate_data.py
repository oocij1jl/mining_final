"""EXIT ON - 데이터 품질검증 스크립트.

품질검사용 단순 집계만 수행한다(행 수, 컬럼 수, 타입, 기간, 결측, 중복, 비정상값, 결합률, 관측치 수).
분석 통계·상관·비교·시각화는 하지 않는다.

출력: reports/data_quality_report.md, data/processed/_quality_metrics.json
실행: .venv/bin/python scripts/validate_data.py
"""
from __future__ import annotations

import json
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
P = ROOT / "data" / "processed"
REPORT = ROOT / "reports" / "data_quality_report.md"

# 파일별: (중복 판정 키, 날짜 컬럼)
SPECS = {
    "concerts_clean.csv": (["session_id"], "date"),
    "concerts_daily.csv": (["date"], "date"),
    "subway_hourly.csv": (["date", "time_slot", "line", "station_code"], "date"),
    "bus_hourly.csv": (["year_month", "hour", "stop_id"], None),
    "bus_route_hourly.csv": (["year_month", "route_no", "stop_id", "stop_name_raw", "hour"], None),
    "park_vehicle_weather_hourly.csv": (["datetime"], "date"),
    "exit_on_subway_master.csv": (["date", "time_slot", "line", "station_code"], "date"),
    "exit_on_bus_master.csv": (["year_month", "hour", "stop_id"], None),
    "calendar_2025.csv": (["date"], "date"),
    "bus_stops_nearby.csv": (["stop_id"], None),
}

# 명백한 비정상값 규칙(물리적·정의상 불가능한 값만)
RULES = {
    "boarding_count": lambda s: s < 0,
    "alighting_count": lambda s: s < 0,
    "parking_count": lambda s: s < 0,
    "visitor_count": lambda s: s < 0,
    "concert_audience_count": lambda s: s < 0,
    "audience_count": lambda s: s < 0,
    "humidity_pct": lambda s: (s < 0) | (s > 100),
    "precipitation_mm": lambda s: s < 0,
    "temperature_c": lambda s: (s < -40) | (s > 50),
    "hour": lambda s: (s < 0) | (s > 23),
    "distance_m": lambda s: (s < 0) | (s > 1000),
}


def profile(name: str, df: pd.DataFrame) -> dict:
    keys, dcol = SPECS.get(name, ([], None))
    na = df.isna().sum()
    out = {
        "rows": int(len(df)),
        "cols": int(df.shape[1]),
        "dtypes": {c: str(t) for c, t in df.dtypes.items()},
        "missing": {c: {"n": int(na[c]), "rate": round(float(na[c] / len(df)), 4) if len(df) else 0}
                    for c in df.columns if na[c] > 0},
        "duplicate_full_rows": int(df.duplicated().sum()),
        "duplicate_keys": int(df.duplicated(keys).sum()) if keys else None,
        "key": keys,
    }
    if dcol and dcol in df:
        d = pd.to_datetime(df[dcol], errors="coerce")
        out["date_min"], out["date_max"] = str(d.min().date()), str(d.max().date())
        out["date_unparsed"] = int(d.isna().sum())
    elif "year_month" in df:
        out["date_min"], out["date_max"] = str(df.year_month.min()), str(df.year_month.max())
    abn = {}
    for c, f in RULES.items():
        if c in df:
            s = pd.to_numeric(df[c], errors="coerce")
            n = int(f(s).fillna(False).sum())
            abn[c] = n
    out["abnormal"] = abn
    return out


def main():
    M: dict = {"files": {}}
    for name in SPECS:
        f = P / name
        if not f.exists():
            M["files"][name] = {"missing_file": True}
            continue
        df = pd.read_csv(f, dtype={"stop_id": str, "ars_id": str, "station_code": str, "line": str,
                                   "year_month": str, "route_no": str})
        M["files"][name] = profile(name, df)

    sub = pd.read_csv(P / "exit_on_subway_master.csv", dtype={"station_code": str, "line": str})
    bus = pd.read_csv(P / "exit_on_bus_master.csv", dtype={"stop_id": str, "year_month": str})
    park = pd.read_csv(P / "park_vehicle_weather_hourly.csv")
    daily = pd.read_csv(P / "concerts_daily.csv")
    stats = json.loads((P / "_preprocess_stats.json").read_text(encoding="utf-8"))

    M["join"] = {
        "subway_master_rows_before": stats["subway_master"]["rows_before"],
        "subway_master_rows_after": stats["subway_master"]["rows_after"],
        "bus_master_rows_before": stats["bus_master"]["rows_before"],
        "bus_master_rows_after": stats["bus_master"]["rows_after"],
        "subway_concert_daily_match_rate": round(float(sub.concert_status.notna().mean()), 4),
        "subway_concert_known_rate(is_concert_day not NaN)": round(float(sub.is_concert_day.notna().mean()), 4),
        "subway_weather_match_rate_all_rows": round(float(sub.park_record_found.mean()), 4),
        "subway_weather_match_rate_hourly_slots": round(float(sub.loc[sub.hour.notna(), "park_record_found"].mean()), 4),
        "subway_temperature_nonnull_rate": round(float(sub.temperature_c.notna().mean()), 4),
        "bus_calendar_match_rate": round(float(bus.days_in_month.notna().mean()), 4),
    }
    M["subway_obs_per_station"] = (sub.groupby(["line", "station_name", "station_code"]).size()
                                   .rename("rows").reset_index().to_dict("records"))
    M["subway_days_per_station"] = (sub.groupby(["line", "station_code"]).date.nunique()
                                    .rename("days").reset_index().to_dict("records"))
    M["bus_obs_per_stop"] = (bus.groupby(["stop_id", "stop_name"]).agg(rows=("hour", "size"),
                                                                       months=("year_month", "nunique"))
                             .reset_index().to_dict("records"))
    M["concerts_daily_status"] = daily.concert_status.value_counts().to_dict()
    pmiss = park.isna().sum()
    M["park_missing_hours"] = stats["park_vehicle_weather"]["missing_hours"]
    v = park.dropna(subset=["parking_count", "visitor_count"])
    v = v[v.parking_count > 0]
    M["park_visitor_to_parking_ratio_values"] = (v.visitor_count / v.parking_count).round(3).value_counts().head(10).to_dict()
    M["park_wind_direction_raw_range"] = [float(park.wind_direction_raw.min()), float(park.wind_direction_raw.max())]
    (P / "_quality_metrics.json").write_text(json.dumps(M, ensure_ascii=False, indent=2, default=str), encoding="utf-8")
    write_report(M, stats)
    print("quality report ->", REPORT.relative_to(ROOT))


def write_report(M: dict, S: dict) -> None:
    L = ["# 데이터 품질검증 보고서", "",
         "> `scripts/validate_data.py` 가 자동 생성. 품질 판단만 기록하며 교통수요에 대한 해석은 포함하지 않는다.", ""]
    L += ["## 1. 원본 → 정제 행 수", "",
          "| 데이터 | 원본 행 수 | 대상 추출/정제 후 | 비고 |", "|---|---:|---:|---|"]
    s18, s9 = S["subway_1_8"], S["subway_9"]
    f9 = [k for k in s9 if k.endswith("20251231.csv")][0]
    L.append(f"| 지하철 1~8호선 | {s18['raw_rows']:,} | {s18['target_rows']:,} (대상역 승/하차 행) | 빈 행 {s18['empty_rows_removed']}개 제거, 동일 파일 2개 중 1개 사용 |")
    L.append(f"| 지하철 9호선 2·3단계 (2025) | {s9[f9]['raw_rows']:,} | {s9['target_rows'] - s9.get('quarantined_rows', 0):,} | 값이 다른 중복키 {s9.get('quarantined_rows', 0)}행 격리 |")
    L.append(f"| subway_hourly (long) | - | {S['subway_hourly']['rows']:,} | 날짜×시간대×호선×역 |")
    braw = sum(v["raw_rows"] for v in S["bus_2025"]["files"].values())
    bnear = sum(v["nearby_rows"] for v in S["bus_2025"]["files"].values())
    L.append(f"| 버스 2025 (12개월) | {braw:,} | {bnear:,} (반경 1km 정류장) | 노선×정류장×월 |")
    L.append(f"| bus_route_hourly (long) | - | {S['bus_route_hourly']['rows']:,} | 월×노선×정류장×시간 |")
    L.append(f"| bus_hourly | - | {S['bus_hourly']['rows']:,} | 월×정류장×시간 |")
    L.append(f"| API 675 차량·공연·날씨 | {S['api675']['raw_rows']:,} | {S['park_vehicle_weather']['rows']:,} | 기대 {S['park_vehicle_weather']['expected_hours']:,}시간 중 {S['park_vehicle_weather']['missing_hours']}시간 원본 누락 |")
    L.append(f"| API 96 공연정보 | {S['api96']['raw_rows']:,} | {S['api96']['rows']:,} | 2025년 공연 0건(참고용) |")
    L.append(f"| API 353 대관정보 | {S['api353']['raw_rows']:,} | {S['api353']['rows']:,} | 일자 정보 없음(참고용) |")
    L.append(f"| concerts_clean | - | {S['concerts']['sessions']:,} | 공연 {S['concerts']['n_concerts']}개 × 날짜 |")
    L.append("")
    L += ["## 2. 파일별 프로파일", ""]
    for name, p in M["files"].items():
        if p.get("missing_file"):
            L += [f"### {name}", "", "- 파일 없음", ""]
            continue
        L += [f"### {name}", "",
              f"- 행 {p['rows']:,} / 컬럼 {p['cols']}",
              f"- 기간: {p.get('date_min', '-')} ~ {p.get('date_max', '-')}",
              f"- 전체 행 중복: {p['duplicate_full_rows']} / 키{p['key']} 중복: {p['duplicate_keys']}",
              f"- 비정상값(규칙 위반) 건수: {p['abnormal'] or '해당 컬럼 없음'}"]
        if p["missing"]:
            L.append("- 결측: " + ", ".join(f"`{c}` {v['n']:,} ({v['rate']:.2%})" for c, v in p["missing"].items()))
        else:
            L.append("- 결측: 없음")
        L.append("- 타입: " + ", ".join(f"`{c}`:{t}" for c, t in p["dtypes"].items()))
        L.append("")
    j = M["join"]
    L += ["## 3. 결합 검증", "",
          f"- exit_on_subway_master: 결합 전 {j['subway_master_rows_before']:,} → 결합 후 {j['subway_master_rows_after']:,} (행 수 폭증 없음: {j['subway_master_rows_before'] == j['subway_master_rows_after']})",
          f"- exit_on_bus_master: 결합 전 {j['bus_master_rows_before']:,} → 결합 후 {j['bus_master_rows_after']:,} (행 수 폭증 없음: {j['bus_master_rows_before'] == j['bus_master_rows_after']})",
          f"- 공연정보(날짜) 매칭률: {j['subway_concert_daily_match_rate']:.2%} (그중 공연 여부가 확정된 행 비율 {j['subway_concert_known_rate(is_concert_day not NaN)']:.2%})",
          f"- 날씨·차량(시간) 매칭률: 전체 행 {j['subway_weather_match_rate_all_rows']:.2%}, 1시간 단위 시간대 행 {j['subway_weather_match_rate_hourly_slots']:.2%}",
          f"- 기온 값 존재율(지하철 마스터): {j['subway_temperature_nonnull_rate']:.2%}",
          f"- 버스 마스터 월별 달력 매칭률: {j['bus_calendar_match_rate']:.2%}", "",
          "## 4. 관측치 수", "", "### 지하철 역별", "", "| 호선 | 역 | 역번호 | 행 수 |", "|---|---|---|---:|"]
    for r in M["subway_obs_per_station"]:
        L.append(f"| {r['line']} | {r['station_name']} | {r['station_code']} | {r['rows']:,} |")
    L += ["", "### 버스 정류장별 (월×시간 행 수)", "", "| 정류장ID | 정류장명 | 행 수 | 개월 수 |", "|---|---|---:|---:|"]
    for r in M["bus_obs_per_stop"]:
        L.append(f"| {r['stop_id']} | {r['stop_name']} | {r['rows']:,} | {r['months']} |")
    L += ["", f"- 반경 1km 이내지만 2025년 승하차 기록이 없는 정류장: {S['bus_hourly']['nearby_stops_without_ridership']}", "",
          "## 5. 공연 날짜 상태", "", f"- {M['concerts_daily_status']}",
          "  - `unknown_partial_coverage`: API 675 의 해당 날짜 24시간 중 일부가 누락되어 공연 기록이 없어도 비공연일로 확정하지 않음", "",
          "## 6. 품질상 판단", "",
          "- 지하철: 대상 4개 역 모두 365일 관측. 9호선 2025-03-21, 2025-06-21 순하차는 원본 중복/날짜 라벨 문제로 결측(격리 파일 참고).",
          "- 지하철 1~8호선은 `06시이전`, `24시이후` 구간이 1시간 단위가 아니므로 `hour` 결측, `time_slot` 으로 보존. 9호선과 시간대 체계가 다름.",
          f"- 차량·날씨(API 675): 원본에서 {M['park_missing_hours']}시간 누락(특히 2025-11월 중후반, 12월 일부). 강수량 공백은 원본 공백이며 0 으로 대체하지 않음.",
          f"- `wind_direction_raw` 값 범위 {M['park_wind_direction_raw_range']} — 원본 라벨은 '풍향'이나 각도(0~360) 범위가 아님. 의미 확인 필요.",
          f"- 방문객/주차대수 비율 상위 값: {M['park_visitor_to_parking_ratio_values']} — `visitor_count` 는 주차대수에 고정 배수를 곱한 값으로 보임(원본 산식 미공개).",
          "- 버스: 원본이 **월 단위 합계**(사용년월)이므로 일별·공연일별 결합 불가. 날씨는 시간 단위가 맞지 않아 버스 마스터에 결합하지 않음.",
          "- 공연 장소: API 675 는 장소 미제공, API 96/353 은 2025년 공연과 제목 일치 0건 → `venue` 전부 결측.",
          ""]
    REPORT.parent.mkdir(exist_ok=True)
    REPORT.write_text("\n".join(L), encoding="utf-8")


if __name__ == "__main__":
    main()
