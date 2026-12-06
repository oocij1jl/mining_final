# EXIT ON — R 데이터 분석·모델링 실행 결과

이 문서는 보고서 담당자에게 전달하는 분석 결과 기록이다. 최종 PDF는 생성하지 않았다. 모든 최종 표·그래프·모델은 R에서 직접 실행했다. `scripts/run_analysis.py`와 `protocol.md`는 전환 이전의 미실행 참고 초안이다. 최종 설정은 `protocol_R.md`다.

## 1. 연구 질문과 확인된 결론

연구 질문: 공연 일정 정보와 기상정보를 추가하면 올림픽공원 주변 지하철의 시간대별 승차 인원 예측 성능이 개선되는가?

- 검증 MAE로 선택한 주 회귀모델: `regression_ranger_A`. 테스트 MAE **106.94명/시간**, RMSE **334.21명/시간**, R² **0.4551**.
- 훈련 역·요일·시간 평균 기준모델 테스트 MAE는 101.89명/시간이다. 주 모델의 기준모델 대비 MAE 감소율은 -4.96%다(음수이면 악화).
- 검증 F1로 선택한 주 분류모델: `classification_ranger_B`. 테스트 F1 **0.0000**, Precision **0.0000**, Recall **0.0000**, Accuracy **0.7056**.
- **일관된 예측 성능 개선은 확인되지 않았다.** 주 Random Forest의 A→C 비교에서는 RMSE는 감소했지만 MAE는 증가했다. 단순 역·요일·시간 평균 기준모델이 주 A/B/C 학습모델 모두보다 테스트 MAE가 낮았다. 공연정보가 일부 비교에서 오차를 줄였다는 결과와 전체 모델이 유용하다는 판단을 구분해야 한다.
- **분류는 고수요 탐지에 실패했다.** 주 A/B/C 및 강수 민감도 모델 모두 테스트 예측 양성이 0개였다. 정확도 70.56%는 전부 일반 수요로 예측해 얻은 값이며, 고수요 1399개를 모두 놓쳤다. 테스트를 보고 임계값을 변경하지 않았다.
- 공연·기상 정보의 기여는 아래 동일 알고리즘 A/B/C 비교 수치로 판단한다. 관측 기상과 사후 재구성 일정에 조건부인 결과이며, 공연의 인과 효과 또는 실제 예보를 사용하는 운영 성능을 입증하지 않는다.

## 2. 입력 데이터와 검증

- 프로젝트 루트: `/Users/minseo/Desktop/mining final`.
- 주 입력: `data/processed/exit_on_subway_ready_v2.csv`. 날짜 × 1시간 구간 시작 시각(06~23) × 호선 × 역.
- 2025-01-01~12-31, 26,280행 × 43열. 5호선 올림픽공원, 8호선 몽촌토성, 9호선 한성백제·올림픽공원. 두 올림픽공원역은 구분한다.
- 승차 인원 결측 0, 키 중복 0, 매일 72행. 원본 정제본 32,120행 중 시간대가 불일치하는 5,840행은 공통 시간대 파일에 이미 포함되지 않았다.
- 원본 승차·하차 값 보존, 달력·공연·기상 결합, S-DoT 중앙값 재계산, API 675 XML 8페이지의 7,803개 ID 및 시각을 R로 검증했다. 원본과 문서 SHA-256을 실행 전후 비교했다.
- 신규 자료 수집이나 기존 전처리 재실행은 하지 않았다. 정제 CSV를 직접 읽었다. 원본 지하철·S-DoT ZIP·공식 일정 JSON은 출처 추적 및 해시 검증용이며 전체 전처리를 다시 수행한 것은 아니다.
- 정확한 절대 경로·크기·SHA-256 및 원본/검증용 구분은 `manifest.json`의 `inputs`와 아래 목록에 기록했다.

### 제외한 관측치

| exclusion_reason | rows | days |
| --- | --- | --- |
| concert_unknown | 2448 | 34 |
| included | 23616 | 328 |
| official_schedule_conflict | 216 | 3 |

- 전체 승차량 EDA·기상 결측 분석은 26,280행을 사용한다. 공연 비교 및 모든 학습·평가는 미확정 34일/2,448행과 충돌 3일/216행을 제외한 **328일/23,616행**이다.
- 충돌 제외일은 2025-06-13, 10-24, 11-07이다. 공식 일정에 행사가 있지만 675의 비공연 판정과 충돌한다. 원값을 수정하지 않고 분석 표본에서 제외했다.
- 미확정일은 비공연일로 대체하지 않았다. 기상 결측 때문에 추가로 행을 제외하지 않았다. `tables/row_membership.csv`에 모든 원행의 분할 및 제외 사유가 있다.

### 기존 한계의 현재 상태

| 항목 | R 검증 및 최종 처리 |
| --- | --- |
| 공연 미확정 | 46일 중 12일 보완되어 34일 잔존. 전체 원데이터 공연 148일/비공연 183일/미확정 34일. 충돌 3일은 별도 제외. |
| API 675 누락 | 8,760시간 중 957시간 누락. 로컬 XML 7,803건 및 연속 ID를 재검증. 과거 제공기관 재조회는 인수인계 기록에 의존하며 이번 분석에서 API를 재호출하지 않음. |
| 시간대 정의 | 06~23시 18개 구간 일치. 9호선 순승차 정의와 일반 승차 정의 차이는 남아 있음. |
| 기상 결측 | S-DoT 별도 관측값 사용. 675 기온·습도로 채우지 않음. 강수 단위·빈칸 의미 미확인으로 주 모델에서 제외. |
| 공연 시작·종료 | 시작시각 237/251 세션 확보. 실제 종료시각은 미확보. 이 분석의 입력에는 시작·종료시각을 넣지 않음. |
| 9호선 오류 | 격리 원행 4개 확인. 03-21·06-21의 하차 72칸 결측 유지. 목표 승차는 결측 없음. 날짜를 임의 수정하지 않음. |
| 버스 | 월 × 정류장 × 시간 합계. 월 합계 보조 그래프만 작성하며 지하철에 결합하지 않음. |

