#!/usr/bin/env Rscript
# Generate explanatory Markdown only from executed R CSV outputs.
args <- commandArgs(FALSE)
here <- normalizePath(dirname(sub('^--file=', '', args[grepl('^--file=', args)][1])))
scores <- read.csv(file.path(here,'multiyear_model_comparison.csv'))
shift <- read.csv(file.path(here,'yearly_label_shift.csv'))
summary <- read.csv(file.path(here,'yearly_distribution_summary.csv'))
quality <- read.csv(file.path(here,'yearly_data_quality.csv'))
schema <- read.csv(file.path(here,'source_schema_audit.csv'))
stopifnot(nrow(scores)==24,nrow(quality)==12,nrow(schema)==5,
          all(scores$n==6408),all(quality$missing_days==0),
          all(quality$duplicate_hours==0),all(quality$negative_counts==0))
main <- scores[scores$variant=='base',]
sens <- scores[scores$variant!='base',]
f <- function(x) ifelse(is.na(x),'NA',sprintf('%.3f',x))
fmt_table <- function(x) {
  rows <- apply(x,1,function(z) paste0('| ',paste(z,collapse=' | '),' |'))
  paste(c(paste0('| ',paste(names(x),collapse=' | '),' |'),
          paste0('| ',paste(rep('---',ncol(x)),collapse=' | '),' |'),rows),collapse='\n')
}
display <- function(x) {
  out <- data.frame(기간=sub('_.*','',x$training),
                    방식=ifelse(x$task=='classification','직접분류','회귀→분류'),
                    알고리즘=ifelse(x$algorithm=='xgboost','XGBoost','RF'),
                    Accuracy=f(x$Accuracy),Precision=f(x$Precision),
                    Recall=f(x$Recall),F1=f(x$F1),
                    BalancedAccuracy=f(x$BalancedAccuracy),
                    ROC_AUC=f(x$ROC_AUC),AP=f(x$AveragePrecision),
                    TP=x$TP,FP=x$FP,FN=x$FN,TN=x$TN)
  fmt_table(out)
}
get <- function(set,algo,task,v='base')
  scores[scores$training==set & scores$algorithm==algo &
           scores$task==task & scores$variant==v,]
a_xgb <- get('A_2025','xgboost','classification')
b_xgb <- get('B_2024_2025','xgboost','classification')
c_xgb <- get('C_2023_2024_2025','xgboost','classification')
a_rf <- get('A_2025','ranger','classification')
b_rf <- get('B_2024_2025','ranger','classification')
c_rf <- get('C_2023_2024_2025','ranger','classification')
b_rfr <- get('B_2024_2025','ranger','regression')
c_rfr <- get('C_2023_2024_2025','ranger','regression')
best_acc <- scores[which.max(scores$Accuracy),]
best_f1 <- scores[which.max(scores$F1),]
success <- subset(scores,Accuracy>=.85 & Recall>=.7 & Precision>=.8)
positive <- main$TP[1]+main$FN[1]
normal_accuracy <- 1-positive/6408

label_tab <- data.frame(연도=shift$year,학습행=shift$n,관측일=shift$days,
                        평균승차=f(shift$mean_boarding),중앙값=f(shift$median_boarding),
                        분산=f(shift$variance_boarding),고정기준_양성률=f(shift$positive_rate))
dist_tab <- data.frame(코호트=summary$cohort,관측행=summary$n,관측일=summary$days,
                       평균승차=f(summary$mean_boarding),중앙값=f(summary$median_boarding),
                       분산=f(summary$variance_boarding),고정기준_양성률=f(summary$positive_rate_fixed_2025_q80))
sens_tab <- data.frame(기간=sub('_.*','',sens$training),
                       알고리즘=ifelse(sens$algorithm=='xgboost','XGBoost','RF'),
                       설정=sens$variant,Accuracy=f(sens$Accuracy),
                       Precision=f(sens$Precision),Recall=f(sens$Recall),F1=f(sens$F1))

