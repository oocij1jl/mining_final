# 변수 가용성 분류 (예측 시점 기준)

이 문서는 후속 분석에서 데이터 누출을 막기 위해 **각 변수를 언제 알 수 있는지**를 정리한다.
- 변수 선택 실험, 모델 학습, 변수 중요도 계산은 하지 않았다.
- 실제로 어떤 변수를 쓸지는 분석 팀이 정한다.

## 분류 기준
| 분류 | 의미 |
|---|---|
| `known_in_advance` | 예측 시점 이전에 확정되는 달력·일정 정보 |
| `forecast_required` | 사전 예측에 쓰려면 별도 예보값이 필요한 정보. 이 데이터셋에는 **실측값**만 있다. |
| `observed_after_event` | 해당 시간이 지나야 확정되는 관측값 |
| `uncertain` | 의미나 제공 시점이 원본 명세로 확인되지 않은 정보 |

## 변수별 분류 (`exit_on_subway_ready.csv` 기준, 다른 파일의 같은 의미 컬럼에도 적용)
| 변수 | 분류 | 근거·주의 |
|---|---|---|
| `date`, `year`, `month`, `day`, `day_of_week`, `day_name`, `hour` | known_in_advance | 달력 |
| `is_weekend` | known_in_advance | 달력 |
| `is_holiday`, `holiday_name` | known_in_advance | 법정·관공서 공휴일. ⚠ 2025-01-27 임시공휴일과 06-03 선거일은 지정·공고 시점 이전에는 알 수 없다. 예측 시점이 지정 이전이면 주의해야 한다. |
| `is_concert_day_enhanced` | known_in_advance (조건부) | 공연 일정은 보통 사전 공지된다(KSPO 공식 일정 등). 단 이 값은 **사후 기록**(API 675 관람객 기록)과 공식 일정으로 만든 것이다. 사전 공지 시점, 취소·변경 여부는 반영되지 않았다. |
| `concert_count_enhanced` | known_in_advance (조건부) | 위와 같다. `concert_count_is_lower_bound=1` 이면 실제보다 적을 수 있다. |
| `concert_status_enhanced`, `is_concert_day_original`, `concert_count_original` | known_in_advance (조건부) | 데이터 상태 정보다. 미확정(`unknown_partial_coverage`)은 결측으로 남아 있다. |
| `concerts_enhanced.official_start_time`, `official_venue` | known_in_advance | 공식 일정에 공지된 시작 시각과 장소. 공지 이후 변경됐을 수 있다. |
| `flag_first_hour`, `flag_last_hour` (concerts_clean/enhanced) | uncertain | API 675에 공연명이 기록된 시간대다. 실제 공연 시각이 아니고, 기록 규칙도 명세에 없다. |
| `temperature_c_675` | forecast_required | 실측값이다. 사전 예측에 쓰려면 기상 예보로 바꿔 넣어야 한다. 관측 지점과 산출 방식은 명세에 없다. |
| `humidity_pct_675` | forecast_required | 위와 같다. |
| `precipitation_mm_675` | forecast_required + uncertain | 실측값이다. 빈칸(관측 행의 85.8%)이 무강수인지는 공식 명세로 확인되지 않았다. |
| `sdot_temp_c_*`, `sdot_humidity_pct_median_1km` (S-DoT) | forecast_required | 실측값이다. 사전 예측에는 예보값이 필요하다. 675와 지점·장비가 다르다(기온 평균 +1.3℃, 습도 −5.2%p). |
| `sdot_temp_n_sensors`, `sdot_humidity_n_sensors`, `temp_availability` | uncertain(데이터 품질 플래그) | 센서 수와 출처 표시일 뿐 설명변수가 아니다. 10월에 S-DoT 결측이 몰려 있다. |
| `wind_direction_raw_675` | uncertain | 라벨은 '풍향'인데 값이 0~8.4다. 각도가 아니어서 의미를 확인하지 못했다. |
| `obs_parking_count_675` | observed_after_event + uncertain | 해당 시간이 지나야 확정된다. 시점 재고량인지 시간당 입차량인지 확인되지 않았다(의미를 확정하지 않음). |
| `obs_visitor_count_675` | observed_after_event + uncertain | parking_count의 정확히 3배 또는 5배다. **독립 관측치가 아닐 가능성이 높다.** |
| `obs_concert_audience_at_hour_675` | observed_after_event | 실제 관람객 수다. 사전 예측에 쓸 수 있다고 가정하면 안 된다. 동시 공연은 합산되어 있다. |
| `obs_concert_names_at_hour_675` | observed_after_event | 해당 시각 675 기록이다. 공연명 자체는 사전에 알 수 있지만, 이 컬럼은 사후 기록이다. |
| `concerts_enhanced.audience_count` | observed_after_event | 같은 이유 |
| `boarding_count`, `alighting_count` (지하철) | observed_after_event | 예측 대상 후보다. 같은 시각 값을 설명변수로 쓰면 누출이다. 과거 시차 값만 사용 가능하다. |
| `boarding_count`, `alighting_count` (버스, 월 합계) | observed_after_event | 월이 끝나야 확정된다. 일·시간 단위 예측의 같은 달 설명변수로 쓰면 누출이다. |
| `days_in_month`, `weekend_days_in_month`, `holiday_days_in_month` | known_in_advance | 달력 |
| `concert_days_in_month(_enhanced)`, `concert_unknown_days_in_month(_enhanced)` | known_in_advance (조건부) | 공연 일정 기반이다. 미확정일은 별도 컬럼으로 분리했다. |
| `api675_observed`, `precipitation_value_present`, `park_record_found` | uncertain(데이터 품질 플래그) | 관측 여부 표시일 뿐 설명변수가 아니다. 누락 패턴이 기간(11~12월)에 몰려 있으니 주의해야 한다. |
| `count_definition`, `*_source`, `verification_source` | 메타데이터 | 설명변수 아님 |
