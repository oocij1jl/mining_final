# EXIT ON R 분석 실행 안내

최종 분석 엔진은 R이다. 기존 Python 수집·전처리 파이프라인과 정제 CSV는 수정하지 않았다. Claude의 report/ 및 기존 reports/도 수정하지 않았다.

- R: R version 4.6.1 (2026-06-24)
- 패키지: dplyr 1.2.1, tidyr 1.3.2, ggplot2 4.0.4, ranger 0.18.0, rpart 4.1.27, jsonlite 2.0.0, digest 0.6.39, gridExtra 2.3.1
- 사용자 라이브러리: `analysis/.Rlibrary`. 부족했던 ranger/jsonlite/digest와 의존 패키지만 추가 설치했다. 처음에는 샌드박스의 CRAN 접근 제한으로 실패했고 승인된 네트워크 접근 후 설치에 성공했다.
- 처음의 Python 환경 점검에서 sklearn/matplotlib이 없어 analysis/.python_packages에 설치했다. R로 전환한 이후 최종 분석에서는 사용하지 않는다. Python 초안은 실행하지 않고 참고용으로 보존했다.
- 재현 환경 세부: `sessionInfo.txt`. 모델 random seed=20261206, ranger num.threads=2.

## 실행

프로젝트 루트에서:

```bash
Rscript --vanilla analysis/scripts/install_packages.R
Rscript --vanilla analysis/scripts/run_analysis.R
Rscript --vanilla analysis/scripts/verify_outputs.R
```

install_packages.R은 미설치 패키지만 확인·설치한다. run_analysis.R은 읽기 전용 CSV를 직접 읽고 감사·EDA·학습·평가·results.md를 생성한다. 재실행 시 analysis/의 같은 이름 산출물을 갱신한다. 외부 원본 API는 호출하지 않는다. verify_outputs.R은 저장된 RDS 예측과 CSV 지표, 입력 해시, 그림 PNG 및 본문 표를 검증하고 manifest를 완료 상태로 만든다.

## 결과 읽기

- `results.md`: 인용 가능한 실제 수치, 원본 절대경로, 제외 사유, 결론과 한계.
- `protocol_R.md`: 성능 산출 전에 정한 R 설정. `protocol.md`는 폐기하지 않고 보존한 Python 초안이다.
- `tables/`: 회귀·분류 성능, A/B/C 변화, 동일 행 membership, 라벨 임계값, 전처리 규칙, 예측값 및 검증 기록.
- `figures/`: R ggplot2 그래프 13개. 한국어 폰트 AppleGothic을 사용했다. 다른 OS에서는 run_analysis.R의 폰트를 설치된 한글 폰트로 바꿀 수 있다(모델 수치에는 영향 없음).
- `models/`: 30개 R 모델 RDS. list의 fit, preprocess, features를 이용해 신규 행에 동일 전처리 후 predict한다.
- `manifest.json`: 실제 생성 파일, 입력 식별정보, 실행 상태, 실패·복구 기록.
- `scripts/run_analysis.py`: R 전환 이전에 작성한 미실행 참고 코드. 최종 실행 명령에 포함하지 않는다.

A/B/C의 B는 검증 가능한 S-DoT 기온·습도다. 강수값은 단위·빈칸 의미가 불확실하여 B_rain/C_rain에만 추가한다. 관측 기상 및 사후 재구성 일정에 조건부인 실험이므로 실제 예보 기반 운영 성능이나 인과 효과를 주장하지 않는다.

## 범위

P0/P1 및 버스 월합계 보조 분석을 수행한다. 2025년 기상 원천 복구, 미확정 공연 재판정, 실제 공연 종료시각 확보, 일별 버스 모델링, 최종 PDF 집필은 이 작업에서 수행하지 않았다.
