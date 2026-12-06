"""EXIT ON — 기상 보완 (서울시 S-DoT 도시데이터 센서)

입력(읽기 전용)
  - data/raw/sdot/S-DoT_NATURE_2025.zip              (서울 열린데이터광장 OA-15969, 2025 연간 파일)
  - data/raw/sdot/서울시 도시데이터 센서(S-DoT) 환경정보 설치 위치정보.xlsx
  - data/processed/park_vehicle_weather_hourly.csv, park_observation_coverage.csv, exit_on_subway_ready.csv
출력(신규 파일, 기존 파일 덮어쓰기 없음)
  - data/processed/sdot_nearby_hourly.csv          센서 × 시간 원본값 (올림픽공원 1km 이내 6대)
  - data/processed/weather_hourly_enhanced.csv     2025년 8,760시간. 675 원값 + S-DoT 별도 컬럼
  - data/processed/exit_on_subway_ready_v2.csv     ready + S-DoT 기상 컬럼
  - data/processed/_weather_enhanced_stats.json

원칙
  - 675 값은 바꾸지 않는다. S-DoT는 지점·장비가 다르므로 `sdot_` 컬럼으로만 둔다(675 결측 대체 아님).
  - 센서값은 필터링·보정하지 않는다. 같은 센서·시각 중복은 값이 같으면 1행, 다르면 값을 비우고 표시한다.
  - 측정시간(매시 07분 등)은 시(hour) 단위로 내림해 키로 쓴다. 시각을 옮기지 않는다.
"""
from __future__ import annotations

import io
import json
import zipfile
from pathlib import Path

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw" / "sdot"
P = ROOT / "data" / "processed"
ZIP = RAW / "S-DoT_NATURE_2025.zip"
LOC = RAW / "서울시 도시데이터 센서(S-DoT) 환경정보 설치 위치정보.xlsx"
CENTER = (37.5206, 127.1214)   # 1차와 같은 올림픽공원 중심점
RADIUS_KM = 1.0
SRC = "서울 열린데이터광장 OA-15969 스마트서울 도시데이터 센서(S-DoT) 환경정보 2025 연간 파일"
VAL = {"온도 최대(℃)": "temp_max_c", "온도 평균(℃)": "temp_avg_c", "온도 최소(℃)": "temp_min_c",
       "습도 최대(%)": "hum_max_pct", "습도 평균(%)": "hum_avg_pct", "습도 최소(%)": "hum_min_pct",
       "풍속 평균(m/s)": "wspd_avg", "풍향 평균(m/s)": "wdir_avg"}
S: dict = {}


def km(lat, lon):
    la, lo = np.radians(CENTER[0]), np.radians(CENTER[1])
    lat, lon = np.radians(lat), np.radians(lon)
    a = np.sin((lat - la) / 2) ** 2 + np.cos(la) * np.cos(lat) * np.sin((lon - lo) / 2) ** 2
    return 6371 * 2 * np.arcsin(np.sqrt(a))


def sensors():
    loc = pd.read_excel(LOC)
    loc.columns = ["no", "serial", "address", "crs", "lat", "lon", "old_serial", "old_serial_in_data"]
    for c in ["lat", "lon"]:
        loc[c] = pd.to_numeric(loc[c], errors="coerce")
    loc["distance_km"] = km(loc.lat, loc.lon).round(3)
    near = loc[loc.distance_km <= RADIUS_KM].sort_values("distance_km")
    assert near.old_serial.isna().all() and near.old_serial_in_data.isna().all(), "변경 전 시리얼 있음 → 매핑 필요"
    S["sensors"] = near[["serial", "address", "distance_km"]].to_dict("records")
    return near