### 주요 결측

| variable | missing_rows | total_rows | missing_pct |
| --- | --- | --- | --- |
| is_concert_day_enhanced | 2448.00 | 26280.00 | 9.32 |
| concert_count_enhanced | 2448.00 | 26280.00 | 9.32 |
| temperature_c_675 | 2664.00 | 26280.00 | 10.14 |
| humidity_pct_675 | 2664.00 | 26280.00 | 10.14 |
| precipitation_mm_675 | 22920.00 | 26280.00 | 87.21 |
| sdot_temp_c_median_1km | 848.00 | 26280.00 | 3.23 |
| sdot_humidity_pct_median_1km | 1540.00 | 26280.00 | 5.86 |

문서의 과거 중간 기록에는 `weather_hourly_enhanced.csv`가 없다고 되어 있으나 이후 완료본이 실제 존재하며 결합 일치 검증을 통과했다. 이 최신 완료본을 사용했다. 인수인계의 “미확정일이 11-11 이후에 몰림”은 완전한 구간 설명이 아니다. 실제 월별 미확정일은 1월 2, 3월 1, 4월 1, 6월 1, 7월 1, 9월 4, 11월 10, 12월 14일이다.

## 3. 목표변수·입력변수·누출 방지

- 회귀 목표 `boarding_count`: 실제 승차 인원, 단위 명/역·시간. 9호선은 원본 순승차를 사용한다.
- A: 호선·역 결합 범주, 월의 sin/cos, 요일 범주, 시간 범주, 주말, 공휴일.
- B: A + `sdot_temp_c_median_1km`(℃), `sdot_humidity_pct_median_1km`(%).
- C: B + `is_concert_day_enhanced`, `concert_count_enhanced`.
- `B_rain`/`C_rain`: 기록 강수값 `precipitation_mm_675` 추가 민감도 분석. 원본 명세의 단위가 미확인이라 mm 측정치로 단정하지 않는다. 단위 명칭을 가진 정제 컬럼이라는 사실과 실제 단위 검증을 구분한다.
- `lm`과 `glm`에서 주말 항은 요일 더미와 정확히 중복되므로 생략했다. 요일을 통해 주말 정보는 유지된다. 호선·역 범주에는 각각의 정보가 모두 보존된다.
- 월은 `sin(2π×month/12)`, `cos(2π×month/12)`로 변환했다. 훈련에서 관측되지 않은 후반기 월의 범주 처리 문제를 피하지만 1년만의 계절 일반화라는 한계가 있다.
- 수치 결측 대체 중앙값과 평균·표준편차는 훈련 행에서만 구했다. 범주 수준도 훈련에서만 정했다. 모든 모델에 동일 전처리를 적용했다. 대체값은 `tables/training_preprocessing.csv`에 있다. 강수 결측을 0으로 지정하지 않았다.
- 실측 관람객·주차대수·방문객·동시각 하차량·품질 플래그·센서 수는 제외했다. 공연 건수 하한 여부는 입력이 아니라 하위집단 평가에만 사용했다.
- 기상은 예보가 아닌 관측값이며 공연 여부는 사후 기록과 공식 일정의 결합이다. 공지 시점, 취소·변경 이력은 검증되지 않아 엄밀한 사전 예측 재현이라고 부를 수 없다.

## 4. 시간순 분할과 고수요 라벨

| split | start | end | rows | days | concert_days | nonconcert_days | positive | negative | positive_rate |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| test | 2025-10-01 | 2025-12-28 | 4752.0000 | 66.0000 | 40.0000 | 26.0000 | 1399.0000 | 3353.0000 | 0.2944 |
| train | 2025-01-01 | 2025-07-30 | 14760.0000 | 205.0000 | 85.0000 | 120.0000 | 2947.0000 | 11813.0000 | 0.1997 |
| validation | 2025-08-01 | 2025-09-29 | 4104.0000 | 57.0000 | 23.0000 | 34.0000 | 762.0000 | 3342.0000 | 0.1857 |

- 표의 start/end는 제외 후 실제 남은 날짜 범위다. 사전 분할 경계는 각각 07-31, 09-30, 12-31이며 해당 경계일이 미확정이면 표의 실제 마지막 날짜는 앞당겨진다.
- 최초 후보인 11~12월 테스트에는 확정 비공연일이 9일뿐이었다. 10월까지 포함하면 충돌 제외 후 공연 40일/비공연 26일로 비교 구성이 개선된다. 성능 확인 전에 이 기간으로 고정했다.
- 동일 날짜는 단 하나의 분할에만 속한다. A/B/C 및 강수 민감도 실험의 학습·검증·테스트 행은 정확히 동일하다.
- 고수요(1)는 훈련 호선·역·요일·시간 조합별 승차 인원 80백분위수(type=7 선형 보간)를 **엄격히 초과**한 경우다. 504개 조합의 훈련 표본은 최소 28개, 최대 30개다. 라벨 임계값은 검증·테스트에서도 고정했다.
- 저장된 임계값과 행별 라벨: `tables/training_thresholds_and_baseline.csv`, `tables/classification_labels.csv`.
- 클래스 가중치와 분류 확률 임계값은 튜닝하지 않았다. 확률 >=0.5를 양성으로 판단한다. 훈련과 테스트의 양성 비율 변화를 함께 확인해야 하며 정확도만으로 평가하지 않는다.
- 모든 하이퍼파라미터는 사전 고정했다. 검증에서는 주 A/B/C 중 MAE 최소 회귀 및 F1 최대 분류를 선택하고, 선택을 파일로 저장한 후 테스트를 평가했다. 검증을 합친 재학습은 하지 않았다.
- 테스트 재평가는 저장된 RDS 예측·CSV 수치 재현 확인용이며 모델·기간·변수·설정 수정에 쓰지 않는다.

