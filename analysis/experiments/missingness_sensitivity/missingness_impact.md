# EXIT ON Q4 결측·평가표본 민감도 분석

**판정:** 2025년 10월 1일~12월 28일의 89일 중 기존 평가는 66일만 사용했다. 빠진 23일은 지하철 원본 승차량과 과거 수요 특징이 모두 존재하며, 제외 사유는 공연정보 미확정 21일과 공식 일정 충돌 2일이다. 따라서 평가표본 선택이 성능에 미친 영향은 저장된 A 모델의 89일 재평가로 정량 확인할 수 있다. 이 기간은 기존에 확인된 평가자료이므로 아래 수치는 모두 **탐색적 민감도 분석**이며 독립 검증 성능이 아니다.

XGBoost A의 66일→89일 Accuracy 변화는 -0.30%p, F1 변화는 2.08%p이다. 모델·고수요 기준·확률 임계값은 그대로 유지했다. 월 구성 변화와 월 내 표본 선택 기여는 아래 분해표에 제시했다.

## 자료 관측·제외 현황

아래 표의 12월은 평가기간 종료일인 12월 28일까지다. 지하철 원본 관측률의 분모는 대상일×4개 역·노선×18시간이다. S-DoT 결측률은 같은 행 기준이며, API 675 관측률의 분모는 대상일×24시간이다. 이 지표는 서로 다른 자료원의 관측률이다.

| month | days | subway | S-DoT temp missing | S-DoT humidity missing | API 675 observed hours | Concert unknown days | Conflict days | Excluded days |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 10 | 31 | 2232/2232 | 29.2 | 36.7 | 744/744 |  0 | 1 |  1 |
| 11 | 30 | 2160/2160 | 4.4 | 4.6 | 281/720 | 10 | 1 | 11 |
| 12 | 28 | 2016/2016 | 0.0 | 2.0 | 253/672 | 11 | 0 | 11 |

기상변수 결측률(%, 각 월의 72행×일수 기준)은 다음과 같다. B/C의 실제 기상 입력은 전날 S-DoT 두 변수다. API 675 강수량의 빈칸은 관측 누락과 무강수 기록을 구분할 수 없어 이 표의 결측률에 섞지 않았다.

| month | API 675 temp missing | API 675 humidity missing | Same-day S-DoT temp missing | Same-day S-DoT humidity missing | Prior-day S-DoT temp missing | Prior-day S-DoT humidity missing |
| --- | --- | --- | --- | --- | --- | --- |
| 10 | 0.0 | 0.0 | 29.2 | 36.7 | 29.2 | 36.7 |
| 11 | 56.5 | 56.5 | 4.4 | 4.6 | 4.4 | 4.6 |
| 12 | 59.3 | 59.3 | 0.0 | 2.0 | 0.0 | 2.0 |

참고로 12월 전체 31일 원본 자료는 지하철 2232/2232행, S-DoT 기온 결측 0행·습도 결측 40행, API 675 257/744시간이다. 12월 29~31일은 평가기간 바깥의 공연정보 미확정 3일이며 위 23일에 포함하지 않았다.

정확한 제외 날짜와 사유는 [excluded_dates.csv](excluded_dates.csv)에 23행으로 기록했다. 기타 제외 사유는 0일이다. 원본 지하철 관측은 89일 전부 72행/일이고, 이 23일의 28일 과거 수요 특징도 전 행 완전하다. 미확정일 21일은 공연 변수 C의 값이 확정되지 않았고, 충돌일 2일은 공식 일정과 원자료가 맞지 않는다. 결측 공연값을 0으로 치환하지 않았다.

## A 모델 월별·확장표본 성능

수치는 %이며 ROC-AUC와 Average Precision도 읽기 편하도록 100배 표시했다. 임계값은 기존 XGBoost A 0.29, Random Forest A 0.26으로 고정했다. 모든 월별 성능과 혼동행렬 원수치는 [monthly_performance.csv](monthly_performance.csv)에 있다.

