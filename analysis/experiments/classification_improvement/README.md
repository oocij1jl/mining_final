# 분류 개선 실험 실행 안내

R version 4.6.1 (2026-06-24)

이 폴더만 쓰기 대상으로 사용한다. 기존 data/processed와 analysis 결과는 읽기 전용이다. 기존 Python 파이프라인은 그대로 유지한다. 보고서 PDF를 만들지 않는다.

```bash
cd "/Users/minseo/Desktop/mining final"
Rscript --vanilla analysis/experiments/classification_improvement/scripts/install_packages.R
Rscript --vanilla analysis/experiments/classification_improvement/scripts/run_improvement.R
Rscript --vanilla analysis/experiments/classification_improvement/scripts/verify_improvement.R
```

설치 스크립트는 필요한 패키지만 새 .Rlibrary에 설치하며 기존 analysis/.Rlibrary도 읽어 사용한다. XGBoost/glmnet 및 의존 iterators/data.table/foreach/shape가 추가되었다. 최초 실패 원인은 CRAN 접근 제한이었다. 설치된 버전:
| package | version |
| --- | --- |
| dplyr | 1.2.1 |
| tidyr | 1.3.2 |
| ggplot2 | 4.0.4 |
| rpart | 4.1.27 |
| ranger | 0.18.0 |
| Matrix | 1.7.5 |
| jsonlite | 2.0.0 |
| digest | 0.6.39 |
| xgboost | 3.2.1.1 |
| glmnet | 5.2 |

- protocol.md: 사전 고정 설계. candidate_grid.json: 유한 후보군.
- run_improvement.R: 특징, 폴드 라벨, 내부 선택, 학습, 평가, 저장/검사.
- render_results.R: 저장 표에서 results.md, 인수인계, 그래프 생성. 단독 실행 가능.
- verify_improvement.R: 새 R 프로세스에서 결과와 이전 산출물 보존을 독립 확인.
- tables/model_comparison.csv: train/internal/outer 구분, 기간·행 수·양성비율·기준·가용성 포함.
- models/: 학습된 RDS; 전처리와 특징, 모델 설정 포함.
- manifest.json, sessionInfo.txt, execution.log: 재현·실행 증거.
- 01~07 PNG: ggplot2 정적 그림. AppleGothic 사용; 다른 OS는 render_results.R의 폰트 변경 필요.
모든 성능은 이미 확인된 자료의 개발/탐색 결과다. 운영 자료 공개 지연과 독립 미래 성능은 미검증이다. 새 실행에서 XGBoost/glmnet 설치가 불가능하면 P0 모델만 실행하고 누락 알고리즘을 manifest에 확인해야 한다.
