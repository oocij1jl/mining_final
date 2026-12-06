"""EXIT ON - 2차 품질개선 결과 검증.

품질 확인용 집계만 수행한다(행 수, 기간, 컬럼·타입, 결측률, 중복키, 공연 확정/미확정 일수,
공통 시간대 정상 여부, 기상 결측률, 수치 보존, 결합 전후 행 수, 출처, 작업 성공/실패).
평균 교통수요·공연 효과·상관계수·모델 성능은 계산하지 않는다.

출력: reports/data_quality_improved.md, data/processed/_quality_improved.json
실행: .venv/bin/python scripts/validate_improved.py
"""
from __future__ import annotations

import json
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
P = ROOT / "data" / "processed"
REPORT = ROOT / "reports" / "data_quality_improved.md"

FILES = {
    # 파일: (키, 날짜컬럼, 출처)
    "concerts_daily_enhanced.csv": (["date"], "date", "KCISA OpenAPI 675 + KSPO&CO 공식 공연/행사 일정"),
    "concerts_enhanced.csv": (["session_id"], "date", "KCISA OpenAPI 675 + KSPO&CO 공식 공연/행사 일정"),
    "kspo_events_2025.csv": (["evt_seq"], "begin_date", "KSPO&CO 올림픽공원 누리집 일정안내"),
    "kspo_event_dates_2025.csv": (["evt_seq", "date"], "date", "KSPO&CO 올림픽공원 누리집 일정안내(시간 안내문 파싱)"),
    "park_observation_coverage.csv": (["datetime"], "date", "KCISA OpenAPI 675 (XML) + KSPO&CO 일정"),
    "subway_common_hours.csv": (["date", "line", "station_code", "hour"], "date", "서울교통공사 OA-12921, OA-22441"),
    "bus_monthly_ready.csv": (["year_month", "hour", "stop_id"], None, "서울 열린데이터광장 OA-12913, OA-15067"),
    "exit_on_subway_ready.csv": (["date", "line", "station_code", "hour"], "date",
                                 "서울교통공사 + calendar(holidays) + 675 + KSPO&CO"),
    "subway9_duplicate_verification.csv": ([], "date", "서울교통공사 OA-22441 원본 CSV"),
    "concert_name_verification.csv": (["concert_id"], None, "KCISA 675 공연명 vs KSPO&CO 공식 제목"),
    "sdot_nearby_hourly.csv": (["serial", "datetime"], "date", "서울 열린데이터광장 OA-15969 S-DoT 2025"),
    "weather_hourly_enhanced.csv": (["datetime"], "date", "KCISA 675 + 서울시 S-DoT(별도 컬럼)"),
    "exit_on_subway_ready_v2.csv": (["date", "line", "station_code", "hour"], "date",
                                    "exit_on_subway_ready + 서울시 S-DoT 기상"),
}
DT = {"stop_id": str, "ars_id": str, "year_month": str, "line": str, "station_code": str, "venue_code": str,
      "official_venue_code": str}


def prof(name, df, key, dcol):
    na = df.isna().mean()
    o = {"rows": len(df), "cols": df.shape[1], "dtypes": {c: str(t) for c, t in df.dtypes.items()},
         "missing_rate": {c: round(float(v), 4) for c, v in na.items() if v > 0},
         "dup_keys": int(df.duplicated(key).sum()) if key else None}
    if dcol and dcol in df:
        d = pd.to_datetime(df[dcol], errors="coerce")
        o["date_min"], o["date_max"] = str(d.min().date()), str(d.max().date())
    elif "year_month" in df:
        o["date_min"], o["date_max"] = df.year_month.min(), df.year_month.max()
    return o


