# 데이터 품질검증 보고서

> `scripts/validate_data.py` 가 자동 생성. 품질 판단만 기록하며 교통수요에 대한 해석은 포함하지 않는다.

## 1. 원본 → 정제 행 수

| 데이터 | 원본 행 수 | 대상 추출/정제 후 | 비고 |
|---|---:|---:|---|
| 지하철 1~8호선 | 199,424 | 1,460 (대상역 승/하차 행) | 빈 행 134개 제거, 동일 파일 2개 중 1개 사용 |
| 지하철 9호선 2·3단계 (2025) | 9,490 | 1,456 | 값이 다른 중복키 4행 격리 |
| subway_hourly (long) | - | 32,120 | 날짜×시간대×호선×역 |
| 버스 2025 (12개월) | 509,498 | 1,917 (반경 1km 정류장) | 노선×정류장×월 |
| bus_route_hourly (long) | - | 46,008 | 월×노선×정류장×시간 |
| bus_hourly | - | 11,088 | 월×정류장×시간 |
| API 675 차량·공연·날씨 | 7,803 | 7,803 | 기대 8,760시간 중 957시간 원본 누락 |
| API 96 공연정보 | 2,502 | 2,502 | 2025년 공연 0건(참고용) |
| API 353 대관정보 | 717 | 717 | 일자 정보 없음(참고용) |
| concerts_clean | - | 251 | 공연 105개 × 날짜 |

## 2. 파일별 프로파일

### concerts_clean.csv

- 행 251 / 컬럼 16
- 기간: 2025-01-01 ~ 2025-12-20
- 전체 행 중복: 0 / 키['session_id'] 중복: 0
- 비정상값(규칙 위반) 건수: {'audience_count': 0}
- 결측: `audience_count` 196 (78.09%), `concurrent_concerts` 55 (21.91%), `venue` 251 (100.00%), `venue_source` 251 (100.00%)
- 타입: `session_id`:str, `concert_id`:str, `concert_name`:str, `date`:str, `concert_start_date`:str, `concert_end_date`:str, `concert_days`:int64, `flag_first_hour`:int64, `flag_last_hour`:int64, `flag_hours`:int64, `audience_count`:float64, `audience_shared_with_concurrent`:int64, `concurrent_concerts`:str, `venue`:float64, `venue_source`:float64, `source`:str

### concerts_daily.csv

- 행 365 / 컬럼 13
- 기간: 2025-01-01 ~ 2025-12-31
- 전체 행 중복: 0 / 키['date'] 중복: 0
- 비정상값(규칙 위반) 건수: 해당 컬럼 없음
- 결측: `concert_count` 46 (12.60%), `concert_names` 229 (62.74%), `is_concert_day` 46 (12.60%)
- 타입: `date`:str, `year`:int64, `month`:int64, `day`:int64, `day_of_week`:int64, `is_weekend`:int64, `is_holiday`:int64, `hours_observed_675`:int64, `concert_count`:float64, `concert_names`:str, `is_concert_day`:float64, `concert_status`:str, `source`:str

### subway_hourly.csv

- 행 32,120 / 컬럼 12
- 기간: 2025-01-01 ~ 2025-12-31
- 전체 행 중복: 0 / 키['date', 'time_slot', 'line', 'station_code'] 중복: 0
- 비정상값(규칙 위반) 건수: {'boarding_count': 0, 'alighting_count': 0, 'hour': 0}
- 결측: `hour` 1,460 (4.55%), `alighting_count` 96 (0.30%)
- 타입: `date`:str, `hour`:float64, `time_slot`:str, `time_slot_raw`:str, `line`:str, `station_name`:str, `station_code`:str, `station_name_raw`:str, `boarding_count`:int64, `alighting_count`:float64, `count_definition`:str, `source_file`:str

### bus_hourly.csv

