# 데이터 사전 (data/processed)

공통 사항:
- 인코딩은 UTF-8-SIG다.
- 결측은 빈 칸(NaN)이다.
- `date` 는 `YYYY-MM-DD` 형식이다.
- `hour` 는 0~23 정수(해당 1시간 구간의 시작 시각)다.

## subway_hourly.csv — 관측 단위: 날짜 × 시간대 × 호선 × 역
| 컬럼 | 의미 |
|---|---|
| date | 수송일자 |
| hour | 시작 시각. 1~8호선 `before_06`, `after_24` 구간은 결측 |
| time_slot | 정규화한 시간대 라벨 (`06-07`, `before_06`, `after_24` …) |
| time_slot_raw | 원본 컬럼명 (`06-07시간대`, `00시-01시` …) |
| line | 호선 ("5", "8", "9") |
| station_name | 정규화 역명 (올림픽공원 / 몽촌토성 / 한성백제) |
| station_code | 서울교통공사 역번호 (2556, 2814, 4136, 4135) |
| station_name_raw | 원본 역명 |
| boarding_count | 승차 인원(1~8호선) 또는 순승차 인원(9호선), 명 |
| alighting_count | 하차 인원(1~8호선) 또는 순하차 인원(9호선), 명 |
| count_definition | 원본 승하차 구분 정의 |
| source_file | 원본 파일명 |

## bus_route_hourly.csv — 관측 단위: 월 × 노선 × 정류장(순번) × 시간대
| 컬럼 | 의미 |
|---|---|
| year_month, year, month | 사용년월(YYYYMM)과 연·월 |
| hour | 시간대 (원본 `N시승차총승객수` 의 N) |
| route_no, route_name | 노선번호, 노선명 (원본) |
| stop_id | 표준버스정류장ID (= 정류소 마스터 NODE_ID) |
| ars_id | 버스정류장 ARS 번호 |
| stop_name_raw | 원본 역명. 괄호 안 숫자는 노선 내 정류장 순번 |
| boarding_count, alighting_count | 해당 월 해당 시간대의 승차·하차 총승객수(월 합계), 명 |
| source_file | 원본 파일명 |

## bus_hourly.csv — 관측 단위: 월 × 정류장 × 시간대 (노선 합계)
| 컬럼 | 의미 |
|---|---|
| year_month, year, month, hour | 위와 같음 |
| stop_id, ars_id, stop_name | 정류장 식별자와 마스터 정류소명 |
| lat, lon | 정류소 WGS84 좌표 (OA-15067) |
| distance_m | 올림픽공원 기준점(OA-394 좌표)까지의 Haversine 거리, m |
| boarding_count, alighting_count | 해당 정류장 전 노선의 월 합계 |
| n_routes, routes | 합산한 노선 수와 노선번호 목록 |
| observation_unit, source | 관측 단위 설명, 출처 |

## bus_stops_nearby.csv — 관측 단위: 정류장 (반경 1km 이내 44개)
| 컬럼 | 의미 |
|---|---|
| stop_id, ars_id, stop_name, lat, lon, stop_type | 정류소 마스터 값 |
| distance_m | 기준점까지 거리 |
| master_version | 좌표·명칭을 가져온 기준본 |
| versions_within_radius | 반경 안에 포함된 기준본 목록 |
| versions_present | 해당 정류소가 존재하는 기준본 목록 |
| radius_m, park_ref_lat, park_ref_lon | 반경과 기준점 |

## park_vehicle_weather_hourly.csv — 관측 단위: 시간 (API 675)
| 컬럼 | 의미 |
|---|---|
| datetime, date, hour | 원본 `ISSUED_DATE` (정시) |
| parking_count | 원본 '주차대수'. 입차/출차 구분 없음, 재고/유입 여부 미정의 |
| visitor_count | 원본 '방문객' (주차대수의 3배 또는 5배 값) |
| temperature_c | 원본 '기온' (단위 표기는 없으나 °C 범위의 값) |
| wind_direction_raw | 원본 '풍향' 값 그대로. 범위 0~8.4라 각도가 아님 → 의미 미확인 |
| precipitation_mm | 원본 '강수량' (단위 표기 없음). 공백은 결측 유지 |
| humidity_pct | 원본 '습도' |
| holiday_name_675 | 원본 '휴일' 명칭 |
| concert_names_raw | 원본 '공연명' (동시 공연은 쉼표로 이어짐) |
| concert_audience_count | 원본 '공연관람객수' (동시 공연은 합산값, 공연 없으면 0) |
| local_id_675, collected_date_675 | 원본 ID, 수집일 |
| year, month, day, day_of_week, is_weekend, is_holiday | 달력 파생 |
| source | 출처 |