## 5. EDA 주요 결과

| station_line | rows | mean | median | sd | p90 | p95 | p99 | max |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 5  /  올림픽공원 | 6570.00 | 301.03 | 267.00 | 236.60 | 508.00 | 590.55 | 1477.31 | 2672.00 |
| 8  /  몽촌토성 | 6570.00 | 397.97 | 332.00 | 231.83 | 783.00 | 910.00 | 1111.62 | 1832.00 |
| 9  /  한성백제 | 6570.00 | 175.52 | 146.00 | 128.75 | 359.10 | 415.00 | 578.31 | 3823.00 |
| 9  /  올림픽공원 | 6570.00 | 501.87 | 347.00 | 614.51 | 836.10 | 994.00 | 3985.41 | 8069.00 |

- 5 | 올림픽공원의 연간 평균 승차량 최대 시간대는 08~09시, 430.53명/시간이다.
- 8 | 몽촌토성의 연간 평균 승차량 최대 시간대는 18~19시, 836.96명/시간이다.
- 9 | 한성백제의 연간 평균 승차량 최대 시간대는 08~09시, 403.77명/시간이다.
- 9 | 올림픽공원의 연간 평균 승차량 최대 시간대는 21~22시, 895.92명/시간이다.
- 비공연일 관측의 주말 구성비는 0.00%다.
- 공연일 관측의 주말 구성비는 70.27%다.
- 각 날짜가 동일한 4개 호선·역과 18시간을 포함하므로 공연/비공연의 역 구성비는 동일하다. 요일·월 구성은 다르며 시간·역별 비조정 비교만으로 인과 효과를 주장할 수 없다.
- 기온·강수 산점도와 상관계수는 관측값이 있는 행만 대상으로 한다. 기상 결측 패턴이 계절과 관련되어 선택 편향 가능성이 있다.
- 큰 승차량을 오류로 단정하여 제거하지 않았다. 상자그림의 이상치 표시 생략과 모델 학습에서 행을 제외하는 것은 다르다.

### 그래프 경로

- `figures/01_station_distribution.png`: 역·호선별 승차 분포.
- `figures/02_hourly_mean.png`: 시간대별 평균.
- `figures/03_weekday_hour_heatmap.png`: 요일·시간 히트맵.
- `figures/04_concert_distribution.png`, `05_concert_hourly.png`: 공연 비교.
- `figures/06_weather_relationship.png`: 기온·기록 강수값 관계.
- `figures/07_missingness.png`: 변수별 결측.
- `figures/08_regression_comparison.png`, `08_classification_comparison.png`: 모델 성능.
- `figures/09_confusion_matrices.png`: 모든 주 분류모델 혼동행렬.
- `figures/10_actual_vs_predicted.png`, `11_daily_actual_predicted.png`: 검증으로 선택한 회귀모델의 실제·예측 비교.
- `figures/12_bus_monthly.png`: 월간 버스 수요 보조 분석.

## 6. 회귀 성능

MAE/RMSE 단위는 명/역·시간, R²는 무차원이다. 모든 평가 행을 같은 가중치로 계산한다. R²는 테스트 실제값의 평균을 기준으로 계산하며 음수일 수 있다. 호선 정의 차이 때문에 원값을 합친 이용객 총수로 해석하지 않는다.

### 최종 테스트

| model | feature_group | MAE | RMSE | R2 |
| --- | --- | --- | --- | --- |
| lm | A | 181.2464 | 428.4287 | 0.1045 |
| lm | B | 181.3630 | 428.1712 | 0.1056 |
| lm | C | 179.8110 | 425.6185 | 0.1162 |
| ranger | A | 106.9374 | 334.2104 | 0.4551 |
| ranger | B | 109.1580 | 339.5091 | 0.4377 |
| ranger | C | 108.1142 | 324.4614 | 0.4864 |
| rpart | A | 142.2493 | 344.6187 | 0.4206 |
| rpart | B | 148.6403 | 372.9942 | 0.3213 |
| rpart | C | 149.5608 | 369.8136 | 0.3328 |
| GlobalMean | baseline | 217.5170 | 453.4080 | -0.0029 |
| StationWeekdayHourMean | baseline | 101.8866 | 311.1163 | 0.5278 |

### 검증(모델 선택 근거)

| model | feature_group | MAE | RMSE | R2 |
| --- | --- | --- | --- | --- |
| lm | A | 142.1523 | 314.6866 | 0.2069 |
| lm | B | 142.2687 | 314.5466 | 0.2076 |
| lm | C | 143.6579 | 314.6783 | 0.2070 |
| ranger | A | 71.2830 | 242.1952 | 0.5302 |
| ranger | B | 79.4133 | 257.1226 | 0.4705 |
| ranger | C | 78.0657 | 243.1556 | 0.5265 |
| rpart | A | 117.4788 | 256.9701 | 0.4712 |
| rpart | B | 120.6238 | 274.2423 | 0.3977 |
| rpart | C | 117.1949 | 261.8826 | 0.4508 |
| GlobalMean | baseline | 189.1668 | 353.3723 | -0.0000 |
| StationWeekdayHourMean | baseline | 70.2490 | 228.2469 | 0.5828 |