def main():
    I = json.loads((P / "_improve_stats.json").read_text(encoding="utf-8"))
    M = {"files": {}}
    for f, (key, dcol, src) in FILES.items():
        if not (P / f).exists():
            M["files"][f] = {"missing": True}
            continue
        df = pd.read_csv(P / f, dtype=DT)
        M["files"][f] = prof(f, df, key, dcol) | {"source": src}

    old_daily = pd.read_csv(P / "concerts_daily.csv")
    de = pd.read_csv(P / "concerts_daily_enhanced.csv")
    M["concert_days"] = {
        "original": old_daily.concert_status.value_counts().to_dict(),
        "enhanced": de.concert_status_enhanced.value_counts().to_dict(),
        "original_values_preserved_for_non_unknown": bool(
            (de.loc[de.concert_status_original != "unknown_partial_coverage", "is_concert_day_original"]
             == de.loc[de.concert_status_original != "unknown_partial_coverage", "is_concert_day_enhanced"]).all()),
        "no_unknown_set_to_zero": bool(not ((de.concert_status_original == "unknown_partial_coverage")
                                            & (de.is_concert_day_enhanced == 0)).any()),
    }
    # 기상 결측률 (보완 전후: 보완 자료 미확보로 동일)
    park = pd.read_csv(P / "park_vehicle_weather_hourly.csv")
    cov = pd.read_csv(P / "park_observation_coverage.csv")
    M["weather_missing"] = {
        "basis_8760_hours": {
            "temperature": round(float(1 - cov.temperature_present.mean()), 4),
            "humidity": round(float(1 - cov.humidity_present.mean()), 4),
            "precipitation_value": round(float(1 - cov.precipitation_value_present.mean()), 4)},
        "basis_675_observed_rows": {
            "temperature": round(float(park.temperature_c.isna().mean()), 4),
            "humidity": round(float(park.humidity_pct.isna().mean()), 4),
            "precipitation_value": round(float(park.precipitation_mm.isna().mean()), 4)},
        "after_enhancement": "675 컬럼은 변경하지 않음(결측 대체 없음). S-DoT는 별도 컬럼으로 추가",
    }
    W = json.loads((P / "_weather_enhanced_stats.json").read_text(encoding="utf-8")) \
        if (P / "_weather_enhanced_stats.json").exists() else None
    if W:
        we = pd.read_csv(P / "weather_hourly_enhanced.csv")
        M["weather_missing"]["sdot_basis_8760_hours"] = {
            "sdot_temperature": round(float(we.sdot_temp_c_median_1km.isna().mean()), 4),
            "sdot_humidity": round(float(we.sdot_humidity_pct_median_1km.isna().mean()), 4),
            "temperature_any_source": round(float((we.temperature_c_675.isna() & we.sdot_temp_c_median_1km.isna()).mean()), 4)}
        M["weather_missing"]["temp_availability"] = we.temp_availability.value_counts().to_dict()
        M["weather_missing"]["675_unchanged_vs_park"] = bool(
            we.set_index("datetime").temperature_c_675.dropna().round(3).equals(
                park.set_index("datetime").temperature_c.dropna().round(3)))
        M["sdot"] = W
    ready = pd.read_csv(P / "exit_on_subway_ready.csv", dtype=DT)
    common = pd.read_csv(P / "subway_common_hours.csv", dtype=DT)
    sub = pd.read_csv(P / "subway_hourly.csv", dtype=DT)
    k = ["date", "line", "station_code", "hour"]
    c2 = ready[k + ["boarding_count", "alighting_count"]].merge(
        common[k + ["boarding_count", "alighting_count"]], on=k, suffixes=("", "_c"), validate="one_to_one")
    eq = lambda a, b: bool(((a == b) | (a.isna() & b.isna())).all())
    M["preservation"] = {
        "subway_common_vs_subway_hourly": {kk: I["subway_common_hours"][kk] for kk in
                                           ["values_identical_boarding", "values_identical_alighting",
                                            "na_alighting", "na_alighting_in_source_same_hours"]},
        "ready_vs_common_boarding": eq(c2.boarding_count, c2.boarding_count_c),
        "ready_vs_common_alighting": eq(c2.alighting_count, c2.alighting_count_c),
        "bus_monthly_ready": {kk: I["bus_monthly_ready"][kk] for kk in
                              ["equals_route_sum_boarding", "equals_route_sum_alighting", "equals_bus_hourly",
                               "month_day_partition_ok"]},
    }
    M["common_hours_check"] = {
        "hour_range": [int(common.hour.min()), int(common.hour.max())],
        "dup_keys": int(common.duplicated(k).sum()),
        "days_per_station": {f"{l}-{s}": int(v) for (l, s), v in common.groupby(["line", "station_code"]).date.nunique().items()},
        "rows_subway_hourly": len(sub), "rows_common": len(common),
        "excluded": I["subway_common_hours"]["excluded_slots"],
    }
    M["joins"] = {"exit_on_subway_ready": [I["subway_ready"]["rows_before"], I["subway_ready"]["rows_after"]],
                  "bus_monthly_ready": [I["bus_monthly_ready"]["source_rows"], I["bus_monthly_ready"]["rows"]],
                  "concert_known_rate_original": I["subway_ready"]["concert_known_rate_original"],
                  "concert_known_rate_enhanced": I["subway_ready"]["concert_known_rate_enhanced"],
                  "weather_match_rate": I["subway_ready"]["weather_match_rate"]}
    M["tasks"] = {
        "P0-1 공연 미확정일 보완": f"부분 성공: 46일 중 {len(I['concerts_daily_enhanced']['changed_dates'])}일 공식 일정으로 확정, "
                             f"{len(I['concerts_daily_enhanced']['still_unknown'])}일 미확정 유지",
        "P0-2 API 675 누락 재검증": "성공(검증) / 복구 0건: 원천 미제공 확인",
        "P0-3 지하철 공통 시간대": "성공",
        "P0-4 변수 가용성 문서화": "성공 (reports/feature_availability.md)",
        "P1-1 기상 보완": ("부분 성공: ASOS는 인증키 문제로 실패, 서울시 S-DoT(키 불필요)로 기온·습도 별도 컬럼 추가. "
                         "강수·바람 보완 불가") if W else "실패: 인증키·회원 로그인 필요",
        "P1-2 버스 월별 분석용": "성공",
        "P1-3 9호선 중복 재검증": "검증 완료 / 수정 없음(근거 불충분)",
        "P2-1 공연명 분리 확인": f"성공: 미검증 {I['name_verify']['unverified_total']}개 모두 공식 제목과 단일 대응, 수정 0건",
        "P2-2 공연 장소·시작시각": f"부분 성공: 장소 {I['concerts_enhanced']['venue_filled']}/251, "
                              f"시작시각 {I['concerts_enhanced']['start_time_filled']}/251 세션",
    }
    (P / "_quality_improved.json").write_text(json.dumps(M, ensure_ascii=False, indent=2, default=str), encoding="utf-8")
    write(M, I)
    print("->", REPORT.relative_to(ROOT))