result <- c(
  '# EXIT ON — 2023·2024년 추가 학습 실험 결과',
  '',
  sprintf('**결론:** 공식 2023·2024년 데이터를 실제로 추가해 R에서 24개 모델을 실행했다. 같은 2025년 10월 1일~12월 28일 89일·6,408행에서 2024년 추가는 일부 모델의 F1을 소폭 개선했으나, 2023년 추가 효과는 알고리즘에 따라 엇갈렸다. Accuracy≥0.85, Recall≥0.70, Precision≥0.80을 동시에 만족한 모델은 **%d개**다. 기존에 여러 번 검토한 Q4이므로 전부 탐색적 평가다.',nrow(success)),
  '',
  '## 공식 원본과 호환성',
  '',
  '- 1~8호선: [서울 열린데이터광장 OA-12921](https://data.seoul.go.kr/dataList/OA-12921/F/1/datasetView.do)의 `24.1~24.12` 및 `23.1~23.12` CSV.',
  '- 9호선 2·3단계: [서울 열린데이터광장 OA-22441](https://data.seoul.go.kr/dataList/OA-22441/F/1/datasetView.do)의 `20241231` 및 `20231231` CSV.',
  '- 다운로드한 네 파일은 작업 환경의 `inputs/`에 원본 바이트로 보존했다. Git 보고서용 커밋에는 포함하지 않았다. 크기·MD5·원본 열 이름은 [source_schema_audit.csv](source_schema_audit.csv)에 기록했다.',
  '- 2023년 1~8호선 `수송일자/승하차구분/06-07시간대`, 2024년은 `날짜/구분/06시-07시`처럼 열 이름이 다르다. 9호선은 두 연도 모두 `순승차`이며 1~8호선은 `승차`다. 2024년 9호선의 천 단위 쉼표를 숫자로 파싱했다.',
  '- 역명은 1~8호선에 부역명 표기가 있으므로 호선·역번호(2556, 2814, 4136, 4135)로 연결했다. 공식 원본 2025년 대상 26,280행과 기존 정제 승차량이 전부 일치했다.',
  sprintf('- 대상 4개 역·호선 모두 2023년 365일, 2024년 366일의 06~23시 18개 시간 구간이 완전하다. 과거 행 %s개, 누락 시간·중복·음수·비정수 승차량 0개. 최대값·99.9백분위수·역 중앙값 10배 초과 횟수는 이상치 검토용으로 기록했으며 근거 없이 제거하지 않았다. 2025년까지의 상세 검사는 [yearly_data_quality.csv](yearly_data_quality.csv)에 있다.',format(sum(quality$hourly_rows[quality$year<2025]),big.mark=',')),
  '',
  '## 데이터 분포와 라벨 이동',
  '',
  '아래 첫 표의 2025년은 기존 분석에 실제 포함된 1~9월 학습행이다. 2023·2024년은 연간 전체 행이므로 단순 평균 차이에는 계절 구성 차이도 섞여 있다. 다음 표에 2025년 전체 연간 분포를 별도로 제공한다.',
  '',fmt_table(label_tab),'',fmt_table(dist_tab),'',
  sprintf('2025년 학습 q80을 과거 연도에 그대로 적용하면 고수요 비율은 2023년 %.1f%%, 2024년 %.1f%%, 2025년 학습 %.1f%%다. Q4 평가기간의 실제 양성은 %d/%d(%.1f%%)로 더 높다. 이는 라벨·수요 분포 이동이 있음을 보여주지만 특정 원인의 인과 효과를 입증하지는 않는다.',100*shift$positive_rate[shift$year==2023],100*shift$positive_rate[shift$year==2024],100*shift$positive_rate[shift$year==2025],positive,6408,100*positive/6408),
  '역·월별 평균·중앙값·분산·양성률은 [yearly_distribution_comparison.csv](yearly_distribution_comparison.csv)와 아래 그래프에 있다. 2025년 전체 연간 분포는 설명용으로만 사용하고 학습·모델 선택에는 넣지 않았다.',
  '', '![연도·월별 수요 분포](figures/yearly_monthly_demand.png)', '',
  '## 공정한 학습 기간 비교',
  '',
  '- A: 2025년 1~9월 기존 포함행 18,864개; B: 2024년 전체 + 동일 2025년 행 45,216개; C: 2023·2024년 전체 + 동일 2025년 행 71,496개.',
  '- 모든 모델은 같은 2025년 Q4 6,408행을 평가한다. 역×요일×시간의 2025년 학습 q80(type 7)을 고정하고, 과거 연도 라벨에도 사후 적용했다. 기존 7월 선택 분류 확률 기준(XGBoost 0.29, RF 0.26)과 기존 모델 설정을 유지했다. 회귀모델은 예측 승차량이 그 q80을 초과하면 1이다.',
  '- 설명변수는 역·요일·시간·주말·공휴일과 전일/전주 승차량·이전 7/28일 평균/표준편차·q80 대비 과거 수요로 제한했다. 2025년 특징을 과거 연도와 이어 붙여 재계산하지 않았다. 당일 실제 승차량 및 당일 다른 시간대 관측값은 설명변수에 없다.',
  '- 2024년 하반기에서 설정을 재선택하지 않았다. 과거 라벨 자체가 이후 2025년 학습 q80에 의해 사후 부여되므로 이를 독립적인 과거 검증으로 해석할 수 없다. 연도/계절/가중치 실험은 사전 정의한 민감도 비교이며 Q4에 맞춰 선택한 최종 모델이 아니다.',
  '',display(main),'',
  sprintf('항상 일반 수요라고 예측하면 이 표본에서 Accuracy는 %.3f이지만 Recall=0이다. 따라서 최고 Accuracy만으로 모델 성공을 판정하지 않았다.',normal_accuracy),
  '',
  '## 핵심 연구 질문에 대한 답',
  '',
  sprintf('1. **2024년 추가:** XGBoost 직접분류 F1 %.3f→%.3f(+%.3f), Recall %.3f→%.3f이나 Accuracy %.3f→%.3f로 낮아졌다. RF 직접분류는 F1 %.3f→%.3f(+%.3f), Accuracy %.3f→%.3f로 소폭 올랐다. 즉 탐지 성능의 작은 개선은 있으나 일관된 큰 개선은 아니다.',a_xgb$F1,b_xgb$F1,b_xgb$F1-a_xgb$F1,a_xgb$Recall,b_xgb$Recall,a_xgb$Accuracy,b_xgb$Accuracy,a_rf$F1,b_rf$F1,b_rf$F1-a_rf$F1,a_rf$Accuracy,b_rf$Accuracy),
  sprintf('2. **2023년 추가:** XGBoost 직접분류는 B→C F1 %.3f→%.3f로 악화했다. RF 직접분류는 %.3f→%.3f로 소폭 개선했다. 따라서 2023년 추가가 모든 모델에 유익하다고 할 수 없고, XGBoost에서는 저하가 관측됐다.',b_xgb$F1,c_xgb$F1,b_rf$F1,c_rf$F1),
  sprintf('3. **계절·연도·최근 가중치:** 이 변수·가중치 후보의 직접분류 점수는 아래 표와 같다. 예를 들어 C XGBoost의 계절 특징은 Accuracy %.3f까지 올렸지만 F1 %.3f, Recall %.3f로 C 기본의 F1 %.3f, Recall %.3f보다 낮다. 계절 정보의 안정적인 고수요 탐지 개선은 확인되지 않았다.',get('C_2023_2024_2025','xgboost','classification','season')$Accuracy,get('C_2023_2024_2025','xgboost','classification','season')$F1,get('C_2023_2024_2025','xgboost','classification','season')$Recall,c_xgb$F1,c_xgb$Recall),
  sprintf('4. **직접분류 대 회귀→분류:** C RF 회귀→분류가 전체 최고 Accuracy %.3f이지만 Recall %.3f, F1 %.3f이다. C RF 직접분류는 Accuracy %.3f, Recall %.3f, F1 %.3f로 고수요 탐지에는 더 낫다. 회귀 예측 MAE/RMSE와 분류 지표 모두 CSV에 있다.',c_rfr$Accuracy,c_rfr$Recall,c_rfr$F1,c_rf$Accuracy,c_rf$Recall,c_rf$F1),
  sprintf('5. **목표:** 24개 중 목표 동시 충족은 %d개. 최고 F1은 %s의 %.3f(Accuracy %.3f, Recall %.3f, Precision %.3f)이다. 이 값도 이전 2025년 일간 expanding RF의 F1 약 0.538보다 높지 않다. 최고 Accuracy는 별개 모델 %s의 %.3f다.',nrow(success),best_f1$model,best_f1$F1,best_f1$Accuracy,best_f1$Recall,best_f1$Precision,best_acc$model,best_acc$Accuracy),
  '',fmt_table(sens_tab),'',
  '![학습 기간별 F1](figures/multiyear_f1.png)', '',
  '![정밀도와 재현율](figures/precision_recall.png)', '',
  '## 해석 범위',
  '',
  '직접분류에서 어느 학습 기간이 가장 나은지는 알고리즘과 지표에 따라 다르다. XGBoost F1은 B가 A/C보다 높고, RF F1은 C가 가장 높다. RF 회귀의 높은 Accuracy는 고수요를 많이 놓치는 대가가 크다. 2023년의 낮은 고정기준 양성률과 2025년 Q4의 높은 양성률은 과거 연도 학습의 한계일 수 있으나, 이번 비교만으로 저하 원인을 분리해 확정할 수 없다.',
  '2025년 Q4는 기존 프로젝트에서 이미 반복 검토했으므로 새 최고점은 독립 미래 검증치가 아니다. 전일 수요가 다음 날 예측 시점 전에 제공된다는 운영 가정도 실제 공개 시각으로 검증하지 못했다. 2023/24 공휴일은 코드에 날짜를 명시해 만들었으나 공식 특일 API와 교차검증하지 않았다. 결과는 예측 가능성 탐색 자료로 사용해야 한다.',
  '',
  '보고서용 수치 원본: [multiyear_model_comparison.csv](multiyear_model_comparison.csv), [yearly_data_quality.csv](yearly_data_quality.csv), [yearly_distribution_comparison.csv](yearly_distribution_comparison.csv). 실행 코드와 원본 CSV는 작업 환경에 별도 보존했다.'
)
writeLines(result,file.path(here,'results.md'),useBytes=TRUE)