## 7. 분류 성능

양성=훈련 기준을 초과한 고수요. Precision/Recall/F1은 양성 클래스 기준, 0~1. 예측 양성이 없으면 Precision과 F1을 0으로 정의했다. TN/FP/FN/TP는 행 수다.

### 최종 테스트

| model | feature_group | Accuracy | Precision | Recall | F1 | TN | FP | FN | TP |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| glm_binomial | A | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| glm_binomial | B | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| glm_binomial | C | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| ranger | A | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| ranger | B | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| ranger | C | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| rpart | A | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| rpart | B | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| rpart | C | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |
| MajorityClass | baseline | 0.7056 | 0.0000 | 0.0000 | 0.0000 | 3353.0000 | 0.0000 | 1399.0000 | 0.0000 |

### 검증(모델 선택 근거)

| model | feature_group | Accuracy | Precision | Recall | F1 |
| --- | --- | --- | --- | --- | --- |
| glm_binomial | A | 0.8143 | 0.0000 | 0.0000 | 0.0000 |
| glm_binomial | B | 0.8143 | 0.0000 | 0.0000 | 0.0000 |
| glm_binomial | C | 0.8143 | 0.0000 | 0.0000 | 0.0000 |
| ranger | A | 0.8143 | 0.0000 | 0.0000 | 0.0000 |
| ranger | B | 0.8129 | 0.1250 | 0.0013 | 0.0026 |
| ranger | C | 0.8141 | 0.0000 | 0.0000 | 0.0000 |
| rpart | A | 0.8143 | 0.0000 | 0.0000 | 0.0000 |
| rpart | B | 0.8143 | 0.0000 | 0.0000 | 0.0000 |
| rpart | C | 0.8143 | 0.0000 | 0.0000 | 0.0000 |
| MajorityClass | baseline | 0.8143 | 0.0000 | 0.0000 | 0.0000 |

### 고수요 탐지 실패 진단

저장된 확률을 보면 모든 테스트 관측이 고정 임계값 0.5 아래에 있다. 검증에서도 선택된 모델의 F1은 매우 낮아 활용 가능성을 뒷받침하지 못한다. 훈련 고수요 비율은 약 19.97%지만 테스트는 29.44%로 상승했다. 월별 비율도 크게 다르다. 월의 순환 표현을 1~7월로만 학습한 후반기 일반화 및 고정 임계값의 한계와 부합하지만, 이 진단만으로 단일 원인을 입증하지는 못한다. 향후 실험은 별도의 미사용 평가 기간을 확보한 뒤 훈련/검증 안에서만 임계값·가중치·계절 표현을 검토해야 한다.

| model | feature_group | actual_positive | predicted_positive | mean_probability | max_probability |
| --- | --- | --- | --- | --- | --- |
| glm_binomial | A | 1399.0000 | 0.0000 | 0.0084 | 0.0132 |
| glm_binomial | B | 1399.0000 | 0.0000 | 0.0084 | 0.0180 |
| glm_binomial | C | 1399.0000 | 0.0000 | 0.0098 | 0.0277 |
| ranger | A | 1399.0000 | 0.0000 | 0.0674 | 0.2148 |
| ranger | B | 1399.0000 | 0.0000 | 0.1426 | 0.4983 |
| ranger | C | 1399.0000 | 0.0000 | 0.1405 | 0.3662 |
| rpart | A | 1399.0000 | 0.0000 | 0.1997 | 0.1997 |
| rpart | B | 1399.0000 | 0.0000 | 0.1997 | 0.1997 |
| rpart | C | 1399.0000 | 0.0000 | 0.0614 | 0.0614 |

| month | split | rows | positive | positive_rate |
| --- | --- | --- | --- | --- |
| 2025-01 | train | 2088.0000 | 82.0000 | 0.0393 |
| 2025-02 | train | 2016.0000 | 170.0000 | 0.0843 |
| 2025-03 | train | 2160.0000 | 399.0000 | 0.1847 |
| 2025-04 | train | 2088.0000 | 694.0000 | 0.3324 |
| 2025-05 | train | 2232.0000 | 899.0000 | 0.4028 |
| 2025-06 | train | 2016.0000 | 434.0000 | 0.2153 |
| 2025-07 | train | 2160.0000 | 269.0000 | 0.1245 |
| 2025-08 | validation | 2232.0000 | 244.0000 | 0.1093 |
| 2025-09 | validation | 1872.0000 | 518.0000 | 0.2767 |
| 2025-10 | test | 2160.0000 | 566.0000 | 0.2620 |
| 2025-11 | test | 1368.0000 | 522.0000 | 0.3816 |
| 2025-12 | test | 1224.0000 | 311.0000 | 0.2541 |

## 8. 기상·공연 추가에 따른 성능 변화

아래 차이는 후속 그룹−이전 그룹이다. MAE/RMSE 차이가 음수이면 개선, R²/F1 차이가 양수이면 개선이다. MAE 감소율은 100×(이전 MAE−후속 MAE)/이전 MAE다.

