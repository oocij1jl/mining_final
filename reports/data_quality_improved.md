# 데이터 품질검증 (2차 개선)

> `scripts/validate_improved.py` 가 자동 생성했다. 품질 확인용 집계만 담았고 교통수요 분석이나 해석은 없다.

## 1. 추가 작업 성공·실패

| 작업 | 결과 |
|---|---|
| P0-1 공연 미확정일 보완 | 부분 성공: 46일 중 12일 공식 일정으로 확정, 34일 미확정 유지 |
| P0-2 API 675 누락 재검증 | 성공(검증) / 복구 0건: 원천 미제공 확인 |
| P0-3 지하철 공통 시간대 | 성공 |
| P0-4 변수 가용성 문서화 | 성공 (reports/feature_availability.md) |
| P1-1 기상 보완 | 부분 성공: ASOS는 인증키 문제로 실패, 서울시 S-DoT(키 불필요)로 기온·습도 별도 컬럼 추가. 강수·바람 보완 불가 |
| P1-2 버스 월별 분석용 | 성공 |
| P1-3 9호선 중복 재검증 | 검증 완료 / 수정 없음(근거 불충분) |
| P2-1 공연명 분리 확인 | 성공: 미검증 13개 모두 공식 제목과 단일 대응, 수정 0건 |
| P2-2 공연 장소·시작시각 | 부분 성공: 장소 251/251, 시작시각 237/251 세션 |

## 2. 공연정보 확정·미확정 날짜 수

| 상태 | 개선 전 | 개선 후 |
|---|---:|---:|
| concert_recorded | 136 | 136 |
| concert_confirmed_official_schedule | 0 | 12 |
| no_concert_full_coverage | 183 | 183 |
| unknown_partial_coverage | 46 | 34 |

- 개선 전 값이 확정이던 날(미확정이 아니던 날)은 값이 그대로다: True
- 미확정일을 0으로 바꾼 사례는 없다: True
- 공식 일정으로 확정한 날짜: 2025-11-14, 2025-11-21, 2025-11-22, 2025-11-28, 2025-11-29, 2025-11-30, 2025-12-13, 2025-12-21, 2025-12-25, 2025-12-26, 2025-12-27, 2025-12-28
- 675에서 24시간이 모두 관측됐고 공연 기록이 없는데 공식 일정에는 행사가 있는 날(불일치, 값은 변경하지 않음): ['2025-06-13', '2025-10-24', '2025-11-07']
- 675에는 공연 기록이 있는데 공식 일정에는 해당 날짜가 없는 날: 2일
- 공식 일정 날짜 파서 일치도(675가 24시간 관측된 날 기준): 양쪽 모두 215 / 675에만 4 / 공식 일정에만 3

## 3. 지하철 공통 시간대 정상 여부

- hour 범위: [6, 23] (6~23 정상)
- 키 중복: 0
- 역별 날짜 수: {'5-2556': 365, '8-2814': 365, '9-4135': 365, '9-4136': 365}
- subway_hourly 32,120행 → 공통 시간대 26,280행
- 제외한 구간: {'before_06': 730, 'after_24': 730, '00-01': 730, '01-02': 730, '02-03': 730, '03-04': 730, '04-05': 730, '05-06': 730}
- 승하차 값 보존: {'values_identical_boarding': True, 'values_identical_alighting': True, 'na_alighting': 72, 'na_alighting_in_source_same_hours': 72}

## 4. 기상정보 결측률 (보완 전후)