- 행 11,088 / 컬럼 16
- 기간: 202501 ~ 202512
- 전체 행 중복: 0 / 키['year_month', 'hour', 'stop_id'] 중복: 0
- 비정상값(규칙 위반) 건수: {'boarding_count': 0, 'alighting_count': 0, 'hour': 0, 'distance_m': 0}
- 결측: 없음
- 타입: `year_month`:str, `year`:int64, `month`:int64, `hour`:int64, `stop_id`:str, `boarding_count`:int64, `alighting_count`:int64, `n_routes`:int64, `routes`:str, `ars_id`:str, `stop_name`:str, `lat`:float64, `lon`:float64, `distance_m`:float64, `observation_unit`:str, `source`:str

### bus_route_hourly.csv

- 행 46,008 / 컬럼 12
- 기간: 202501 ~ 202512
- 전체 행 중복: 0 / 키['year_month', 'route_no', 'stop_id', 'stop_name_raw', 'hour'] 중복: 0
- 비정상값(규칙 위반) 건수: {'boarding_count': 0, 'alighting_count': 0, 'hour': 0}
- 결측: 없음
- 타입: `year_month`:str, `year`:int64, `month`:int64, `hour`:int64, `route_no`:str, `route_name`:str, `stop_id`:str, `ars_id`:str, `stop_name_raw`:str, `boarding_count`:int64, `alighting_count`:int64, `source_file`:str

### park_vehicle_weather_hourly.csv

- 행 7,803 / 컬럼 21
- 기간: 2025-01-01 ~ 2025-12-31
- 전체 행 중복: 0 / 키['datetime'] 중복: 0
- 비정상값(규칙 위반) 건수: {'parking_count': 0, 'visitor_count': 0, 'concert_audience_count': 0, 'humidity_pct': 0, 'precipitation_mm': 0, 'temperature_c': 0, 'hour': 0}
- 결측: `temperature_c` 1 (0.01%), `wind_direction_raw` 1 (0.01%), `precipitation_mm` 6,692 (85.76%), `humidity_pct` 1 (0.01%), `holiday_name_675` 7,371 (94.46%), `concert_names_raw` 7,030 (90.09%)
- 타입: `datetime`:str, `date`:str, `hour`:int64, `parking_count`:int64, `visitor_count`:int64, `temperature_c`:float64, `wind_direction_raw`:float64, `precipitation_mm`:float64, `humidity_pct`:float64, `holiday_name_675`:str, `concert_names_raw`:str, `concert_audience_count`:int64, `local_id_675`:int64, `collected_date_675`:str, `year`:int64, `month`:int64, `day`:int64, `day_of_week`:int64, `is_weekend`:int64, `is_holiday`:int64, `source`:str

### exit_on_subway_master.csv

- 행 32,120 / 컬럼 33
- 기간: 2025-01-01 ~ 2025-12-31
- 전체 행 중복: 0 / 키['date', 'time_slot', 'line', 'station_code'] 중복: 0
- 비정상값(규칙 위반) 건수: {'boarding_count': 0, 'alighting_count': 0, 'parking_count': 0, 'visitor_count': 0, 'humidity_pct': 0, 'precipitation_mm': 0, 'temperature_c': 0, 'hour': 0}
- 결측: `hour` 1,460 (4.55%), `alighting_count` 96 (0.30%), `holiday_name` 30,448 (94.79%), `is_concert_day` 4,048 (12.60%), `concert_count` 4,048 (12.60%), `concert_names` 20,152 (62.74%), `parking_count` 4,706 (14.65%), `visitor_count` 4,706 (14.65%), `temperature_c` 4,708 (14.66%), `wind_direction_raw` 4,708 (14.66%), `precipitation_mm` 28,218 (87.85%), `humidity_pct` 4,708 (14.66%), `concert_names_at_hour` 29,028 (90.37%), `concert_audience_at_hour` 4,706 (14.65%)
- 타입: `date`:str, `hour`:float64, `time_slot`:str, `time_slot_raw`:str, `line`:str, `station_name`:str, `station_code`:str, `station_name_raw`:str, `boarding_count`:int64, `alighting_count`:float64, `count_definition`:str, `source_file`:str, `year`:int64, `month`:int64, `day`:int64, `day_of_week`:int64, `is_weekend`:int64, `is_holiday`:int64, `holiday_name`:str, `is_concert_day`:float64, `concert_count`:float64, `concert_status`:str, `concert_names`:str, `hours_observed_675`:int64, `parking_count`:float64, `visitor_count`:float64, `temperature_c`:float64, `wind_direction_raw`:float64, `precipitation_mm`:float64, `humidity_pct`:float64, `concert_names_at_hour`:str, `concert_audience_at_hour`:float64, `park_record_found`:int64