| model | before | after | MAE_after_minus_before | RMSE_after_minus_before | R2_after_minus_before | MAE_reduction_pct |
| --- | --- | --- | --- | --- | --- | --- |
| lm | A | B | 0.1166 | -0.2575 | 0.0011 | -0.0643 |
| lm | B | C | -1.5520 | -2.5527 | 0.0106 | 0.8557 |
| lm | A | C | -1.4354 | -2.8102 | 0.0117 | 0.7920 |
| ranger | A | B | 2.2206 | 5.2987 | -0.0174 | -2.0766 |
| ranger | B | C | -1.0438 | -15.0477 | 0.0487 | 0.9563 |
| ranger | A | C | 1.1768 | -9.7490 | 0.0313 | -1.1005 |
| rpart | A | B | 6.3910 | 28.3755 | -0.0993 | -4.4928 |
| rpart | B | C | 0.9204 | -3.1806 | 0.0115 | -0.6192 |
| rpart | A | C | 7.3115 | 25.1949 | -0.0878 | -5.1399 |

| model | before | after | Accuracy_after_minus_before | Precision_after_minus_before | Recall_after_minus_before | F1_after_minus_before |
| --- | --- | --- | --- | --- | --- | --- |
| glm_binomial | A | B | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| glm_binomial | B | C | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| glm_binomial | A | C | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| ranger | A | B | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| ranger | B | C | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| ranger | A | C | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| rpart | A | B | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| rpart | B | C | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| rpart | A | C | 0.0000 | 0.0000 | 0.0000 | 0.0000 |

- lm: 기상 추가(A→B)의 MAE 변화는 +0.12명/시간, 공연 추가(B→C)는 -1.55명/시간이다. 공연 추가 MAE 감소율은 0.86%다.
- ranger: 기상 추가(A→B)의 MAE 변화는 +2.22명/시간, 공연 추가(B→C)는 -1.04명/시간이다. 공연 추가 MAE 감소율은 0.96%다.
- rpart: 기상 추가(A→B)의 MAE 변화는 +6.39명/시간, 공연 추가(B→C)는 +0.92명/시간이다. 공연 추가 MAE 감소율은 -0.62%다.

### 날짜 단위 부트스트랩

| model | before | after | MAE_reduction | ci_low | ci_high | days | replicates |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lm | A | B | -0.1166 | -0.9763 | 0.7372 | 66.0000 | 2000.0000 |
| lm | B | C | 1.5520 | 0.1570 | 2.9968 | 66.0000 | 2000.0000 |
| lm | A | C | 1.4354 | -0.0944 | 2.9724 | 66.0000 | 2000.0000 |
| ranger | A | B | -2.2206 | -8.2430 | 3.7017 | 66.0000 | 2000.0000 |
| ranger | B | C | 1.0438 | -3.4288 | 5.1087 | 66.0000 | 2000.0000 |
| ranger | A | C | -1.1768 | -7.8257 | 4.7552 | 66.0000 | 2000.0000 |
| rpart | A | B | -6.3910 | -9.8945 | -3.2200 | 66.0000 | 2000.0000 |
| rpart | B | C | -0.9204 | -1.8732 | -0.2158 | 66.0000 | 2000.0000 |
| rpart | A | C | -7.3115 | -10.9457 | -3.8347 | 66.0000 | 2000.0000 |

MAE_reduction은 이전−후속으로 양수이면 개선이다. 날짜별 72행을 묶어 재표집(2,000회, seed=20261206)했다. 날짜 간 자기상관·단일 연도·다중비교는 해결하지 않으므로 확증적 유의성 또는 인과 추론으로 사용하지 않는다.

### 강수 기록값 민감도 분석

주 실험에서 제외한 강수값을 추가했다. 높은 결측률, 미확인 단위, 비무작위 누락 때문에 부가 탐색 결과다. 관측 강수값 훈련 중앙값으로 결측을 대체한 수치가 실제 무강수를 의미하지 않는다.

| model | feature_group | MAE | RMSE | R2 |
| --- | --- | --- | --- | --- |
| lm | B_rain | 181.2838 | 428.1572 | 0.1057 |
| lm | C_rain | 179.7092 | 425.5870 | 0.1164 |
| ranger | B_rain | 109.0282 | 337.8706 | 0.4431 |
| ranger | C_rain | 107.9746 | 323.9161 | 0.4881 |
| rpart | B_rain | 148.6403 | 372.9942 | 0.3213 |
| rpart | C_rain | 149.5608 | 369.8136 | 0.3328 |

| model | feature_group | Accuracy | Precision | Recall | F1 |
| --- | --- | --- | --- | --- | --- |
| glm_binomial | B_rain | 0.7056 | 0.0000 | 0.0000 | 0.0000 |
| glm_binomial | C_rain | 0.7056 | 0.0000 | 0.0000 | 0.0000 |
| ranger | B_rain | 0.7056 | 0.0000 | 0.0000 | 0.0000 |
| ranger | C_rain | 0.7056 | 0.0000 | 0.0000 | 0.0000 |
| rpart | B_rain | 0.7056 | 0.0000 | 0.0000 | 0.0000 |
| rpart | C_rain | 0.7056 | 0.0000 | 0.0000 | 0.0000 |

## 9. 해석의 범위와 한계