- 2025년 8,760시간 기준: {'temperature': 0.1094, 'humidity': 0.1094, 'precipitation_value': 0.8732}
- API 675 관측 7,803행 기준: {'temperature': 0.0001, 'humidity': 0.0001, 'precipitation_value': 0.8576}
- 675 컬럼은 변경하지 않음(결측 대체 없음). S-DoT는 별도 컬럼으로 추가
- S-DoT(1km 6대 중앙값) 결측률, 8,760시간 기준: {'sdot_temperature': 0.0316, 'sdot_humidity': 0.0602, 'temperature_any_source': 0.0021}
- 시간별 기온 출처 분포: {'both': 7543, 'sdot_only': 940, '675_only': 259, 'none': 18}
- weather_hourly_enhanced의 675 기온 = 원래 park 파일 값: True
- S-DoT 원본: CSV 235개, 8,223,548행, 측정시간 파싱 실패 0건
- 같은 센서·시각 중복: 1817건(값 동일 1817, 값 상이로 비움 0)
- 675와 같은 시각 일치도(평균 절대차, 평균 차이 S-DoT−675): 기온 1.416℃ / 1.293℃ (n=7,543), 습도 6.174%p / -5.184%p (n=7,302)
- 시각 정렬 점검(시간 이동 시 기온 평균 절대차, 값은 이동하지 않음): {'-1': 1.371, '0': 1.416, '1': 1.733}
- exit_on_subway_ready_v2: 26,280 → 26,280행, 키 중복 0, 기존 컬럼 값 동일 True, 기온 보유율 675 89.86% / S-DoT 96.77% / 둘 중 하나 99.82%

## 5. 수치 보존·결합 전후 행 수

- exit_on_subway_ready: 결합 전 26,280 → 결합 후 26,280. 모든 조인 `validate=many_to_one`/`one_to_one`, 다대다 없음
- ready와 common의 승차·하차 값 일치: True / True
- bus_monthly_ready: 11,088 → 11,088. 집계 보존 {'equals_route_sum_boarding': True, 'equals_route_sum_alighting': True, 'equals_bus_hourly': True, 'month_day_partition_ok': True}
- 지하철 ready에서 공연 여부가 확정된 행 비율: 개선 전 87.40% → 개선 후 90.68%
- 지하철 ready의 675 날씨(시간) 매칭률: 89.86%

## 6. API 675 원본 재검증

- XML 8페이지의 resultCode는 모두 0000이고 합계 7,803건(1,000×7 + 803)이다.
- LOCAL_ID 범위는 1~7803다.
- LOCAL_ID 연속 여부: True / 시간 순서대로 증가: True
- 일시 파싱 실패 0건, 정시가 아닌 값 0건, 일시 중복 0건
- 누락 시간: 957시간
- 2026-12-06 numOfRows=1 재호출: resultCode 0000, totalCount 7803 (신규 레코드 없음)
- 판단: 수집 단계의 페이지 누락이나 파싱 실패는 없다. 누락 시간은 제공기관 DB에 처음부터 없는 레코드다(LOCAL_ID가 비지 않고 이어짐).

## 7. 파일별 프로파일

### concerts_daily_enhanced.csv

- 출처: KCISA OpenAPI 675 + KSPO&CO 공식 공연/행사 일정
- 행 365 / 열 25 / 기간 2025-01-01 ~ 2025-12-31 / 키 중복 0
- 결측률: `is_concert_day_original` 12.60%, `is_concert_day_enhanced` 9.32%, `concert_count_original` 12.60%, `concert_count_enhanced` 9.32%, `concert_count_is_lower_bound` 9.32%, `missing_hours_675` 83.29%, `concert_names` 62.74%, `official_evt_seqs` 59.18%, `official_events` 59.18%, `official_date_basis` 59.18%
- 타입: `date`:str, `year`:int64, `month`:int64, `day`:int64, `day_of_week`:int64, `is_weekend`:int64, `is_holiday`:int64, `is_concert_day_original`:float64, `is_concert_day_enhanced`:float64, `concert_count_original`:float64, `concert_count_enhanced`:float64, `concert_count_is_lower_bound`:float64, `concert_status_original`:str, `concert_status_enhanced`:str, `hours_observed_675`:int64, `missing_hours_675`:str, `missing_hours_in_9_23`:int64, `concert_names`:str, `official_event_count`:int64, `official_evt_seqs`:str, `official_events`:str, `official_date_basis`:str, `official_schedule_conflict`:int64, `verification_source`:str, `verification_note`:str

### concerts_enhanced.csv