def extract(ids: set) -> pd.DataFrame:
    zf = zipfile.ZipFile(ZIP, metadata_encoding="cp949")
    files = [i for i in zf.infolist() if i.filename.lower().endswith(".csv")]
    out, total, enc_n = [], 0, {}
    for i in files:
        raw = zf.read(i)
        for enc in ("cp949", "utf-8-sig"):
            try:
                txt = raw.decode(enc)
                break
            except UnicodeDecodeError:
                continue
        else:
            raise ValueError(f"인코딩 판별 실패: {i.filename}")
        enc_n[enc] = enc_n.get(enc, 0) + 1
        # 일부 주간 파일은 데이터 행 끝에 빈 칸이 하나 더 있어 index_col=False 필요
        df = pd.read_csv(io.StringIO(txt), dtype=str, index_col=False)
        assert list(df.columns[:3]) == ["모델번호", "시리얼", "측정시간"], i.filename
        total += len(df)
        sub = df[df["시리얼"].isin(ids)][["시리얼", "측정시간", "지역", "자치구", "행정동"] + list(VAL)].copy()
        sub["source_file"] = i.filename.split("/")[-1]
        out.append(sub)
    r = pd.concat(out, ignore_index=True)
    S["zip"] = dict(csv_files=len(files), total_rows=total, encodings=enc_n, nearby_rows_raw=len(r))
    return r


def tidy(r: pd.DataFrame, near: pd.DataFrame) -> pd.DataFrame:
    r = r.rename(columns={"시리얼": "serial", "측정시간": "measured_at_raw", "지역": "area_type",
                          "자치구": "district", "행정동": "dong", **VAL})
    r["measured_at"] = pd.to_datetime(r.measured_at_raw.str.replace("_", " "), errors="coerce")
    S["parse_fail"] = int(r.measured_at.isna().sum())
    r["datetime"] = r.measured_at.dt.floor("h")
    r = r[r.datetime.dt.year.eq(2025)].copy()
    for c in VAL.values():
        r[c] = pd.to_numeric(r[c], errors="coerce")
    vals = list(VAL.values())
    key = ["serial", "datetime"]
    g = r.groupby(key, dropna=False)
    nvar = g[vals].nunique(dropna=False).max(axis=1)
    files = g.source_file.agg(lambda s: "; ".join(sorted(set(s))))
    first = g.first()                       # 같은 값이면 어느 행이든 동일
    first["source_files"] = files
    first["n_raw_rows"] = g.size()
    first["dup_conflict"] = (nvar > 1).astype(int)
    first.loc[first.dup_conflict == 1, vals] = np.nan    # 값이 다른 중복은 선택하지 않고 비움
    t = first.reset_index().drop(columns=["source_file"])
    S["duplicates"] = dict(dup_groups=int((t.n_raw_rows > 1).sum()),
                           identical=int(((t.n_raw_rows > 1) & (t.dup_conflict == 0)).sum()),
                           conflict_set_to_missing=int(t.dup_conflict.sum()))
    t = t.merge(near[["serial", "distance_km"]], on="serial", how="left", validate="many_to_one")
    t["date"] = t.datetime.dt.date.astype(str)
    t["hour"] = t.datetime.dt.hour
    t["source"] = SRC
    cols = ["datetime", "date", "hour", "serial", "distance_km", "area_type", "district", "dong",
            "measured_at_raw", "temp_avg_c", "temp_min_c", "temp_max_c", "hum_avg_pct", "hum_min_pct",
            "hum_max_pct", "wspd_avg", "wdir_avg", "n_raw_rows", "dup_conflict", "source_files", "source"]
    t = t[cols].sort_values(["datetime", "distance_km"]).reset_index(drop=True)
    assert not t.duplicated(key).any()
    S["sensor_hours"] = t.groupby("serial").agg(rows=("datetime", "size"), temp_hours=("temp_avg_c", "count"),
                                                hum_hours=("hum_avg_pct", "count"),
                                                wspd_nonnull=("wspd_avg", "count")).to_dict("index")
    return t