## concerts_clean.csv — 관측 단위: 공연 × 개최일 (세션)
| 컬럼 | 의미 |
|---|---|
| session_id | `concert_id` + `_YYYYMMDD` |
| concert_id | 공연명 SHA-1 해시 앞 8자리 (`C` 접두) |
| concert_name | 정규화 공연명 |
| date | 개최일 (API 675에 공연명이 기록된 날짜) |
| concert_start_date, concert_end_date | 2025년 API 675에서 해당 공연명이 기록된 첫·마지막 날짜. 그 사이 모든 날 개최를 뜻하지 않음 |
| concert_days | 기록된 개최일 수 |
| flag_first_hour, flag_last_hour, flag_hours | 그날 공연명이 기록된 첫·마지막 시간대와 시간대 수. **실제 공연 시작/종료 시각이 아님** |
| audience_count | 그날 단독 공연이었고 관람객 수가 하나로 일정할 때만 원본 '공연관람객수' |
| audience_shared_with_concurrent | 동시 공연과 관람객 수가 합산된 시간대가 있으면 1 |
| concurrent_concerts | 같은 시간대에 함께 기록된 공연명 |
| venue, venue_source | 공연장소 (원본 미제공 → 전부 결측) |
| source | 출처 |

## concerts_daily.csv — 관측 단위: 날짜 (2025년 365일)
| 컬럼 | 의미 |
|---|---|
| date, year, month, day, day_of_week(0=월), is_weekend, is_holiday | 달력 |
| hours_observed_675 | 그날 API 675에 있는 시간 수 (0~24) |
| concert_count | 그날 기록된 서로 다른 공연 수. 판단 보류일은 결측 |
| concert_names | 공연명 목록 (` \| ` 구분) |
| is_concert_day | 1=공연 기록 있음, 0=24시간 모두 관측됐고 기록 없음, 결측=관측 누락으로 판단 보류 |
| concert_status | `concert_recorded` / `no_concert_full_coverage` / `unknown_partial_coverage` |
| source | 출처 |

## calendar_2025.csv / holidays_2025.csv
| 컬럼 | 의미 |
|---|---|
| date, year, month, day | 날짜 |
| day_of_week | 0=월 … 6=일 |
| day_name | 요일 이름 |
| is_weekend | 토·일=1 |
| is_holiday | 법정·관공서 공휴일=1 (대체·임시공휴일, 선거일 포함) |
| holiday_name | 공휴일 명칭 |

## exit_on_subway_master.csv — 관측 단위: 날짜 × 시간대 × 호선 × 역 (= subway_hourly 와 같음)
- subway_hourly 의 컬럼 전부
- calendar 컬럼: year, month, day, day_of_week, is_weekend, is_holiday, holiday_name
- concerts_daily 컬럼: is_concert_day, concert_count, concert_status, concert_names, hours_observed_675
- park 시간 단위 컬럼: parking_count, visitor_count, temperature_c, wind_direction_raw, precipitation_mm, humidity_pct
- `concert_names_at_hour`, `concert_audience_at_hour`: 같은 시각의 API 675 원본 공연명·관람객수
- `park_record_found`: 같은 (date, hour)의 API 675 레코드가 있으면 1. hour 결측 구간은 항상 0

## exit_on_bus_master.csv — 관측 단위: 월 × 정류장 × 시간대 (= bus_hourly 와 같음)
- bus_hourly 의 컬럼 전부
- 월별 달력 요약 컬럼:

| 컬럼 | 의미 |
|---|---|
| days_in_month | 해당 월 일수 |
| weekend_days_in_month | 주말 일수 |
| holiday_days_in_month | 공휴일 수 (주말과 겹친 공휴일 포함) |
| concert_days_in_month | is_concert_day=1 인 날 수 |
| concert_unknown_days_in_month | 공연 여부 판단 보류일 수 |
| concert_count_in_month | 판단 가능한 날의 concert_count 합계 |

## 참고·진단 파일
| 파일 | 내용 |
|---|---|
| concert_archive_api96.csv | API 96 공연정보 정제본 (2025년 자료 없음, 참고용) |
| rentals_api353.csv | API 353 대관정보 정제본 (일자 없음, 참고용) |
| _park_missing_hours.csv | API 675 누락 시간 목록 |
| _quarantine_subway9_duplicates.csv | 9호선 격리 행 |
| _preprocess_stats.json | 전처리 수치 |
| _quality_metrics.json | 품질검증 수치 |