- 출처: KCISA OpenAPI 675 + KSPO&CO 공식 공연/행사 일정
- 행 251 / 열 30 / 기간 2025-01-01 ~ 2025-12-20 / 키 중복 0
- 결측률: `audience_count` 78.09%, `concurrent_concerts` 21.91%, `venue` 100.00%, `venue_source` 100.00%, `official_time_text` 0.80%, `official_date_basis` 1.99%, `official_start_time` 5.58%, `start_time_basis` 5.58%
- 타입: `session_id`:str, `concert_id`:str, `concert_name`:str, `date`:str, `concert_start_date`:str, `concert_end_date`:str, `concert_days`:int64, `flag_first_hour`:int64, `flag_last_hour`:int64, `flag_hours`:int64, `audience_count`:float64, `audience_shared_with_concurrent`:int64, `concurrent_concerts`:str, `venue`:float64, `venue_source`:float64, `source`:str, `evt_seq`:int64, `match_score`:float64, `official_title`:str, `official_venue`:str, `official_venue_code`:str, `official_begin_date`:str, `official_end_date`:str, `official_time_text`:str, `official_date_listed`:int64, `official_date_basis`:str, `official_start_time`:str, `start_time_basis`:str, `venue_enhanced`:str, `venue_enhanced_source`:str

### kspo_events_2025.csv

- 출처: KSPO&CO 올림픽공원 누리집 일정안내
- 행 125 / 열 15 / 기간 2024-12-31 ~ 2025-12-25 / 키 중복 0
- 결측률: `time_text` 0.80%, `duration_text` 24.80%, `organizer` 0.80%
- 타입: `evt_seq`:int64, `title`:str, `begin_date`:str, `end_date`:str, `span_days`:int64, `long_run`:int64, `time_text`:str, `venue_raw`:str, `venue_code`:str, `duration_text`:str, `organizer`:str, `reg_date`:str, `del_yn`:str, `source_files`:str, `source`:str

### kspo_event_dates_2025.csv

- 출처: KSPO&CO 올림픽공원 누리집 일정안내(시간 안내문 파싱)
- 행 293 / 열 10 / 기간 2025-01-01 ~ 2025-12-28 / 키 중복 0
- 결측률: `official_start_time` 4.44%, `start_time_basis` 4.44%, `time_text` 0.68%
- 타입: `evt_seq`:int64, `date`:str, `title`:str, `venue_raw`:str, `venue_code`:str, `date_basis`:str, `official_start_time`:str, `start_time_basis`:str, `time_text`:str, `source`:str

### park_observation_coverage.csv

- 출처: KCISA OpenAPI 675 (XML) + KSPO&CO 일정
- 행 8,760 / 열 17 / 기간 2025-01-01 ~ 2025-12-31 / 키 중복 0
- 결측률: `local_id_675` 10.92%, `supplementary_source` 59.18%, `recovery_note` 89.08%
- 타입: `datetime`:str, `date`:str, `hour`:int64, `api675_observed`:int64, `local_id_675`:float64, `vehicle_data_present`:int64, `visitor_data_present`:int64, `temperature_present`:int64, `humidity_present`:int64, `wind_raw_present`:int64, `precipitation_value_present`:int64, `concert_info_675`:str, `concert_day_status_enhanced`:str, `official_events_on_date`:int64, `supplementary_source`:str, `recovered_record`:int64, `recovery_note`:str

### subway_common_hours.csv

- 출처: 서울교통공사 OA-12921, OA-22441
- 행 26,280 / 열 9 / 기간 2025-01-01 ~ 2025-12-31 / 키 중복 0
- 결측률: `alighting_count` 0.27%
- 타입: `date`:str, `hour`:int64, `line`:str, `station_name`:str, `station_code`:str, `boarding_count`:int64, `alighting_count`:float64, `count_definition`:str, `source_file`:str

### bus_monthly_ready.csv

- 출처: 서울 열린데이터광장 OA-12913, OA-15067
- 행 11,088 / 열 24 / 기간 202501 ~ 202512 / 키 중복 0
- 결측률: 없음
- 타입: `year_month`:str, `year`:int64, `month`:int64, `hour`:int64, `stop_id`:str, `ars_id`:str, `stop_name`:str, `lat`:float64, `lon`:float64, `distance_m`:float64, `boarding_count`:int64, `alighting_count`:int64, `n_routes`:int64, `routes`:str, `days_in_month`:int64, `weekend_days_in_month`:int64, `holiday_days_in_month`:int64, `concert_days_in_month`:int64, `concert_unknown_days_in_month`:int64, `concert_days_in_month_enhanced`:int64, `concert_unknown_days_in_month_enhanced`:int64, `no_concert_confirmed_days_in_month`:int64, `observation_unit`:str, `source`:str

