# EXIT ON 정확도 85% 구조 개선 실험

**결론: 89일 전체 6,408행에서 Accuracy≥0.85, Recall≥0.70, Precision≥0.80의 동시 목표를 달성하지 못했다.** 2025년 10~12월은 이미 반복 검토된 자료이므로 모든 새 점수는 탐색적 평가이며 미래 독립 검증이 아니다.

고수요 라벨은 2025년 9월 29일까지의 기존 포함 학습행에서 역·요일·시간별 승차량 80백분위수(type=7)로 계산한 기준을 89일 전체에 고정했다. 당일 승차량과 당일 다른 시간대 승차량은 설명변수에 넣지 않았다. 매주/매일 재학습 시 평가일 이전에 끝난 날짜만 학습했다. 전날 데이터가 다음 날 예측 전에 공개된다는 운영 가정은 실제 공개 시각을 확인하지 못했다.

## 기존 모델과 기준선

| model | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- |
| always_high | 0.308 | 0.308 | 1.000 | 0.471 | 0.500 | 0.308 |
| always_normal | 0.692 | NA | 0.000 | 0.000 | 0.500 | 0.308 |
| existing_ranger_A | 0.648 | 0.449 | 0.629 | 0.524 | 0.694 | 0.487 |
| existing_xgboost_A | 0.689 | 0.494 | 0.488 | 0.491 | 0.702 | 0.503 |

항상 일반 수요 모델은 양성 예측이 없어 Precision=NA, Recall=0이다. Accuracy만 높아도 성공 모델로 취급하지 않는다.

## P0: 시간창·재학습 빈도

Expanding, 56/84/120일 rolling, 최근 56일 반감기 지수 가중 expanding을 같은 89일에서 비교했다. 각 알고리즘의 기존 7월 선택 확률 기준(XGBoost 0.29, RF 0.26)을 고정했고, rolling별 라벨 기준은 재계산하지 않았다. 주간 재학습은 7일 단위로 모델을 고정하되 특징은 매일 이전 승차기록으로 갱신한다. 일간 재학습은 expanding과 rolling84를 비교했다.

| model | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- |
| P0_ranger_expanding_weekly | 0.649 | 0.452 | 0.658 | 0.536 | 0.708 | 0.507 |
| P0_ranger_expanding_weighted_weekly | 0.635 | 0.439 | 0.658 | 0.526 | 0.702 | 0.505 |
| P0_ranger_rolling120_weekly | 0.625 | 0.424 | 0.613 | 0.501 | 0.672 | 0.483 |
| P0_ranger_rolling56_weekly | 0.582 | 0.401 | 0.727 | 0.517 | 0.681 | 0.478 |
| P0_ranger_rolling84_weekly | 0.613 | 0.420 | 0.674 | 0.517 | 0.680 | 0.485 |
| P0_xgboost_expanding_weekly | 0.689 | 0.495 | 0.527 | 0.510 | 0.706 | 0.505 |
| P0_xgboost_expanding_weighted_weekly | 0.673 | 0.474 | 0.562 | 0.514 | 0.703 | 0.506 |
| P0_xgboost_rolling120_weekly | 0.677 | 0.476 | 0.489 | 0.482 | 0.680 | 0.484 |
| P0_xgboost_rolling56_weekly | 0.636 | 0.441 | 0.677 | 0.534 | 0.693 | 0.490 |
| P0_xgboost_rolling84_weekly | 0.657 | 0.455 | 0.583 | 0.511 | 0.686 | 0.485 |
| P0_ranger_expanding_daily | 0.650 | 0.453 | 0.662 | 0.538 | 0.712 | 0.513 |
| P0_ranger_rolling84_daily | 0.614 | 0.421 | 0.679 | 0.520 | 0.692 | 0.497 |
| P0_xgboost_expanding_daily | 0.688 | 0.494 | 0.532 | 0.512 | 0.707 | 0.508 |
| P0_xgboost_rolling84_daily | 0.660 | 0.460 | 0.600 | 0.521 | 0.698 | 0.502 |

## P1: 승차량 회귀 후 분류