| model | month | cohort | days | n | prevalence | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| ranger_A | 10 | original_66 | 30 | 2160 | 26.2 | 69.2 | 43.2 | 54.9 | 48.3 | 71.0 | 45.2 |
| ranger_A | 11 | original_66 | 19 | 1368 | 38.3 | 62.3 | 50.6 | 69.3 | 58.5 | 68.5 | 57.3 |
| ranger_A | 12 | original_66 | 17 | 1224 | 26.8 | 61.2 | 35.6 | 55.2 | 43.2 | 63.6 | 39.3 |
| xgboost_A | 10 | original_66 | 30 | 2160 | 26.2 | 73.7 | 49.9 | 39.3 | 44.0 | 72.4 | 46.8 |
| xgboost_A | 11 | original_66 | 19 | 1368 | 38.3 | 64.7 | 53.6 | 58.6 | 56.0 | 69.3 | 58.8 |
| xgboost_A | 12 | original_66 | 17 | 1224 | 26.8 | 66.2 | 36.8 | 36.6 | 36.7 | 62.3 | 38.2 |
| ranger_A | 10 | expanded_89 | 31 | 2232 | 27.2 | 68.6 | 43.8 | 54.5 | 48.5 | 70.5 | 45.5 |
| ranger_A | 11 | expanded_89 | 30 | 2160 | 36.0 | 61.9 | 48.0 | 71.2 | 57.4 | 68.0 | 52.9 |
| ranger_A | 12 | expanded_89 | 28 | 2016 | 29.3 | 63.5 | 41.6 | 60.7 | 49.3 | 68.5 | 46.0 |
| xgboost_A | 10 | expanded_89 | 31 | 2232 | 27.2 | 72.8 | 50.0 | 38.8 | 43.7 | 71.6 | 46.9 |
| xgboost_A | 11 | expanded_89 | 30 | 2160 | 36.0 | 64.7 | 50.8 | 58.0 | 54.2 | 68.8 | 54.1 |
| xgboost_A | 12 | expanded_89 | 28 | 2016 | 29.3 | 68.9 | 46.9 | 46.8 | 46.8 | 69.2 | 48.4 |

### 합계

| model | cohort | days | n | prevalence | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| ranger_A | excluded_23 | 23 | 1656 | 33.5 | 63.7 | 47.1 | 69.7 | 56.2 | 69.6 | 49.1 |
| ranger_A | original_66 | 66 | 4752 | 29.9 | 65.2 | 43.9 | 60.3 | 50.8 | 69.1 | 48.4 |
| xgboost_A | excluded_23 | 23 | 1656 | 33.5 | 68.0 | 52.0 | 56.3 | 54.1 | 71.2 | 52.9 |
| xgboost_A | original_66 | 66 | 4752 | 29.9 | 69.2 | 48.3 | 45.8 | 47.0 | 69.7 | 49.4 |
| ranger_A | expanded_89 | 89 | 6408 | 30.8 | 64.8 | 44.9 | 62.9 | 52.4 | 69.4 | 48.7 |
| xgboost_A | expanded_89 | 89 | 6408 | 30.8 | 68.9 | 49.4 | 48.8 | 49.1 | 70.2 | 50.3 |

## 동일한 66일·동일 관측치에서 A/B/C 비교

6개 저장 모델의 기존 평가 확률을 다시 계산해 원 결과와 최대 오차 1e-10 미만으로 일치시켰다. 모두 동일한 4,752행을 사용한다. 이 표는 변수군 차이를 비교할 뿐, B/C를 미확정 23일까지 일반화하는 근거는 아니다.

| model | n | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- | --- |
| ranger_A | 4752 | 65.2 | 43.9 | 60.3 | 50.8 | 69.1 | 48.4 |
| ranger_B | 4752 | 61.0 | 40.7 | 67.0 | 50.6 | 66.8 | 45.9 |
| ranger_C | 4752 | 58.4 | 39.3 | 71.7 | 50.8 | 66.2 | 44.2 |
| xgboost_A | 4752 | 69.2 | 48.3 | 45.8 | 47.0 | 69.7 | 49.4 |
| xgboost_B | 4752 | 51.3 | 36.2 | 82.6 | 50.3 | 68.9 | 49.9 |
| xgboost_C | 4752 | 50.8 | 36.0 | 83.1 | 50.2 | 68.7 | 50.1 |

A와 B는 동일한 89일 전부에 대해 평가할 수 있다. 아래는 동일 6,408행 비교이며 C는 미확정 공연정보 때문에 포함하지 않는다.

| model | days | n | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| ranger_A | 89 | 6408 | 64.8 | 44.9 | 62.9 | 52.4 | 69.4 | 48.7 |
| ranger_B | 89 | 6408 | 61.4 | 42.0 | 66.8 | 51.6 | 67.2 | 46.5 |
| xgboost_A | 89 | 6408 | 68.9 | 49.4 | 48.8 | 49.1 | 70.2 | 50.3 |
| xgboost_B | 89 | 6408 | 52.8 | 37.8 | 82.4 | 51.8 | 68.5 | 49.3 |

## B/C 변수 관측상태별 성능

B는 전날 S-DoT 기온·습도 입력의 원래 결측 여부로 나눴다. 원 모델이 학습 시 정한 중앙값 대치를 그대로 재생했으며 0 대치는 하지 않았다. 한 날짜에 관측·결측 행이 섞일 수 있어 하위집단의 일수는 합산되지 않는다. C는 공연 수의 하한값 여부로 나눴다. 이 자료에서는 하한값 여부가 API 675의 24시간 관측 여부와 정확히 일치한다. 각 하위집단은 날짜·계절·고수요율이 달라 인과효과로 해석할 수 없다. C의 미확정·충돌 23일은 입력 자체가 검증되지 않아 성능을 계산하지 않았다.