handoff <- c(
  '# EXIT ON 다년도 학습 결과 전달', '',
  '보고서 담당자에게 전달할 수치와 해석이다. 이 파일은 기존 `report/` 또는 최종 보고서를 수정하지 않는다.', '',
  sprintf('- 평가: 2025-10-01~2025-12-28, 89일, 동일한 6,408개 역·시간 행, 실제 고수요 %d개(%.1f%%). 기존 2025 학습 q80과 분류 확률 기준을 고정했다.',positive,100*positive/6408),
  sprintf('- 2024년 추가 XGBoost 직접분류: Accuracy %.3f→%.3f, F1 %.3f→%.3f, Recall %.3f→%.3f.',a_xgb$Accuracy,b_xgb$Accuracy,a_xgb$F1,b_xgb$F1,a_xgb$Recall,b_xgb$Recall),
  sprintf('- 2023년까지 추가 XGBoost 직접분류: F1 %.3f로 B보다 낮아졌다. 2023년 추가가 반드시 개선이라고 쓰면 안 된다.',c_xgb$F1),
  sprintf('- RF 직접분류 A/B/C의 F1은 %.3f/%.3f/%.3f. C가 해당 동일 설정 중 최고지만 기존 일간 재학습 RF F1 약 0.538보다 높지 않다.',a_rf$F1,b_rf$F1,c_rf$F1),
  sprintf('- 전체 최고 Accuracy %.3f는 C RF 회귀→분류에서 나왔으나 Recall %.3f, F1 %.3f로 고수요 탐지가 약하다. 최고 F1 %.3f는 다른 모델에서 나왔다.',best_acc$Accuracy,best_acc$Recall,best_acc$F1,best_f1$F1),
  sprintf('- 목표 Accuracy≥0.85·Recall≥0.70·Precision≥0.80 동시 달성: %d개.',nrow(success)),
  sprintf('- 2025 q80을 과거에 적용한 양성률은 2023 %.1f%%, 2024 %.1f%%, 2025 학습 %.1f%%. 원인 해석은 추정으로 구분해야 한다.',100*shift$positive_rate[1],100*shift$positive_rate[2],100*shift$positive_rate[3]),
  '- 2023/24 공식 원본은 4개 파일 모두 확보했다. 대상 역 누락 날짜/시간 없음. 2025 원본과 정제 26,280행 일치.',
  '- Q4를 이미 반복 검토했으므로 이 결과는 탐색적 민감도 분석이며 독립 미래 성능이 아니다.',
  '', '[상세 결과](results.md) · [전체 성능표](multiyear_model_comparison.csv) · [월별 분포](yearly_distribution_comparison.csv)'
)
writeLines(handoff,file.path(here,'multiyear_handoff.md'),useBytes=TRUE)