- 결과는 단일 연도, 네 호선·역, 06~23시 및 공연 여부를 확정할 수 있는 날짜에 한정된다. 다른 연도·역·심야 구간으로 일반화하려면 외부 평가가 필요하다.
- 공연 미확정 제외는 연말에 많고 비공연일이 상대적으로 적어 표본 선택 편향을 만들 수 있다. 테스트는 92일 중 66일이며 26일/1,872행을 제외한다. 전체 10~12월의 무조건적 예측 성능이 아니다.
- 공연정보는 일별 여부·건수뿐이다. 공연별 규모·장르·실제 종료시각 차이를 반영하지 않는다. 기록 기반 건수는 일부 하한이고 공식 일정에도 날짜 불일치가 남아 있다.
- S-DoT는 주변 도로·주거지 센서 6대의 관측값이며 공원 내부나 서울 관측소와 동일한 측정이 아니다. 센서 구성 변동과 시간 내림의 구간 정렬 불확실성이 있다. 675와 서로 대체하지 않았다.
- 기상은 실측값이다. 실제 미래 예보와 취소 이력을 포함한 사전 일정 자료로 재검증해야 운영 배포 가능성을 평가할 수 있다.
- 9호선 순승차와 5·8호선 승차 정의가 완전히 같다는 근거가 없다. 호선·역을 분리한 입력과 하위집단 평가를 제공하고, 승차 인원을 고유 이용자 수로 해석하지 않는다.
- 분류 라벨은 상대적 고수요 기준이며 물리적 혼잡도·안전 임계값이 아니다. 훈련에서 약 20% 양성이 되더라도 다른 기간의 양성 비율은 달라진다.
- 선형 모델은 주 효과만 포함해 공연×시간·역 상호작용을 직접 모델링하지 않는다. Random Forest와 나무는 이러한 비선형 관계를 학습할 수 있다. 모델 간 차이는 구조 차이를 포함한다.
- 테스트 성능을 본 뒤 설정을 바꾸거나 좋은 결과만 선별하지 않았다. 모든 주 모델, 기준모델, 강수 민감도 결과와 예측값을 보존했다.

## 10. 보고서 인용과 재현

- 결과표 원본: `tables/regression_metrics.csv`, `classification_metrics.csv`, `experiment_config.csv`.
- `tables/predictions.csv`는 모든 모델의 검증·테스트 행별 실제값·예측값·확률을 담는다. `tables/test_subgroup_metrics.csv`는 호선·역, 공연 여부, 공연 건수 하한 여부별 평가다.
- `models/*.rds`에 훈련된 R 모델과 훈련 전처리 규칙을 보존했다. 모델 수식·설정 및 입력 변수는 experiment_config에 있다.
- CSV는 계산값을 반올림하지 않고 저장했다. 본문 인원 및 MAE/RMSE는 소수 2자리, R²/분류 지표는 4자리, 백분율은 2자리로 표시한다. 표는 비교를 위해 지표를 4자리까지 표시한다. 최종 보고서 반올림도 원 CSV를 기준으로 한다.
- 스크립트는 테스트 성능표와 같은 CSV를 읽어 이 문서를 생성하므로 별도의 수기 성능값은 없다. 검증 스크립트가 예측 재계산·표·본문 일치를 확인한다.

```bash
cd "/Users/minseo/Desktop/mining final"
Rscript --vanilla analysis/scripts/install_packages.R
Rscript --vanilla analysis/scripts/run_analysis.R
Rscript --vanilla analysis/scripts/verify_outputs.R
```

### 정확한 입력 파일 목록