### exit_on_bus_master.csv

- 행 11,088 / 컬럼 22
- 기간: 202501 ~ 202512
- 전체 행 중복: 0 / 키['year_month', 'hour', 'stop_id'] 중복: 0
- 비정상값(규칙 위반) 건수: {'boarding_count': 0, 'alighting_count': 0, 'hour': 0, 'distance_m': 0}
- 결측: 없음
- 타입: `year_month`:str, `year`:int64, `month`:int64, `hour`:int64, `stop_id`:str, `boarding_count`:int64, `alighting_count`:int64, `n_routes`:int64, `routes`:str, `ars_id`:str, `stop_name`:str, `lat`:float64, `lon`:float64, `distance_m`:float64, `observation_unit`:str, `source`:str, `days_in_month`:int64, `weekend_days_in_month`:int64, `holiday_days_in_month`:int64, `concert_days_in_month`:int64, `concert_unknown_days_in_month`:int64, `concert_count_in_month`:float64

### calendar_2025.csv

- 행 365 / 컬럼 9
- 기간: 2025-01-01 ~ 2025-12-31
- 전체 행 중복: 0 / 키['date'] 중복: 0
- 비정상값(규칙 위반) 건수: 해당 컬럼 없음
- 결측: `holiday_name` 346 (94.79%)
- 타입: `date`:str, `year`:int64, `month`:int64, `day`:int64, `day_of_week`:int64, `day_name`:str, `is_weekend`:int64, `holiday_name`:str, `is_holiday`:int64

### bus_stops_nearby.csv

- 행 44 / 컬럼 13
- 기간: - ~ -
- 전체 행 중복: 0 / 키['stop_id'] 중복: 0
- 비정상값(규칙 위반) 건수: {'distance_m': 0}
- 결측: 없음
- 타입: `stop_id`:str, `ars_id`:str, `stop_name`:str, `lat`:float64, `lon`:float64, `distance_m`:float64, `stop_type`:str, `master_version`:int64, `versions_within_radius`:str, `versions_present`:str, `radius_m`:int64, `park_ref_lat`:float64, `park_ref_lon`:float64

## 3. 결합 검증

- exit_on_subway_master: 결합 전 32,120 → 결합 후 32,120 (행 수 폭증 없음: True)
- exit_on_bus_master: 결합 전 11,088 → 결합 후 11,088 (행 수 폭증 없음: True)
- 공연정보(날짜) 매칭률: 100.00% (그중 공연 여부가 확정된 행 비율 87.40%)
- 날씨·차량(시간) 매칭률: 전체 행 85.35%, 1시간 단위 시간대 행 89.41%
- 기온 값 존재율(지하철 마스터): 85.34%
- 버스 마스터 월별 달력 매칭률: 100.00%

## 4. 관측치 수

### 지하철 역별

| 호선 | 역 | 역번호 | 행 수 |
|---|---|---|---:|
| 5 | 올림픽공원 | 2556 | 7,300 |
| 8 | 몽촌토성 | 2814 | 7,300 |
| 9 | 올림픽공원 | 4136 | 8,760 |
| 9 | 한성백제 | 4135 | 8,760 |

### 버스 정류장별 (월×시간 행 수)