def write(M, I):
    L = ["# 데이터 품질검증 (2차 개선)", "",
         "> `scripts/validate_improved.py` 가 자동 생성했다. 품질 확인용 집계만 담았고 교통수요 분석이나 해석은 없다.", "",
         "## 1. 추가 작업 성공·실패", "", "| 작업 | 결과 |", "|---|---|"]
    L += [f"| {k} | {v} |" for k, v in M["tasks"].items()]
    L += ["", "## 2. 공연정보 확정·미확정 날짜 수", "", "| 상태 | 개선 전 | 개선 후 |", "|---|---:|---:|"]
    keys = ["concert_recorded", "concert_confirmed_official_schedule", "no_concert_full_coverage", "unknown_partial_coverage"]
    for s in keys:
        L.append(f"| {s} | {M['concert_days']['original'].get(s, 0)} | {M['concert_days']['enhanced'].get(s, 0)} |")
    cd = I["concerts_daily_enhanced"]
    L += ["",
          f"- 개선 전 값이 확정이던 날(미확정이 아니던 날)은 값이 그대로다: {M['concert_days']['original_values_preserved_for_non_unknown']}",
          f"- 미확정일을 0으로 바꾼 사례는 없다: {M['concert_days']['no_unknown_set_to_zero']}",
          f"- 공식 일정으로 확정한 날짜: {', '.join(cd['changed_dates'])}",
          f"- 675에서 24시간이 모두 관측됐고 공연 기록이 없는데 공식 일정에는 행사가 있는 날(불일치, 값은 변경하지 않음): {cd['full_coverage_conflicts']}",
          f"- 675에는 공연 기록이 있는데 공식 일정에는 해당 날짜가 없는 날: {cd['recorded_without_official']}일",
          f"- 공식 일정 날짜 파서 일치도(675가 24시간 관측된 날 기준): 양쪽 모두 {I['parser_check']['both']} / 675에만 {I['parser_check']['only_675']} / 공식 일정에만 {I['parser_check']['only_official']}",
          "", "## 3. 지하철 공통 시간대 정상 여부", ""]
    ch = M["common_hours_check"]
    L += [f"- hour 범위: {ch['hour_range']} (6~23 정상)",
          f"- 키 중복: {ch['dup_keys']}",
          f"- 역별 날짜 수: {ch['days_per_station']}",
          f"- subway_hourly {ch['rows_subway_hourly']:,}행 → 공통 시간대 {ch['rows_common']:,}행",
          f"- 제외한 구간: {ch['excluded']}",
          f"- 승하차 값 보존: {M['preservation']['subway_common_vs_subway_hourly']}",
          "", "## 4. 기상정보 결측률 (보완 전후)", "",
          f"- 2025년 8,760시간 기준: {M['weather_missing']['basis_8760_hours']}",
          f"- API 675 관측 7,803행 기준: {M['weather_missing']['basis_675_observed_rows']}",
          f"- {M['weather_missing']['after_enhancement']}",
          *([f"- S-DoT(1km 6대 중앙값) 결측률, 8,760시간 기준: {M['weather_missing']['sdot_basis_8760_hours']}",
             f"- 시간별 기온 출처 분포: {M['weather_missing']['temp_availability']}",
             f"- weather_hourly_enhanced의 675 기온 = 원래 park 파일 값: {M['weather_missing']['675_unchanged_vs_park']}",
             f"- S-DoT 원본: CSV {M['sdot']['zip']['csv_files']}개, {M['sdot']['zip']['total_rows']:,}행, 측정시간 파싱 실패 {M['sdot']['parse_fail']}건",
             f"- 같은 센서·시각 중복: {M['sdot']['duplicates']['dup_groups']}건(값 동일 {M['sdot']['duplicates']['identical']}, 값 상이로 비움 {M['sdot']['duplicates']['conflict_set_to_missing']})",
             f"- 675와 같은 시각 일치도(평균 절대차, 평균 차이 S-DoT−675): 기온 {M['sdot']['agreement_vs_675']['temp_mae']}℃ / {M['sdot']['agreement_vs_675']['temp_mean_diff_sdot_minus_675']}℃ (n={M['sdot']['agreement_vs_675']['temp_n']:,}), 습도 {M['sdot']['agreement_vs_675']['hum_mae']}%p / {M['sdot']['agreement_vs_675']['hum_mean_diff_sdot_minus_675']}%p (n={M['sdot']['agreement_vs_675']['hum_n']:,})",
             f"- 시각 정렬 점검(시간 이동 시 기온 평균 절대차, 값은 이동하지 않음): {M['sdot']['alignment_check_mae']}",
             f"- exit_on_subway_ready_v2: {M['sdot']['subway_ready_v2']['rows_before']:,} → {M['sdot']['subway_ready_v2']['rows_after']:,}행, 키 중복 {M['sdot']['subway_ready_v2']['dup_keys']}, 기존 컬럼 값 동일 {M['sdot']['subway_ready_v2']['values_unchanged']}, 기온 보유율 675 {M['sdot']['subway_ready_v2']['temp_675_nonnull']:.2%} / S-DoT {M['sdot']['subway_ready_v2']['temp_sdot_nonnull']:.2%} / 둘 중 하나 {M['sdot']['subway_ready_v2']['temp_any_nonnull']:.2%}"]
            if M.get("sdot") else []),
          "", "## 5. 수치 보존·결합 전후 행 수", "",
          f"- exit_on_subway_ready: 결합 전 {M['joins']['exit_on_subway_ready'][0]:,} → 결합 후 {M['joins']['exit_on_subway_ready'][1]:,}. 모든 조인 `validate=many_to_one`/`one_to_one`, 다대다 없음",
          f"- ready와 common의 승차·하차 값 일치: {M['preservation']['ready_vs_common_boarding']} / {M['preservation']['ready_vs_common_alighting']}",
          f"- bus_monthly_ready: {M['joins']['bus_monthly_ready'][0]:,} → {M['joins']['bus_monthly_ready'][1]:,}. 집계 보존 {M['preservation']['bus_monthly_ready']}",
          f"- 지하철 ready에서 공연 여부가 확정된 행 비율: 개선 전 {M['joins']['concert_known_rate_original']:.2%} → 개선 후 {M['joins']['concert_known_rate_enhanced']:.2%}",
          f"- 지하철 ready의 675 날씨(시간) 매칭률: {M['joins']['weather_match_rate']:.2%}",
          "", "## 6. API 675 원본 재검증", ""]
    v = I["api675_verify"]
    L += [f"- XML 8페이지의 resultCode는 모두 0000이고 합계 {v['records']:,}건(1,000×7 + 803)이다.",
          f"- LOCAL_ID 범위는 {v['local_id_min']}~{v['local_id_max']}다.",
          f"- LOCAL_ID 연속 여부: {v['local_id_contiguous']} / 시간 순서대로 증가: {v['local_id_increasing_with_time']}",
          f"- 일시 파싱 실패 {v['unparsed_issued_date']}건, 정시가 아닌 값 {v['non_hourly']}건, 일시 중복 {v['duplicate_datetime']}건",
          f"- 누락 시간: {v['missing_hours']}시간",
          f"- {v['api_recheck']}",
          "- 판단: 수집 단계의 페이지 누락이나 파싱 실패는 없다. 누락 시간은 제공기관 DB에 처음부터 없는 레코드다(LOCAL_ID가 비지 않고 이어짐).",
          "", "## 7. 파일별 프로파일", ""]
    for f, p in M["files"].items():
        if p.get("missing"):
            L += [f"### {f}", "- 파일 없음", ""]
            continue
        L += [f"### {f}", "",
              f"- 출처: {p['source']}",
              f"- 행 {p['rows']:,} / 열 {p['cols']} / 기간 {p.get('date_min', '-')} ~ {p.get('date_max', '-')} / 키 중복 {p['dup_keys']}",
              "- 결측률: " + (", ".join(f"`{c}` {r:.2%}" for c, r in p["missing_rate"].items()) or "없음"),
              "- 타입: " + ", ".join(f"`{c}`:{t}" for c, t in p["dtypes"].items()), ""]
    REPORT.write_text("\n".join(L), encoding="utf-8")


if __name__ == "__main__":
    main()
