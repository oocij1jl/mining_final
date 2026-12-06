# EXIT ON — 그림·표 배치 계획

- 모든 그림 경로는 프로젝트 루트 기준이며, 2026-12-06에 실제 파일이 있는지 확인했다(`ls`, 일부는 이미지를 직접 열어 확인).
- 새로 만든 그래프는 없다. 표는 아래에 적은 원본 CSV에서 값을 옮긴다. 소수는 셋째 자리, 백분율은 첫째 자리까지 쓴다.
- ⚠ 표시가 붙은 그림은 제목·범례가 영어다. PDF 단계에서 한국어 캡션으로 설명을 보완하거나, 저장된 CSV로 한국어 그래프를 다시 그릴지 결정해야 한다(새 계산 없음).

## 본문 그림 (10개)

| 번호 | 제목(보고서 캡션) | 실제 파일 | 선택 이유 | 본문에서 설명할 핵심 해석 |
|---|---|---|---|---|
| 그림 1 | 역·요일·시간대별 평균 승차 인원 (2025-01-01~12-31, 06~23시, 명/시간) | `analysis/figures/03_weekday_hour_heatmap.png` | 역·요일·시간 세 축의 패턴을 한 장에 보여 준다. 이후 고수요 라벨이 이 세 축으로 정의되는 이유를 설명할 수 있다. | 평일에는 출퇴근 피크가 있다(8호선 몽촌토성 18~19시가 가장 높음). 9호선 올림픽공원과 5호선 올림픽공원은 금·토·일 저녁(19~22시)에 수요가 집중된다. 평소 패턴이 강하므로, 고수요는 "이 패턴을 넘는 정도"로 정의해야 한다. |
| 그림 2 | 공연일·비공연일의 시간대별 평균 승차 인원 (미확정·충돌 37일 제외, 328일) | `analysis/figures/05_concert_hourly.png` | 연구 질문(공연정보)과 직결되는 EDA다. | 9호선 올림픽공원의 공연일 20~21시 평균은 약 1,800명/시간을 넘고, 비공연일은 약 250명/시간 이하다. 반면 비공연일에는 오전 피크가 더 높다. 분석 표본의 비공연일에는 주말이 없어(공연일 주말 비율 70.3%) 이 차이를 공연 효과로 볼 수 없다. → 예측 실험으로 검증하자는 가설로 이어진다. |
| 그림 3 | 기온·기록 강수값과 승차 인원의 관계 | `analysis/figures/06_weather_relationship.png` | EDA의 기상 부분이다. B 그룹에 대한 기대를 미리 조정해 준다. | S-DoT 기온과 승차 인원의 상관은 역별 r = 0.002~0.048이다. 강수는 840행만 값이 있고 단위를 확인할 수 없다. 기상과의 단순 선형 관계는 약하다. |
| 그림 4 | 초기 분류모델 혼동행렬 (테스트 2025-10-01~12-28, 66일 4,752행, 기준 확률 0.5) | `analysis/figures/09_confusion_matrices.png` | 초기 실패를 숫자 하나보다 직관적으로 보여 준다. | 9개 모델 모두 예측 양성이 0건이다. TN 3,353, FN 1,399. 정확도 0.706은 항상 일반 수요로 예측한 경우와 같다. |
| 그림 5 | 알고리즘·변수 그룹(A/B/C)별 Q4 분류 성능 (4,752행, 7월에 정한 기준 확률, 탐색적 재평가) | `analysis/experiments/classification_improvement/figures/02_abc_q4.png` | 연구 질문(공연·기상 추가 효과)에 대한 핵심 근거다. | AUC는 알고리즘·그룹 간 차이가 0.61~0.70으로 좁다. 로지스틱·Ridge는 B/C에서 Recall이 0.03~0.04로 급락했다. XGBoost는 B/C에서 Recall이 크게 오르고 Precision은 떨어졌다. B/C의 효과가 일관된 방향을 보이지 않는다. |
| 그림 6 | 사전 추천 모델(XGBoost A) 혼동행렬 (Q4 4,752행, 기준 확률 0.29) | `analysis/experiments/classification_improvement/figures/06_confusion_recommended.png` | 개선 결과를 초기 혼동행렬(그림 4)과 대비해 보여 준다. | TP 650, FP 696, FN 769, TN 2,637. 고수요의 45.8%를 탐지했지만, 고수요라고 예측한 것의 절반 가까이가 오경보다. |
| 그림 7 | Random Forest 특징·가중치 제거 비교 (Q4, 기준 0.5) | `analysis/experiments/classification_improvement/figures/07_ablation.png` | 과거 수요 특징의 기여와 월 변수의 영향을 보여 준다. | 달력만 쓰면 full 대비 AP가 −0.121, AUC가 −0.099 낮다. 월 변수를 추가하면 AP −0.023, F1 −0.175. 클래스 가중치 (1,3)은 거의 변화가 없다. 단, calendar·reference는 mtry가 달라 순수한 특징 효과가 아니다. |
| 그림 8 ⚠ | Q4 월별 F1: 기존 66일 평가 vs 89일 확장 평가 (저장 모델, 고정 라벨·기준) | `analysis/experiments/missingness_sensitivity/figures/monthly_f1_comparison.png` | 결측·표본 선택 민감도의 핵심 근거다. | 10월과 11월은 거의 같고, 12월에만 확장 표본의 F1이 올라간다(XGBoost 0.367 → 0.468). 전체 정확도 변화는 −0.30%p로 작다. 결측은 주요 원인이 아니다. |
| 그림 9 ⚠ | 고수요 탐지 성능과 85% 목표 영역 (89일 6,408행) | `analysis/experiments/accuracy85_attempt/figures/precision_recall_feasibility.png` | 목표 미달성을 한눈에 보여 준다. | 모든 후보가 Precision 0.40~0.53 구간에 몰려 있고, 녹색 목표 영역(Recall ≥ 0.70, Precision ≥ 0.80)과 멀다. 회귀 후 분류는 Precision이 약간 높은 대신 Recall이 낮다. Precision과 Recall이 서로 상충한다. |
| 그림 10 ⚠ | 학습 기간에 따른 고수요 탐지 F1 (2025 Q4 89일 6,408행) | `analysis/experiments/multiyear_training/figures/multiyear_f1.png` | 추가 연도 학습(6.6절) 결과를 한눈에 보여 준다. | 2024년·2023년을 추가해도 F1 변화는 ±0.02 이내다. XGBoost는 학습기간 ③에서 오히려 하락했다. 그림의 A/B/C 축 이름은 학습기간 ①②③이며 변수 그룹과 다르다는 점을 캡션에 명시한다. 제목·범례 영어. |

