# 데이터 사전 (2차 개선 파일)

1차 파일의 컬럼 정의는 `reports/data_dictionary.md` 를 따른다. 여기에는 새 파일과 새 컬럼만 적는다.
- 인코딩은 UTF-8-SIG다.
- 결측은 빈 칸이다.

## exit_on_subway_ready.csv — 관측 단위: 2025년 날짜 × 시간(6~23시) × 호선 × 역 (26,280행 × 35열)
| 컬럼 | 의미 |
|---|---|
| date, hour, line, station_name, station_code | 키 (hour = 1시간 구간 시작 시각 6~23) |
| boarding_count, alighting_count | 승차·하차(1~8호선) 또는 순승차·순하차(9호선) 인원, 명 |
| count_definition | 위 값의 원본 정의 |
| year, month, day, day_of_week(0=월), day_name, is_weekend, is_holiday, holiday_name | 달력 |
| is_concert_day_enhanced | 1=공연 개최(675 기록 또는 공식 일정 확인), 0=675가 24시간 관측됐고 기록 없음, 결측=미확정 |
| concert_count_enhanced | 공연 건수(미확정일 결측) |
| concert_count_is_lower_bound | 1=9~23시 일부가 누락되었거나 공식 일정 등재 건수로 채운 날 → 실제 건수가 더 많을 수 있음 |
| concert_status_enhanced | `concert_recorded` / `concert_confirmed_official_schedule` / `no_concert_full_coverage` / `unknown_partial_coverage` |
| is_concert_day_original, concert_count_original | 1차 값 (비교용) |
| temperature_c_675, humidity_pct_675, precipitation_mm_675, wind_direction_raw_675 | API 675 시간별 기상 원본값 (보완 없음) |
| api675_observed | 같은 시각의 675 레코드 존재 여부 |
| precipitation_value_present | 675 강수량 칸에 값이 있는지 (빈칸 의미 미확인) |
| obs_parking_count_675, obs_visitor_count_675 | 675 '주차대수'와 '방문객'. 사후 관측값이며 의미 미확정 |
| obs_concert_audience_at_hour_675, obs_concert_names_at_hour_675 | 675 시간별 관람객 수와 공연명. 사후 관측값 |
| subway_source, concert_verification_source, weather_source | 출처 |

## exit_on_subway_ready_v2.csv — 관측 단위: v1과 같음 (26,280행 × 43열)
- v1 컬럼은 전부 그대로다. `weather_source` 는 `weather_source_675` 로 이름을 바꿨다.
- 추가 컬럼은 아래 `weather_hourly_enhanced.csv` 의 S-DoT 컬럼 7개와 `temp_availability`, `weather_source_sdot` 이다.

## weather_hourly_enhanced.csv — 관측 단위: 2025년 시간 (8,760행)
| 컬럼 | 의미 |
|---|---|
| datetime, date, hour | 시각 |
| api675_observed, temperature_c_675, humidity_pct_675, precipitation_mm_675, precipitation_value_present, wind_direction_raw_675 | 675 원값(변경 없음) |
| sdot_temp_c_median_1km | 공원 1km 이내 S-DoT 센서들의 1시간 평균 기온 중앙값, ℃ |
| sdot_temp_c_min_sensor_1km, sdot_temp_c_max_sensor_1km | 센서별 평균 기온 중 최솟값·최댓값 (센서 간 차이 확인용) |
| sdot_temp_n_sensors | 그 시각 기온 값이 있는 센서 수 (0~6) |
| sdot_humidity_pct_median_1km, sdot_humidity_n_sensors | 습도 평균값의 중앙값(%)과 센서 수 |
| sdot_temp_sensors | 기온 값이 있는 센서 시리얼 |
| temp_availability | `both` / `675_only` / `sdot_only` / `none` |
| weather_source_675, weather_source_sdot | 출처 |

## sdot_nearby_hourly.csv — 관측 단위: S-DoT 센서 × 시간 (1km 이내 6대)
| 컬럼 | 의미 |
|---|---|
| datetime, date, hour | 측정시간을 시 단위로 내린 값 |
| measured_at_raw | 원본 측정시간 문자열 |
| serial, distance_km, area_type, district, dong | 센서와 공원 중심 거리, 원본 지역 구분 |
| temp_avg_c, temp_min_c, temp_max_c, hum_avg_pct, hum_min_pct, hum_max_pct | 원본 1시간 평균·최소·최대 |
| wspd_avg, wdir_avg | 원본 풍속·풍향 (대상 센서는 전부 빈값) |
| n_raw_rows, dup_conflict | 같은 센서·시각 원본 행 수, 값이 다른 중복 여부(1이면 값을 비움) |
| source_files, source | 원본 파일명과 출처 |

## subway_common_hours.csv — 관측 단위: 날짜 × 시간(6~23) × 호선 × 역 (26,280행)
date, hour, line, station_name, station_code, boarding_count, alighting_count, count_definition, source_file. 값은 `subway_hourly.csv` 와 같다.