def hourly(t: pd.DataFrame) -> pd.DataFrame:
    idx = pd.date_range("2025-01-01 00:00", "2025-12-31 23:00", freq="h")
    g = t.groupby("datetime")
    h = pd.DataFrame({
        "sdot_temp_c_median_1km": g.temp_avg_c.median(),
        "sdot_temp_c_min_sensor_1km": g.temp_avg_c.min(),
        "sdot_temp_c_max_sensor_1km": g.temp_avg_c.max(),
        "sdot_temp_n_sensors": g.temp_avg_c.count(),
        "sdot_humidity_pct_median_1km": g.hum_avg_pct.median(),
        "sdot_humidity_n_sensors": g.hum_avg_pct.count(),
        "sdot_temp_sensors": g.apply(lambda x: "; ".join(x.loc[x.temp_avg_c.notna(), "serial"])),
    }).reindex(idx)
    for c in ["sdot_temp_n_sensors", "sdot_humidity_n_sensors"]:
        h[c] = h[c].fillna(0).astype(int)        # 센서 수(0개)는 결측이 아니라 개수
    h["sdot_temp_sensors"] = h.sdot_temp_sensors.replace("", np.nan)
    h.index.name = "datetime"
    return h.reset_index()


def build_weather(h: pd.DataFrame) -> pd.DataFrame:
    park = pd.read_csv(P / "park_vehicle_weather_hourly.csv")
    cov = pd.read_csv(P / "park_observation_coverage.csv")
    base = cov[["datetime", "date", "hour", "api675_observed", "precipitation_value_present"]].copy()
    base["datetime"] = pd.to_datetime(base.datetime)
    assert len(base) == 8760 and not base.datetime.duplicated().any()
    p = park[["datetime", "temperature_c", "humidity_pct", "precipitation_mm", "wind_direction_raw"]].rename(
        columns={"temperature_c": "temperature_c_675", "humidity_pct": "humidity_pct_675",
                 "precipitation_mm": "precipitation_mm_675", "wind_direction_raw": "wind_direction_raw_675"})
    p["datetime"] = pd.to_datetime(p.datetime)
    w = base.merge(p, on="datetime", how="left", validate="one_to_one")
    w = w.merge(h, on="datetime", how="left", validate="one_to_one")
    assert len(w) == 8760
    t675, ts = w.temperature_c_675.notna(), w.sdot_temp_c_median_1km.notna()
    w["temp_availability"] = np.select([t675 & ts, t675 & ~ts, ~t675 & ts], ["both", "675_only", "sdot_only"], "none")
    w["weather_source_675"] = np.where(w.api675_observed == 1, "KCISA OpenAPI 675 (서울 관측소 값으로 추정, 공식 명세 아님)", None)
    w["weather_source_sdot"] = np.where(w.sdot_temp_n_sensors + w.sdot_humidity_n_sensors > 0, SRC, None)
    S["weather_hourly_enhanced"] = dict(
        rows=len(w),
        temp_nonnull_675=int(t675.sum()), temp_nonnull_sdot=int(ts.sum()),
        hum_nonnull_675=int(w.humidity_pct_675.notna().sum()),
        hum_nonnull_sdot=int(w.sdot_humidity_pct_median_1km.notna().sum()),
        temp_any_source=int((t675 | ts).sum()),
        temp_availability=w.temp_availability.value_counts().to_dict(),
        temp_675_missing_with_sdot=int((~t675 & ts).sum()),
        sdot_missing_by_month=w.loc[~ts, "datetime"].dt.month.value_counts().sort_index().to_dict())
    both = t675 & ts
    d = w.sdot_temp_c_median_1km - w.temperature_c_675
    hb = w.humidity_pct_675.notna() & w.sdot_humidity_pct_median_1km.notna()
    dh = w.sdot_humidity_pct_median_1km - w.humidity_pct_675
    S["agreement_vs_675"] = dict(temp_n=int(both.sum()), temp_mae=round(float(d[both].abs().mean()), 3),
                                 temp_mean_diff_sdot_minus_675=round(float(d[both].mean()), 3),
                                 hum_n=int(hb.sum()), hum_mae=round(float(dh[hb].abs().mean()), 3),
                                 hum_mean_diff_sdot_minus_675=round(float(dh[hb].mean()), 3))
    # 시각 정렬 점검(이동하지 않음, 기록만): 675 대비 S-DoT를 ±1시간 옮겼을 때의 평균 절대차
    s = w.set_index("datetime")
    S["alignment_check_mae"] = {str(k): round(float((s.sdot_temp_c_median_1km.shift(k) - s.temperature_c_675).abs().mean()), 3)
                                for k in (-1, 0, 1)}
    cols = ["datetime", "date", "hour", "api675_observed", "temperature_c_675", "humidity_pct_675",
            "precipitation_mm_675", "precipitation_value_present", "wind_direction_raw_675",
            "sdot_temp_c_median_1km", "sdot_temp_c_min_sensor_1km", "sdot_temp_c_max_sensor_1km",
            "sdot_temp_n_sensors", "sdot_humidity_pct_median_1km", "sdot_humidity_n_sensors",
            "sdot_temp_sensors", "temp_availability", "weather_source_675", "weather_source_sdot"]
    return w[cols]