### exit_on_subway_ready.csv

- 출처: 서울교통공사 + calendar(holidays) + 675 + KSPO&CO
- 행 26,280 / 열 35 / 기간 2025-01-01 ~ 2025-12-31 / 키 중복 0
- 결측률: `alighting_count` 0.27%, `holiday_name` 94.79%, `is_concert_day_enhanced` 9.32%, `concert_count_enhanced` 9.32%, `concert_count_is_lower_bound` 9.32%, `is_concert_day_original` 12.60%, `concert_count_original` 12.60%, `temperature_c_675` 10.14%, `humidity_pct_675` 10.14%, `precipitation_mm_675` 87.21%, `wind_direction_raw_675` 10.14%, `obs_parking_count_675` 10.14%, `obs_visitor_count_675` 10.14%, `obs_concert_audience_at_hour_675` 10.14%, `obs_concert_names_at_hour_675` 88.23%, `weather_source` 10.14%
- 타입: `date`:str, `hour`:int64, `line`:str, `station_name`:str, `station_code`:str, `boarding_count`:int64, `alighting_count`:float64, `count_definition`:str, `year`:int64, `month`:int64, `day`:int64, `day_of_week`:int64, `day_name`:str, `is_weekend`:int64, `is_holiday`:int64, `holiday_name`:str, `is_concert_day_enhanced`:float64, `concert_count_enhanced`:float64, `concert_count_is_lower_bound`:float64, `concert_status_enhanced`:str, `is_concert_day_original`:float64, `concert_count_original`:float64, `temperature_c_675`:float64, `humidity_pct_675`:float64, `precipitation_mm_675`:float64, `wind_direction_raw_675`:float64, `api675_observed`:int64, `precipitation_value_present`:int64, `obs_parking_count_675`:float64, `obs_visitor_count_675`:float64, `obs_concert_audience_at_hour_675`:float64, `obs_concert_names_at_hour_675`:str, `subway_source`:str, `concert_verification_source`:str, `weather_source`:str

### subway9_duplicate_verification.csv

- 출처: 서울교통공사 OA-22441 원본 CSV
- 행 20 / 열 9 / 기간 2025-03-20 ~ 2025-06-22 / 키 중복 None
- 결측률: 없음
- 타입: `quarantined_seq`:int64, `seq`:int64, `date`:str, `line`:str, `station_code`:str, `station_name`:str, `direction`:str, `is_quarantined_row`:int64, `row_total`:int64

### concert_name_verification.csv

- 출처: KCISA 675 공연명 vs KSPO&CO 공식 제목
- 행 105 / 열 9 / 기간 - ~ - / 키 중복 0
- 결측률: 없음
- 타입: `concert_id`:str, `concert_name`:str, `was_unverified`:int64, `evt_seq`:int64, `official_title`:str, `match_score`:float64, `official_title_has_comma_space`:int64, `n_concerts_same_official_event`:int64, `verdict`:str

### sdot_nearby_hourly.csv

- 출처: 서울 열린데이터광장 OA-15969 S-DoT 2025
- 행 42,587 / 열 21 / 기간 2025-01-01 ~ 2025-12-31 / 키 중복 0
- 결측률: `temp_avg_c` 13.89%, `temp_min_c` 13.89%, `temp_max_c` 13.89%, `hum_avg_pct` 19.95%, `hum_min_pct` 19.04%, `hum_max_pct` 21.22%, `wspd_avg` 100.00%, `wdir_avg` 100.00%
- 타입: `datetime`:str, `date`:str, `hour`:int64, `serial`:str, `distance_km`:float64, `area_type`:str, `district`:str, `dong`:str, `measured_at_raw`:str, `temp_avg_c`:float64, `temp_min_c`:float64, `temp_max_c`:float64, `hum_avg_pct`:float64, `hum_min_pct`:float64, `hum_max_pct`:float64, `wspd_avg`:float64, `wdir_avg`:float64, `n_raw_rows`:int64, `dup_conflict`:int64, `source_files`:str, `source`:str

