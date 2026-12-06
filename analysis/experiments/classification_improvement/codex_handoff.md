# Claude 인수인계: 고수요 분류 개선 실험

사전 추천 xgboost_A의 10~12월 결과: n=4752, 양성비율=0.2986, threshold=0.29, Accuracy=0.6917, Precision=0.4829, Recall=0.4581, F1=0.4702, ROC-AUC=0.6971, AP=0.4940.

평가 후 관측된 10~12월 최고 F1 후보는 ranger_A: Accuracy=0.6515, Precision=0.4391, Recall=0.6025, F1=0.5080, ROC-AUC=0.6913, AP=0.4836. 이는 탐색적 최고점이며 독립적으로 선택·확증된 최종 우승 모델이 아니다.

이번 산출물만 참고하고 기존 실패 결과를 삭제하거나 덮어쓰지 말 것. 본 실험은 기존 진단을 바탕으로 추가한 개발 실험이다. 85%나 실운영 성능 달성을 무조건 주장하지 말 것.

## 보고서 표·그림 위치
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/model_comparison.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/abc_comparison.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/feature_ablation.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/threshold_comparison.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/confusion_matrices.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/experiment_config.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/split_summary.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/calibration_bins.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/tables/coefficient_stability.csv
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/figures/01_temporal_comparison.png
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/figures/02_abc_q4.png
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/figures/03_threshold_tradeoff.png
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/figures/04_pr_curves.png
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/figures/05_calibration.png
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/figures/06_confusion_recommended.png
- /Users/minseo/Desktop/mining final/analysis/experiments/classification_improvement/figures/07_ablation.png

## 인용 규칙
각 수치에 eval_start/end, n, positive_rate, threshold/threshold_method, feature_group와 exploratory 상태를 함께 기재한다. 수치는 반올림 전 CSV가 원본이다. results.md의 표는 CSV에서 자동 생성했다.
8월/9월/Q4 라벨 기준은 각 학습 기간에서 다시 계산했다. 기존 고정 1~7월 라벨 결과와 단순 전후 차감하지 말 것. 같은 폴드 내 rf_legacy_B recipe와 비교한다. historical_reference는 과거 진단으로 분리한다.
A는 과거 수요 포함, B는 전일 기상, C는 재구성 공연정보 조건부다. observed/reference/legacy는 당일 실측 기상을 사용하여 사전 예측으로 주장할 수 없다. C도 당시 공지 이력이 검증되지 않았다. 과거 승차량/기상의 운영 시점 공개 속도는 확인하지 못했다.
7월 선택 모델과 Q4에서 사후에 가장 높은 모델을 구분할 것. 0.5와 july_constrained_F1 점수를 혼합하지 말 것. Precision NA는 양성 예측 없음이며 0으로 임의 대체하지 말 것. AP는 계단식 Average Precision이다.
학습 점수는 *_train, 후보 선택은 tune, 확률 기준 선택은 calibrate다. 이를 독립 테스트 성능으로 사용하지 말 것. 10~12월도 탐색적 재평가다. 신규 독립 검증은 후속 미사용 기간이 필요하다.
report/와 기존 PDF는 수정하지 않았다. 이 인수인계 파일은 저장만 했으며 외부 메시지를 전송하지 않았다.