- `/Users/minseo/Desktop/mining final/data_source.md` — documentation_or_lineage; SHA-256 `19028d38d01dfb8069ebab48d9bdac487f629f252b5f8953bbc2f2b0b2c1b451`.
- `/Users/minseo/Desktop/mining final/reports/data_dictionary_improved.md` — documentation_or_lineage; SHA-256 `eb89c6f0fa8bd1d00e0b5316142077e067f7bd9e09b2d95bc86239c0e3c1135b`.
- `/Users/minseo/Desktop/mining final/reports/data_dictionary.md` — documentation_or_lineage; SHA-256 `50c945253eb5315f7c7beed64c23e6ac8ab50d04268571af3161ae4873a411e7`.
- `/Users/minseo/Desktop/mining final/reports/data_inventory.md` — documentation_or_lineage; SHA-256 `d4623a70445f63e67dff832e18e2b463acd2e188fae56330edff8f4baa9fa116`.
- `/Users/minseo/Desktop/mining final/reports/data_quality_improved.md` — documentation_or_lineage; SHA-256 `b17753884c7fa14b9f6aa5636f2ae428374a12d3893634cf5d8ad21db184e1c3`.
- `/Users/minseo/Desktop/mining final/reports/data_quality_report.md` — documentation_or_lineage; SHA-256 `38db3c53b69930719ca51f0de2df6a8c1ea92762a26b20a6d15da16ac97ba8e2`.
- `/Users/minseo/Desktop/mining final/reports/feature_availability.md` — documentation_or_lineage; SHA-256 `a33ab0e4064d8b6ffd7a9bc86b24f4222df18a8968a721a225292d6043711b0e`.
- `/Users/minseo/Desktop/mining final/reports/handoff_v2.md` — documentation_or_lineage; SHA-256 `cfada51ce29921ff0257a0d52fc55e83386eabb74bfb0a4c475832108929b238`.
- `/Users/minseo/Desktop/mining final/reports/handoff.md` — documentation_or_lineage; SHA-256 `2f9607b6c33bd47bc6a28e2a716aebbf0eb730c95303bbc0145309b6877cbd81`.
- `/Users/minseo/Desktop/mining final/reports/preprocessing_improvement_log.md` — documentation_or_lineage; SHA-256 `ca182941edd7bc4b00f4ed5acd3d2d699c701620e176f4ade2d2efb7d017d6eb`.
- `/Users/minseo/Desktop/mining final/reports/preprocessing_log.md` — documentation_or_lineage; SHA-256 `fc2bf0e63470e2a8efc73f2ce241a529ae4451a345bd34f7d435e229a94f0473`.
- `/Users/minseo/Desktop/mining final/scripts/preprocess_data.py` — documentation_or_lineage; SHA-256 `029b69e122b6c3d5a4e6f5347358fa478c10d6f0593648335524d92db3214ae2`.
- `/Users/minseo/Desktop/mining final/scripts/improve_data.py` — documentation_or_lineage; SHA-256 `e731ffb7a65dcd1cd23d9b31fffdaf3137f95e2bc2cf2a852d389fbb3c1c8b4c`.
- `/Users/minseo/Desktop/mining final/scripts/build_weather_enhanced.py` — documentation_or_lineage; SHA-256 `ccd59ed620f840e086211c08871d851266494b287f992bf6d5f7e1094836c8fa`.
- `/Users/minseo/Desktop/mining final/data/processed/exit_on_subway_ready_v2.csv` — analysis_input; SHA-256 `f50b3412a9ebeba426088e1cfec63cc38b30c65f053a1aed3a0e672516b116cd`.
- `/Users/minseo/Desktop/mining final/data/processed/exit_on_subway_ready.csv` — analysis_input; SHA-256 `de6495808e1369257cb892443110220c684d0db5a1f51862ba783c35313af5c2`.
- `/Users/minseo/Desktop/mining final/data/processed/subway_common_hours.csv` — analysis_input; SHA-256 `3821269c28d13f4cf1dc32a9260bd4c296ed4525c3c4d66d9c2533de1d6805c6`.
- `/Users/minseo/Desktop/mining final/data/processed/subway_hourly.csv` — analysis_input; SHA-256 `fcbf852d830811b0f89c59cd4a533ce0c888fc717d94d5cccc979c4b06899ff4`.
- `/Users/minseo/Desktop/mining final/data/processed/calendar_2025.csv` — analysis_input; SHA-256 `693fc0c72aca5b567073d1584ac7b9a8dcfaf0c0a36062c1e813ccbb5243cde9`.
- `/Users/minseo/Desktop/mining final/data/processed/concerts_daily_enhanced.csv` — analysis_input; SHA-256 `715503dd02114c318f576221897393e49d2a21f0a42a5b8eeea52af9190b1060`.
- `/Users/minseo/Desktop/mining final/data/processed/weather_hourly_enhanced.csv` — analysis_input; SHA-256 `b471fea608a8bb7508cc2d0057ac843698189916be092d4a343340b32ea2356f`.
- `/Users/minseo/Desktop/mining final/data/processed/sdot_nearby_hourly.csv` — analysis_input; SHA-256 `8cab86ee1870963974431fd708af768abbe007a3947ed32604df60070f3a76af`.
- `/Users/minseo/Desktop/mining final/data/processed/park_observation_coverage.csv` — analysis_input; SHA-256 `9c5a368f891569a54aecf2a7f004d0ae3948077311b2fd2ed0ec99522cd38fa4`.
- `/Users/minseo/Desktop/mining final/data/processed/park_vehicle_weather_hourly.csv` — analysis_input; SHA-256 `4c082c7552cfb8bfbd05a26870e7d476eb1da20307598a2a398bc617aa9f93ef`.
- `/Users/minseo/Desktop/mining final/data/raw/api/675_xml/page_0001.xml` — raw_reparsed_in_R; SHA-256 `bebb54e5f347602dc4ba7e4589ee7bf190e5a558b42f47c5e903603ddefcb433`.
- `/Users/minseo/Desktop/mining final/data/raw/api/675_xml/page_0002.xml` — raw_reparsed_in_R; SHA-256 `e37d11c8ed9102c0b548b242c49dbf7133cd14d0f42e177f894f20f1b28ff2ab`.
- `/Users/minseo/Desktop/mining final/data/raw/api/675_xml/page_0003.xml` — raw_reparsed_in_R; SHA-256 `89f9f6e90fcdf21f902028469a1c9b24a8ec0a147f44e103ccc1f463fa92841d`.
- `/Users/minseo/Desktop/mining final/data/raw/api/675_xml/page_0004.xml` — raw_reparsed_in_R; SHA-256 `b4fba99202ee18b72d446e4ee22b60a8053062126a5e90fcea719939922a13a7`.
- `/Users/minseo/Desktop/mining final/data/raw/api/675_xml/page_0005.xml` — raw_reparsed_in_R; SHA-256 `0e0029338a0dd40a275e09b41b13bf680b239e21a5007609449c60a6095addc4`.
- `/Users/minseo/Desktop/mining final/data/raw/api/675_xml/page_0006.xml` — raw_reparsed_in_R; SHA-256 `d37185273935d2e7b4485e7e20a95b8e753caabd5f6edb11657fb6f0be767701`.
- `/Users/minseo/Desktop/mining final/data/raw/api/675_xml/page_0007.xml` — raw_reparsed_in_R; SHA-256 `1bc6ed76714ab06c2458dc2bba804181b8107df413f5495a85c6c22ea50422c1`.
- `/Users/minseo/Desktop/mining final/data/raw/api/675_xml/page_0008.xml` — raw_reparsed_in_R; SHA-256 `3803dab4b0755831ceaa06c5c7982e8094acbdd2075c351d8ffb0cdfd8e0676a`.
- `/Users/minseo/Desktop/mining final/data/processed/concerts_enhanced.csv` — analysis_input; SHA-256 `8b5dc22c569821e6dac4fd6226009647964b208396e933fb7c4180215c06538f`.
- `/Users/minseo/Desktop/mining final/data/processed/_quarantine_subway9_duplicates.csv` — analysis_input; SHA-256 `454c20ebf18d81a40cd0c8d23c9c44edd2cc33fadfbc9a558fe1e1fb36b37c90`.
- `/Users/minseo/Desktop/mining final/data/processed/subway9_duplicate_verification.csv` — analysis_input; SHA-256 `32b073283d36ad7c995030f7695513865d911b9dd56783388ac157328b2a3771`.
- `/Users/minseo/Desktop/mining final/data/raw/서울교통공사_9호선2_3단계 역별일별시간대별승하차인원_20251231.csv` — raw_subway_lineage_not_reprocessed; SHA-256 `ba3ec930fa07575480e300a02a7b581e6ee2a5ee19eddb20912417861532899e`.
- `/Users/minseo/Desktop/mining final/data/raw/서울교통공사_역별 일별 시간대별 승하차인원 정보_20251231.csv` — raw_subway_lineage_not_reprocessed; SHA-256 `99591265daf498015499f03913cd3253a57c3ff976ae182f9c4af89fcca4e5ba`.
- `/Users/minseo/Desktop/mining final/data/raw/서울교통공사_역별 일별 시간대별 승하차인원_20251231.csv` — raw_subway_lineage_not_reprocessed; SHA-256 `99591265daf498015499f03913cd3253a57c3ff976ae182f9c4af89fcca4e5ba`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202412.json` — raw_lineage_not_reprocessed; SHA-256 `80c88db6e185d585d0daa4c2c53679d16ed3c0ba47919cded90ce66c89d261ab`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202501.json` — raw_lineage_not_reprocessed; SHA-256 `4391af2b3d2a21d1c1f4a6c1f8e924cc28ba4c12a6ba37bf7feee1c8df622c41`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202502.json` — raw_lineage_not_reprocessed; SHA-256 `08b457e1f28395850fc04334e3fcd0fc14ac90ad88ad9982d53d7c00fa0ef345`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202503.json` — raw_lineage_not_reprocessed; SHA-256 `11fcc1ee1e9b5cbb4f8566b3946f4e13c35da8818973a5ce2962964414097475`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202504.json` — raw_lineage_not_reprocessed; SHA-256 `1a1182c8c400145ea43e0aa8f385e414f2fe261bdc6f6ae29c582b7622b14778`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202505.json` — raw_lineage_not_reprocessed; SHA-256 `4deb2d00ac203e70fc862cf05f48f5f555e79705528422ca7dc7d5ab6b57ef92`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202506.json` — raw_lineage_not_reprocessed; SHA-256 `94af1f3fd0035bdf673da42e452952bdccefdf576b7afee15c542f0bef82caf6`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202507.json` — raw_lineage_not_reprocessed; SHA-256 `4fd232dfeea359361c3956e8e5b60ffa0462a4f8125d2d04743cf709d74843e5`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202508.json` — raw_lineage_not_reprocessed; SHA-256 `1d3017923b401b5ea1c7a088dd7e7c16154612b51e389c0cc306757e77db9b71`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202509.json` — raw_lineage_not_reprocessed; SHA-256 `7f0b8f31f6d01c8c04fa225b2cb656d5dfc1833f5d1d771033c1671af1f11714`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202510.json` — raw_lineage_not_reprocessed; SHA-256 `382f73c53f054ad7c41d8d4e5e33dc3b342575d097e0f7cf6353c785e8fc5f23`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202511.json` — raw_lineage_not_reprocessed; SHA-256 `e3b5866e009e17e62b90d0acf72a5e4aeb0dc5edc97208367ae77f67897115cc`.
- `/Users/minseo/Desktop/mining final/data/raw/kspo_event_schedule/eventInfoListAjax_202512.json` — raw_lineage_not_reprocessed; SHA-256 `5d260661924ae7ef99a367ea18770d83781185177868898612932be95c2d572c`.
- `/Users/minseo/Desktop/mining final/data/raw/sdot/S-DoT_NATURE_2025.zip` — raw_lineage_not_reprocessed; SHA-256 `5cefe95a89e5eaa8a16a051304e4c68934dc65444162ae2e37b41ac8c30c5dd4`.
- `/Users/minseo/Desktop/mining final/data/raw/sdot/S-DoT_OpenAPI_명세서(20250716).xlsx` — raw_lineage_not_reprocessed; SHA-256 `57197895f157a148340dfee71bf6bf2c18329091da09ce137181cdca65743cae`.
- `/Users/minseo/Desktop/mining final/data/raw/sdot/서울시 도시데이터 센서(S-DoT) 환경정보 설치 위치정보.xlsx` — raw_lineage_not_reprocessed; SHA-256 `ae8246f93d8f685b6f6e54630e47b59a28958ff4d510cd0dc17e0b8089f8d7c3`.
- `/Users/minseo/Desktop/mining final/data/processed/bus_monthly_ready.csv` — analysis_input; SHA-256 `51bec09b0edb4722f79fbf706849bc4398938ad67928e688e30586428b5846d0`.
- `/Users/minseo/Desktop/mining final/data/processed/bus_hourly.csv` — analysis_input; SHA-256 `40cb8691378d8652d310a6d96204f2153eacaf0d28296b2a88dba291cf2c34be`.
- `/Users/minseo/Desktop/mining final/data/processed/bus_route_hourly.csv` — analysis_input; SHA-256 `786cdabd294bc2b998ff3446d27ae7797f9ea7c5fe09763ba6614e06591ab015`.