## concerts_daily_enhanced.csv — 관측 단위: 날짜 (365행)
| 컬럼 | 의미 |
|---|---|
| date, year, month, day, day_of_week, is_weekend, is_holiday | 달력 |
| is_concert_day_original / is_concert_day_enhanced | 1차 값 / 보완 값 |
| concert_count_original / concert_count_enhanced | 1차 / 보완 공연 건수 |
| concert_count_is_lower_bound | 건수가 하한값인지 여부 |
| concert_status_original / concert_status_enhanced | 상태 |
| hours_observed_675 | 675 관측 시간 수 |
| missing_hours_675 | 누락 시각 목록 |
| missing_hours_in_9_23 | 9~23시 중 누락 시간 수 (675 공연명이 기록된 적이 있는 시간대) |
| concert_names | 675 공연명 |
| official_event_count, official_evt_seqs, official_events, official_date_basis | 그날 공식 일정에 개최가 등재된 행사(675와 같은 장소 범위, 14일 이하 행사)와 날짜 판정 근거 |
| official_schedule_conflict | 1=675 24시간 관측·기록 없음인데 공식 일정에 행사가 있음 (값은 바꾸지 않음) |
| verification_source, verification_note | 판정 출처와 근거 설명 |

## concerts_enhanced.csv — 관측 단위: 공연 × 개최일 (251행)
- `concerts_clean.csv` 의 컬럼 전부
- 추가 컬럼:

| 컬럼 | 의미 |
|---|---|
| evt_seq, match_score | 매칭된 공식 행사 번호와 제목 유사도 |
| official_title, official_venue, official_venue_code | 공식 제목, 장소, 장소코드 (01 올림픽홀, 02 KSPO DOME, 03 핸드볼경기장/티켓링크 라이브 아레나, 04 우리금융아트홀, 06 88잔디마당, 07 뮤즈라이브) |
| official_begin_date, official_end_date, official_time_text | 공식 기간과 시간 안내문 원문 |
| official_date_listed, official_date_basis | 이 날짜가 공식 일정에서 개최일로 판정되는지와 그 근거 |
| official_start_time, start_time_basis | 해당 날짜의 공식 시작 시각(HH:MM, 여러 회차면 첫 회차)과 추출 근거. 판단할 수 없으면 결측 |
| venue_enhanced, venue_enhanced_source | 보완된 장소와 출처 |

## kspo_events_2025.csv — 관측 단위: 공식 행사 (125행)
| 컬럼 | 의미 |
|---|---|
| evt_seq | 공식 행사 번호 |
| title | 공식 제목 |
| begin_date, end_date, span_days | 공식 기간과 일수 |
| long_run | 14일 초과 행사 여부 |
| time_text | 시간 안내문 원문 |
| venue_raw, venue_code | 장소 원문과 장소코드 |
| duration_text | 공연 소요 시간 |
| organizer | 주최 |
| reg_date | 등록일 |
| del_yn | 삭제 여부 |
| source_files, source | 원본 파일과 출처 |

## kspo_event_dates_2025.csv — 관측 단위: 공식 행사 × 개최일 (장기 행사 제외)
| 컬럼 | 의미 |
|---|---|
| evt_seq, date, title, venue_raw, venue_code | 행사와 날짜 |
| date_basis | 날짜 판정 근거: `explicit_date_in_time_text` / `begin_or_end_date` / `weekday_schedule_in_time_text` |
| official_start_time, start_time_basis | 해당 날짜의 시작 시각과 추출 근거 |
| time_text, source | 원문과 출처 |

## park_observation_coverage.csv — 관측 단위: 2025년 시간 (8,760행)
| 컬럼 | 의미 |
|---|---|
| datetime, date, hour | 시각 |
| api675_observed, local_id_675 | 675 레코드 존재 여부와 원본 ID |
| vehicle_data_present, visitor_data_present, temperature_present, humidity_present, wind_raw_present, precipitation_value_present | 항목별 값 존재 여부 |
| concert_info_675 | `concert_recorded` / `no_concert_recorded` / `not_observed` |
| concert_day_status_enhanced | 그 날짜의 공연 판정 |
| official_events_on_date | 그 날짜의 공식 일정 행사 수 |
| supplementary_source | 보조 출처(날짜 단위 공식 일정) |
| recovered_record, recovery_note | 복구 여부(전부 0)와 사유 |

## bus_monthly_ready.csv — 관측 단위: 월 × 정류장 × 시간 (11,088행, 일별 아님)
- `exit_on_bus_master` 의 값과 같다.
- 추가 컬럼 (세 값의 합 = days_in_month):

| 컬럼 | 의미 |
|---|---|
| concert_days_in_month_enhanced | 보완 후 공연 확정일 수 |
| concert_unknown_days_in_month_enhanced | 보완 후 미확정일 수 |
| no_concert_confirmed_days_in_month | 비공연 확정일 수 |

## 검증 파일
| 파일 | 내용 |
|---|---|
| subway9_duplicate_verification.csv | 9호선 격리 행과 원본 앞뒤 행 비교 |
| concert_name_verification.csv | 675 공연명과 공식 제목 대응 및 판정 |
| _improve_stats.json, _quality_improved.json | 수치 기록 |