| model | cohort | stratum_type | stratum | days | n | prevalence | Accuracy | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| ranger_B | excluded_23 | weather | prior_day_weather_complete | 22 | 1504 | 32.3 | 63.2 | 54.1 | 69.2 | 47.5 |
| ranger_B | excluded_23 | weather | prior_day_weather_missing |  5 |  152 | 44.7 | 57.2 | 55.2 | 67.4 | 65.7 |
| ranger_B | original_66 | weather | prior_day_weather_complete | 58 | 3944 | 28.6 | 60.7 | 48.3 | 65.4 | 42.8 |
| ranger_B | original_66 | weather | prior_day_weather_missing | 16 |  808 | 35.9 | 62.3 | 59.9 | 71.7 | 56.8 |
| xgboost_B | excluded_23 | weather | prior_day_weather_complete | 22 | 1504 | 32.3 | 56.8 | 54.5 | 67.7 | 46.4 |
| xgboost_B | excluded_23 | weather | prior_day_weather_missing |  5 |  152 | 44.7 | 57.9 | 67.0 | 69.6 | 66.6 |
| xgboost_B | original_66 | weather | prior_day_weather_complete | 58 | 3944 | 28.6 | 52.5 | 48.5 | 67.2 | 46.8 |
| xgboost_B | original_66 | weather | prior_day_weather_missing | 16 |  808 | 35.9 | 45.4 | 56.7 | 74.7 | 60.2 |
| ranger_B | expanded_89 | weather | prior_day_weather_complete | 80 | 5448 | 29.6 | 61.4 | 49.9 | 66.4 | 43.7 |
| ranger_B | expanded_89 | weather | prior_day_weather_missing | 21 |  960 | 37.3 | 61.5 | 59.2 | 70.5 | 57.8 |
| xgboost_B | expanded_89 | weather | prior_day_weather_complete | 80 | 5448 | 29.6 | 53.7 | 50.2 | 67.3 | 46.3 |
| xgboost_B | expanded_89 | weather | prior_day_weather_missing | 21 |  960 | 37.3 | 47.4 | 58.4 | 73.4 | 61.1 |
| ranger_C | original_66 | concert_provenance | concert_count_confirmed | 43 | 3096 | 29.4 | 57.3 | 51.2 | 66.5 | 43.6 |
| ranger_C | original_66 | concert_provenance | concert_count_lower_bound | 23 | 1656 | 30.7 | 60.6 | 49.9 | 66.2 | 46.2 |
| xgboost_C | original_66 | concert_provenance | concert_count_confirmed | 43 | 3096 | 29.4 | 47.5 | 49.4 | 70.2 | 51.3 |
| xgboost_C | original_66 | concert_provenance | concert_count_lower_bound | 23 | 1656 | 30.7 | 56.9 | 52.0 | 67.8 | 49.3 |

## 기간 구성과 선택 효과 분리

Accuracy와 고수요율은 월별 가중평균으로 정확히 분해된다. 월 구성 효과 = Σ(89일 월 비중−66일 월 비중)×66일 월 성능. 월 내 선택 효과 = Σ89일 월 비중×(89일 월 성능−66일 월 성능). 이 계산은 월 단위 구성·선택의 산술적 분해이며, 결측의 인과효과를 식별하지 않는다. F1·AUC·AP는 비선형 지표라 같은 방식으로 가산 분해하지 않았다.

| model | metric | original_66 | expanded_89 | total_change_pp | month_composition_pp | within_month_selection_pp |
| --- | --- | --- | --- | --- | --- | --- |
| xgboost_A | Accuracy | 69.17 | 68.87 | -0.30 | -0.87 | 0.57 |
| xgboost_A | prevalence | 29.86 | 30.79 | 0.93 | 0.62 | 0.30 |
| ranger_A | Accuracy | 65.15 | 64.78 | -0.37 | -0.80 | 0.43 |
| ranger_A | prevalence | 29.86 | 30.79 | 0.93 | 0.62 | 0.30 |

특히 10월은 1일만 제외되지만 11월·12월에 22일이 집중된다. 월별 고수요 비율의 차이는 원래 기간별 수요 변화와 평가 제외의 영향을 모두 반영한다. 같은 달의 포함·제외 집단을 별도로 비교해 표본 선택과 월 구성의 영향을 구분했지만, 관측되지 않은 원인은 설명하지 못한다. 공연정보 미확정이 특정 수요일에 편중된 이유나 결측이 모델 오차를 직접 유발했다는 주장은 **정량 확인되지 않은 추측**이다.

## 재현 방법

프로젝트 루트에서 `Rscript analysis/experiments/missingness_sensitivity/run_missingness_sensitivity.R`을 실행한다. 기존 `data/processed/` CSV, `analysis/tables/row_membership.csv`, 이전 실험의 RDS 모델·확률·임계값 JSON을 읽는다. 모든 출력은 이 폴더 안에 기록한다. 사용 패키지: dplyr, ggplot2, jsonlite, ranger, xgboost (그래프 축 서식용 scales는 ggplot2 의존 패키지). 실행 R 버전: R version 4.6.1 (2026-06-24).

![월별 F1 비교](figures/monthly_f1_comparison.png)

![월별 고수요율 비교](figures/monthly_prevalence_comparison.png)