### weather_hourly_enhanced.csv

- 출처: KCISA 675 + 서울시 S-DoT(별도 컬럼)
- 행 8,760 / 열 19 / 기간 2025-01-01 ~ 2025-12-31 / 키 중복 0
- 결측률: `temperature_c_675` 10.94%, `humidity_pct_675` 10.94%, `precipitation_mm_675` 87.32%, `wind_direction_raw_675` 10.94%, `sdot_temp_c_median_1km` 3.16%, `sdot_temp_c_min_sensor_1km` 3.16%, `sdot_temp_c_max_sensor_1km` 3.16%, `sdot_humidity_pct_median_1km` 6.02%, `sdot_temp_sensors` 3.16%, `weather_source_675` 10.92%, `weather_source_sdot` 3.16%
- 타입: `datetime`:str, `date`:str, `hour`:int64, `api675_observed`:int64, `temperature_c_675`:float64, `humidity_pct_675`:float64, `precipitation_mm_675`:float64, `precipitation_value_present`:int64, `wind_direction_raw_675`:float64, `sdot_temp_c_median_1km`:float64, `sdot_temp_c_min_sensor_1km`:float64, `sdot_temp_c_max_sensor_1km`:float64, `sdot_temp_n_sensors`:int64, `sdot_humidity_pct_median_1km`:float64, `sdot_humidity_n_sensors`:int64, `sdot_temp_sensors`:str, `temp_availability`:str, `weather_source_675`:str, `weather_source_sdot`:str

### exit_on_subway_ready_v2.csv

- 출처: exit_on_subway_ready + 서울시 S-DoT 기상
- 행 26,280 / 열 43 / 기간 2025-01-01 ~ 2025-12-31 / 키 중복 0
- 결측률: `alighting_count` 0.27%, `holiday_name` 94.79%, `is_concert_day_enhanced` 9.32%, `concert_count_enhanced` 9.32%, `concert_count_is_lower_bound` 9.32%, `is_concert_day_original` 12.60%, `concert_count_original` 12.60%, `temperature_c_675` 10.14%, `humidity_pct_675` 10.14%, `precipitation_mm_675` 87.21%, `wind_direction_raw_675` 10.14%, `obs_parking_count_675` 10.14%, `obs_visitor_count_675` 10.14%, `obs_concert_audience_at_hour_675` 10.14%, `obs_concert_names_at_hour_675` 88.23%, `weather_source_675` 10.14%, `sdot_temp_c_median_1km` 3.23%, `sdot_temp_c_min_sensor_1km` 3.23%, `sdot_temp_c_max_sensor_1km` 3.23%, `sdot_humidity_pct_median_1km` 5.86%, `weather_source_sdot` 3.23%
- 타입: `date`:str, `hour`:int64, `line`:str, `station_name`:str, `station_code`:str, `boarding_count`:int64, `alighting_count`:float64, `count_definition`:str, `year`:int64, `month`:int64, `day`:int64, `day_of_week`:int64, `day_name`:str, `is_weekend`:int64, `is_holiday`:int64, `holiday_name`:str, `is_concert_day_enhanced`:float64, `concert_count_enhanced`:float64, `concert_count_is_lower_bound`:float64, `concert_status_enhanced`:str, `is_concert_day_original`:float64, `concert_count_original`:float64, `temperature_c_675`:float64, `humidity_pct_675`:float64, `precipitation_mm_675`:float64, `wind_direction_raw_675`:float64, `api675_observed`:int64, `precipitation_value_present`:int64, `obs_parking_count_675`:float64, `obs_visitor_count_675`:float64, `obs_concert_audience_at_hour_675`:float64, `obs_concert_names_at_hour_675`:str, `subway_source`:str, `concert_verification_source`:str, `weather_source_675`:str, `sdot_temp_c_median_1km`:float64, `sdot_temp_c_min_sensor_1km`:float64, `sdot_temp_c_max_sensor_1km`:float64, `sdot_temp_n_sensors`:int64, `sdot_humidity_pct_median_1km`:float64, `sdot_humidity_n_sensors`:int64, `temp_availability`:str, `weather_source_sdot`:str