## 부록 그림 (선택)

| 번호 | 제목 | 실제 파일 | 용도 |
|---|---|---|---|
| 그림 A1 | 시간대별 평균 승차 인원 | `analysis/figures/02_hourly_mean.png` | 역별 피크 시각 보충 |
| 그림 A2 | 역·호선별 승차 분포 | `analysis/figures/01_station_distribution.png` | 9호선 올림픽공원의 긴 꼬리(최대 8,069명) |
| 그림 A3 | 초기 회귀모델 MAE 비교 | `analysis/figures/08_regression_comparison.png` | 표 3 보충 |
| 그림 A4 | 초기 회귀 실제값 vs 예측값 | `analysis/figures/10_actual_vs_predicted.png` | 큰 수요를 과소예측하는 경향 확인용(본문 인용 전 이미지 확인 필요) |
| 그림 A5 | 기간별 분류 성능(B 그룹: 8월·9월·Q4) | `analysis/experiments/classification_improvement/figures/01_temporal_comparison.png` | 시기별 F1·AP 변화. 8월에 성능이 낮았던 점 |
| 그림 A6 | 확률 기준과 Precision·Recall | `analysis/experiments/classification_improvement/figures/03_threshold_tradeoff.png` | 임계값 상충관계 |
| 그림 A7 ⚠ | 학습창별 F1 | `analysis/experiments/accuracy85_attempt/figures/rolling_window_f1.png` | 재학습 전략 비교 |
| 그림 A9 | 연도·월별 수요 분포 | `analysis/experiments/multiyear_training/figures/yearly_monthly_demand.png` | 라벨 분포 이동 |

