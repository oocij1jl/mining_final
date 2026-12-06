# R 실행 안내

R 버전: R version 4.6.1 (2026-06-24). 사용 패키지: dplyr, ggplot2, jsonlite, ranger, xgboost, Matrix. 설치된 패키지만 사용했으며 새 설치는 하지 않았다.

프로젝트 루트에서 다음 순서로 실행한다:

```bash
Rscript analysis/experiments/accuracy85_attempt/run_accuracy85.R
EXITON_STAGE=extensions Rscript analysis/experiments/accuracy85_attempt/run_accuracy85.R
Rscript analysis/experiments/accuracy85_attempt/finalize_accuracy85.R
```

첫 단계는 P0/P1, 둘째 단계는 P2 및 조건부 P4, 셋째 단계는 전체 보고서와 그래프를 생성한다. 모든 파일은 이 폴더에만 기록한다. 실행 시간이 긴 일간 Random Forest 적합이 포함된다.

고정 라벨: 2025년 9월 29일까지의 기존 포함 학습행에서 계산한 역·요일·시간별 80백분위수(type=7). 기준은 Q4 평가 도중 변경하지 않는다. 고정 직접 분류 확률 임계값: XGBoost A 0.29, RF A 0.26. 회귀는 예측 인원이 q80을 초과하는지 직접 비교한다.

학습은 평가일 이전 날짜까지 사용한다. 이전 날짜의 승차량이 다음 날 예측 전에 확인 가능하다는 운영 가정은 실제 공개 시각으로 검증되지 않았다. predictions.csv의 p는 직접 분류에서 확률, 회귀 후 분류에서 예측 인원/q80 비율이다. 기존 모델·자료·보고서·PDF를 수정하지 않는다.