readme <- c('# 다년도 학습 재현 방법','',
  'R 4.6.1에서 실제 실행했다. 기존 데이터·모델·`report/`는 읽기만 한다. 생성물은 모두 이 폴더에 쓴다.','',
  '사용 패키지: `dplyr`, `ggplot2`, `ranger`, `xgboost`, `jsonlite`, `Matrix` (기존 프로젝트의 `analysis/.Rlibrary` 및 분류 실험 `.Rlibrary` 사용). 패키지 새 설치는 필요하지 않았다.','',
  '```sh',
  'Rscript analysis/experiments/multiyear_training/prepare_multiyear.R',
  'Rscript analysis/experiments/multiyear_training/run_multiyear.R',
  'Rscript analysis/experiments/multiyear_training/write_multiyear_report.R',
  'Rscript analysis/experiments/multiyear_training/verify_multiyear.R',
  '```','',
  '공식 원본 네 파일은 `inputs/`에 보존되어 있다. 1~8호선 [OA-12921](https://data.seoul.go.kr/dataList/OA-12921/F/1/datasetView.do) 파일 목록의 2024년 `24.1~24.12`(seq 44) 및 2023년 `23.1~23.12`(seq 45), 9호선 [OA-22441](https://data.seoul.go.kr/dataList/OA-22441/F/1/datasetView.do)의 `20241231`(seq 10) 및 `20231231`(seq 9) 파일이다. 공식 페이지의 `downloadFile()` POST 경로를 사용했고 파일 헤더의 공식 파일명, 크기와 MD5를 기록했다. 다운로드 후 원본 바이트를 수정하지 않았다.','',
  '`prepare_multiyear.R`는 CP949 원본을 읽어 날짜×호선·역번호×06~23시 행으로 정규화하고, 중복·결측·음수·2025 원본과 정제본 일치를 검사한다. `run_multiyear.R`는 기존 q80 기준을 재생성해 이전 라벨과 4,752행을 대조하고 A/B/C 모델 24개를 같은 6,408행에 실행한다. 첫 12개 기본 비교는 학습 연도만 달라지며, 나머지 12개는 계절·연도·가중치 민감도다. 기존 확률 기준을 그대로 사용한다.','',
  '2023/24 공휴일은 `prepare_multiyear.R`의 고정 날짜 목록이다. 2025 공휴일은 기존 정제 CSV의 값을 사용한다. 다음 날 예측을 가정하므로 모든 수요 lag는 이전 날짜다. 평가기간 Q4는 이미 반복 검토된 개발 자료다.','',
  '주요 출력: `multiyear_model_comparison.csv`, `multiyear_predictions.csv`, `yearly_data_quality.csv`, `yearly_distribution_comparison.csv`, `results.md`, `multiyear_handoff.md`, `figures/`. 정규화 중간 자료는 `intermediate/`에 별도 보관한다.'
)
writeLines(readme,file.path(here,'README.md'),useBytes=TRUE)
cat('Wrote results.md, multiyear_handoff.md, README.md from 24 executed model rows.\n')