사용하지 않는 그림: `07_missingness.png`(표로 대체), `11_daily_actual_predicted.png`, `12_bus_monthly.png`(버스는 모델에서 제외), `04_pr_curves.png`, `05_calibration.png`, `monthly_prevalence_comparison.png`, `precision_recall.png`(다년도).

## 본문 표 (6개)

| 번호 | 제목 | 원본 | 선택 이유 | 핵심 해석 |
|---|---|---|---|---|
| 표 1 | 사용 데이터 요약 | `reports/data_inventory.md`, `reports/handoff_v2.md` | 데이터 종류·출처·기간·역할을 한 번에 정리한다. | 지하철은 목표변수, 공연·기상은 설명변수, 버스는 월 합계라서 제외. |
| 표 2 | 주요 모델링 방법과 실험 목적 | `analysis/results.md`, `classification_improvement/results.md`, `accuracy85_attempt/results.md` | 단계별로 어떤 알고리즘을 왜 썼는지 보여 준다. | 각 실험은 직전 단계의 문제에 대응한다. |
| 표 3 | 초기 회귀모델 테스트 성능 | `analysis/tables/regression_metrics.csv` | 회귀를 실제로 수행했다는 근거이자, 기준모델과의 비교다. | 최선 RF A의 MAE 106.94명이 기준모델 101.89명보다 나쁘다. |
| 표 4 | 초기 모델과 주요 개선 모델의 분류 성능 | `analysis/tables/diagnostic_metrics.csv`, `classification_improvement/tables/model_comparison.csv`, `accuracy85_attempt/model_comparison.csv`, `multiyear_training/multiyear_model_comparison.csv` | 연구 흐름 전체의 성능 변화를 요약한다. 평가 조건별로 칸을 나눈다. | F1이 0에서 0.47~0.54로 올랐다. 그러나 정확도는 항상 일반 예측(0.69~0.71)을 넘지 못했다. |
| 표 5 | 공연·기상정보 추가 효과 (a) 초기 회귀 MAE (b) 개선 분류 F1·AUC | `analysis/tables/regression_metrics.csv`, `classification_improvement/tables/model_comparison.csv` | 연구 질문에 대한 직접 답이다. | 방향이 알고리즘마다 다르다. 일관된 개선은 확인되지 않았다. |
| 표 6 | 평가 표본 민감도 (66일 vs 89일) | `missingness_sensitivity/cohort_performance.csv`, `composition_decomposition.csv` | 결측을 원인으로 단정하지 않는 근거다. | Accuracy 변화 −0.30%p. 대부분 월 구성 효과다. |

## 부록 표

- 표 A1: 초기 분류 9개 모델 전체 테스트 지표 (`analysis/tables/classification_metrics.csv`)
- 표 A2: 개선 실험 15개 후보의 Q4 지표 전체 (`classification_improvement/results.md` 6절 표)
- 표 A3: 85% 시도 전체 후보 (`accuracy85_attempt/model_comparison.csv`)
- 표 A4: 날짜 단위 부트스트랩 MAE 차이 (`analysis/tables/paired_date_bootstrap.csv`)
- 표 A5: 실험 설정·하이퍼파라미터 (`classification_improvement/tables/experiment_config.csv`, `parameter_selection.csv`)
- 표 A6: 다년도 학습 24개 모델 전체 (`multiyear_training/multiyear_model_comparison.csv`)