| 정류장ID | 정류장명 | 행 수 | 개월 수 |
|---|---|---:|---:|
| 123000024 | 풍납동극동.쌍용아파트 | 288 | 12 |
| 123000025 | 풍납중학교 | 288 | 12 |
| 123000026 | 풍성중학교.잠실올림픽아이파크 | 288 | 12 |
| 123000033 | 올림픽대교남단 | 288 | 12 |
| 123000034 | 잠실파크리오아파트상가.올림픽회관 | 288 | 12 |
| 123000038 | 몽촌토성역 | 288 | 12 |
| 123000122 | 한성백제역4번출구 | 288 | 12 |
| 123000128 | 올림픽베어스타운아파트앞 | 288 | 12 |
| 123000132 | 올림픽공원남2문 | 288 | 12 |
| 123000133 | 올림픽공원장미광장 | 288 | 12 |
| 123000142 | 올림픽회관 | 288 | 12 |
| 123000143 | 풍납동극동.쌍용아파트 | 288 | 12 |
| 123000144 | 서울체육중.고등학교 | 288 | 12 |
| 123000149 | 올림픽공원장미광장 | 288 | 12 |
| 123000150 | 올림픽공원남2문 | 288 | 12 |
| 123000151 | 몽촌토성역.한성백제역 | 288 | 12 |
| 123000152 | 보성중고등학교 | 288 | 12 |
| 123000153 | 보성중고등학교 | 288 | 12 |
| 123000154 | 올림픽공원역 | 288 | 12 |
| 123000155 | 올림픽공원역 | 288 | 12 |
| 123000156 | 올림픽공원테니스장 | 288 | 12 |
| 123000305 | 몽촌토성역.한성백제역 | 288 | 12 |
| 123000342 | 풍납중학교앞 | 288 | 12 |
| 123000353 | 올림픽대교남단교차로 | 288 | 12 |
| 123000376 | 풍납현대아파트 | 288 | 12 |
| 123000584 | 한성백제박물관 | 288 | 12 |
| 123000610 | 잠실4동주민센터.파크리오B상가 | 288 | 12 |
| 123900003 | 풍납동극동.쌍용아파트 | 144 | 6 |
| 123900006 | 송파.잠실세무서 | 288 | 12 |
| 124000088 | 오륜교회앞 | 288 | 12 |
| 124000119 | JYP엔터테인먼트.윤선생영어교실 | 288 | 12 |
| 124000120 | JYP엔터테인먼트.윤선생영어교실 | 288 | 12 |
| 124000171 | 강동보건소앞 | 288 | 12 |
| 124000172 | 강동보건소건너 | 288 | 12 |
| 124000173 | 한양수자인아파트 | 288 | 12 |
| 124000174 | 한양수자인아파트 | 288 | 12 |
| 124000196 | 강동구청역.농협중앙회 | 288 | 12 |
| 124000422 | 성내유수지체육공원 | 288 | 12 |
| 124000423 | 현대토파즈아파트 | 288 | 12 |

- 반경 1km 이내지만 2025년 승하차 기록이 없는 정류장: ['123000538', '123000641', '123000642', '123000643', '124000353']

## 5. 공연 날짜 상태

- {'no_concert_full_coverage': 183, 'concert_recorded': 136, 'unknown_partial_coverage': 46}
  - `unknown_partial_coverage`: API 675 의 해당 날짜 24시간 중 일부가 누락되어 공연 기록이 없어도 비공연일로 확정하지 않음

## 6. 품질상 판단

- 지하철: 대상 4개 역 모두 365일 관측. 9호선 2025-03-21, 2025-06-21 순하차는 원본 중복/날짜 라벨 문제로 결측(격리 파일 참고).
- 지하철 1~8호선은 `06시이전`, `24시이후` 구간이 1시간 단위가 아니므로 `hour` 결측, `time_slot` 으로 보존. 9호선과 시간대 체계가 다름.
- 차량·날씨(API 675): 원본에서 957시간 누락(특히 2025-11월 중후반, 12월 일부). 강수량 공백은 원본 공백이며 0 으로 대체하지 않음.
- `wind_direction_raw` 값 범위 [0.0, 8.4] — 원본 라벨은 '풍향'이나 각도(0~360) 범위가 아님. 의미 확인 필요.
- 방문객/주차대수 비율 상위 값: {3.0: 5224, 5.0: 2579} — `visitor_count` 는 주차대수에 고정 배수를 곱한 값으로 보임(원본 산식 미공개).
- 버스: 원본이 **월 단위 합계**(사용년월)이므로 일별·공연일별 결합 불가. 날씨는 시간 단위가 맞지 않아 버스 마스터에 결합하지 않음.
- 공연 장소: API 675 는 장소 미제공, API 96/353 은 2025년 공연과 제목 일치 0건 → `venue` 전부 결측.