def build_ready_v2(w: pd.DataFrame) -> pd.DataFrame:
    rd = pd.read_csv(P / "exit_on_subway_ready.csv", dtype={"line": str, "station_code": str})
    n0 = len(rd)
    add = w[["date", "hour", "sdot_temp_c_median_1km", "sdot_temp_c_min_sensor_1km", "sdot_temp_c_max_sensor_1km",
             "sdot_temp_n_sensors", "sdot_humidity_pct_median_1km", "sdot_humidity_n_sensors",
             "temp_availability", "weather_source_sdot"]]
    m = rd.merge(add, on=["date", "hour"], how="left", validate="many_to_one")
    assert len(m) == n0
    m = m.rename(columns={"weather_source": "weather_source_675"})
    m["weather_source_675"] = m.weather_source_675.where(m.weather_source_675.isna(),
                                                         "KCISA OpenAPI 675 (서울 관측소 값으로 추정, 공식 명세 아님)")
    S["subway_ready_v2"] = dict(rows_before=n0, rows_after=len(m), cols=m.shape[1],
                                dup_keys=int(m.duplicated(["date", "line", "station_code", "hour"]).sum()),
                                temp_675_nonnull=round(float(m.temperature_c_675.notna().mean()), 4),
                                temp_sdot_nonnull=round(float(m.sdot_temp_c_median_1km.notna().mean()), 4),
                                temp_any_nonnull=round(float((m.temperature_c_675.notna() | m.sdot_temp_c_median_1km.notna()).mean()), 4),
                                hum_sdot_nonnull=round(float(m.sdot_humidity_pct_median_1km.notna().mean()), 4),
                                values_unchanged=bool(m[rd.columns.drop("weather_source")].equals(rd[rd.columns.drop("weather_source")])))
    return m


def main():
    near = sensors()
    t = tidy(extract(set(near.serial)), near)
    t.to_csv(P / "sdot_nearby_hourly.csv", index=False, encoding="utf-8-sig")
    w = build_weather(hourly(t))
    w.to_csv(P / "weather_hourly_enhanced.csv", index=False, encoding="utf-8-sig")
    m = build_ready_v2(w)
    m.to_csv(P / "exit_on_subway_ready_v2.csv", index=False, encoding="utf-8-sig")
    (P / "_weather_enhanced_stats.json").write_text(json.dumps(S, ensure_ascii=False, indent=2, default=str), encoding="utf-8")
    print(json.dumps({k: v for k, v in S.items() if k != "sensor_hours"}, ensure_ascii=False, indent=1, default=str))


if __name__ == "__main__":
    main()