같은 과거·달력 특징으로 log1p(승차량)을 회귀하고 expm1로 인원을 복원했다. 예측 인원이 기존 q80 기준을 초과하면 고수요로 분류한다. 분류용 확률 기준을 Q4 성능에 맞춰 선택하지 않았다. ROC-AUC/AP의 순위 점수는 예측 인원/q80이며 확률로 해석하지 않는다.

| model | MAE | RMSE | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P1_ranger_regression | 73.0 | 291.3 | 0.701 | 0.532 | 0.246 | 0.337 | 0.694 | 0.482 |
| P1_xgboost_regression | 84.1 | 308.2 | 0.684 | 0.482 | 0.363 | 0.414 | 0.669 | 0.440 |

## P2: 과거 특징 검토

동일한 89일·동일 고정 1~9월 학습 자료에서 특징 묶음만 바꿨다. 전일의 인접 시간 승차량을 포함해 모든 추가 수요 특징은 예측일 전 자료다. 모델마다 특징 수와 결과가 feature_comparison.csv에 있다. 점수 개선이 없거나 복잡도만 증가하는 묶음은 추천 설정으로 채택하지 않는다.

| model | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- |
| P2_ranger_adjacent_prior_hours | 0.646 | 0.447 | 0.634 | 0.524 | 0.694 | 0.488 |
| P2_ranger_holiday_context | 0.648 | 0.449 | 0.631 | 0.525 | 0.690 | 0.483 |
| P2_ranger_older_weekly_lags | 0.641 | 0.442 | 0.629 | 0.519 | 0.689 | 0.487 |
| P2_ranger_robust_trend | 0.649 | 0.450 | 0.622 | 0.522 | 0.689 | 0.484 |
| P2_ranger_short_lags | 0.641 | 0.441 | 0.620 | 0.515 | 0.688 | 0.480 |
| P2_xgboost_adjacent_prior_hours | 0.689 | 0.494 | 0.478 | 0.486 | 0.702 | 0.505 |
| P2_xgboost_holiday_context | 0.691 | 0.498 | 0.481 | 0.489 | 0.704 | 0.504 |
| P2_xgboost_older_weekly_lags | 0.686 | 0.490 | 0.480 | 0.485 | 0.699 | 0.501 |
| P2_xgboost_robust_trend | 0.695 | 0.504 | 0.460 | 0.481 | 0.705 | 0.507 |
| P2_xgboost_short_lags | 0.691 | 0.498 | 0.488 | 0.493 | 0.703 | 0.506 |

## P4: 제한적 설정 실험

P2의 사전 지정 short-lags 특징이 F1을 0.01 이상 높이고 Accuracy 감소가 0.03 이내인 알고리즘이 없어 추가 설정 실험을 실행하지 않았다.

P4가 실행된 경우에도 위 설정은 이미 확인된 Q4 자료에서 제한적으로 비교한 값이다. 별도 미사용 기간이 없으므로 가장 높은 후보를 독립 최종 성능으로 선언하지 않는다.

## 전체 후보 중 관측 최고치

| model | Accuracy | Precision | Recall | F1 | ROC_AUC | AveragePrecision |
| --- | --- | --- | --- | --- | --- | --- |
| P1_ranger_regression | 0.701 | 0.532 | 0.246 | 0.337 | 0.694 | 0.482 |
| P0_ranger_expanding_daily | 0.650 | 0.453 | 0.662 | 0.538 | 0.712 | 0.513 |

성능 원수치와 TP/FP/FN/TN, Balanced Accuracy, 양성비율, 예측 양성비율은 [model_comparison.csv](model_comparison.csv)에 있다. 각 모델은 동일한 89일 6,408행을 평가했다. B/C는 공연정보 미확정 23일과 입력 가용성이 달라 이번 A 구조 개선 전체 평가에서 제외했으며, 기존 [결측 민감도 분석](../missingness_sensitivity/missingness_impact.md)의 동일 관측치 비교를 참고한다.

## P3 범위

2024년 공식 원본 추가 확보는 이번 실행에서 생략했다. 2025년 원본과 호환성을 검증한 2024년 자료가 없으므로 추가 연도 효과를 주장하지 않는다.

![정밀도·재현율 목표 영역](figures/precision_recall_feasibility.png)

![학습 기간별 F1](figures/rolling_window_f1.png)
