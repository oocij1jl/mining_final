# 다년도 학습 재현 방법

R 4.6.1에서 실제 실행했다. 기존 데이터·모델·`report/`는 읽기만 한다. 생성물은 모두 이 폴더에 쓴다.

사용 패키지: `dplyr`, `ggplot2`, `ranger`, `xgboost`, `jsonlite`, `Matrix` (기존 프로젝트의 `analysis/.Rlibrary` 및 분류 실험 `.Rlibrary` 사용). 패키지 새 설치는 필요하지 않았다.

```sh
Rscript analysis/experiments/multiyear_training/prepare_multiyear.R
Rscript analysis/experiments/multiyear_training/run_multiyear.R
Rscript analysis/experiments/multiyear_training/write_multiyear_report.R
Rscript analysis/experiments/multiyear_training/verify_multiyear.R
```

공식 원본 네 파일은 `inputs/`에 보존되어 있다. 1~8호선 [OA-12921](https://data.seoul.go.kr/dataList/OA-12921/F/1/datasetView.do) 파일 목록의 2024년 `24.1~24.12`(seq 44) 및 2023년 `23.1~23.12`(seq 45), 9호선 [OA-22441](https://data.seoul.go.kr/dataList/OA-22441/F/1/datasetView.do)의 `20241231`(seq 10) 및 `20231231`(seq 9) 파일이다. 공식 페이지의 `downloadFile()` POST 경로를 사용했고 파일 헤더의 공식 파일명, 크기와 MD5를 기록했다. 다운로드 후 원본 바이트를 수정하지 않았다.

`prepare_multiyear.R`는 CP949 원본을 읽어 날짜×호선·역번호×06~23시 행으로 정규화하고, 중복·결측·음수·2025 원본과 정제본 일치를 검사한다. `run_multiyear.R`는 기존 q80 기준을 재생성해 이전 라벨과 4,752행을 대조하고 A/B/C 모델 24개를 같은 6,408행에 실행한다. 첫 12개 기본 비교는 학습 연도만 달라지며, 나머지 12개는 계절·연도·가중치 민감도다. 기존 확률 기준을 그대로 사용한다.

2023/24 공휴일은 `prepare_multiyear.R`의 고정 날짜 목록이다. 2025 공휴일은 기존 정제 CSV의 값을 사용한다. 다음 날 예측을 가정하므로 모든 수요 lag는 이전 날짜다. 평가기간 Q4는 이미 반복 검토된 개발 자료다.

주요 출력: `multiyear_model_comparison.csv`, `multiyear_predictions.csv`, `yearly_data_quality.csv`, `yearly_distribution_comparison.csv`, `results.md`, `multiyear_handoff.md`, `figures/`. 정규화 중간 자료는 `intermediate/`에 별도 보관한다.
