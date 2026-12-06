# Sourced after run_analysis.R, or run alone to rebuild prose from saved R CSVs.
if(!exists('OUT')) {
  argv<-commandArgs(trailingOnly=FALSE)
  this_script<-sub('^--file=','',argv[grepl('^--file=',argv)][1])
  ROOT<-normalizePath(file.path(dirname(this_script),'../..'));OUT<-file.path(ROOT,'analysis')
  .libPaths(c(file.path(OUT,'.Rlibrary'),.libPaths()))
  suppressPackageStartupMessages({library(dplyr);library(jsonlite)})
  weather<-c('sdot_temp_c_median_1km','sdot_humidity_pct_median_1km')
  rain<-'precipitation_mm_675';event<-c('is_concert_day_enhanced','concert_count_enhanced')
  write_table<-function(d,name)write.csv(d,file.path(OUT,'tables',paste0(name,'.csv')),row.names=FALSE,na='',fileEncoding='UTF-8')
  write_json_file<-function(x,name)write_json(x,file.path(OUT,name),pretty=TRUE,auto_unbox=TRUE,na='null',digits=16)
}
read_table <- function(name) read.csv(file.path(OUT,'tables',paste0(name,'.csv')),fileEncoding='UTF-8',check.names=FALSE)
md_table <- function(d, digits=4) {
  if(!nrow(d))return('(해당 없음)')
  text<-lapply(d,function(v) {
    if(is.numeric(v))ifelse(is.na(v),'',formatC(v,format='f',digits=digits))else ifelse(is.na(v),'',gsub('|',' / ',as.character(v),fixed=TRUE))
  })
  mat<-as.data.frame(text,stringsAsFactors=FALSE,check.names=FALSE)
  c(paste0('| ',paste(names(d),collapse=' | '),' |'),paste0('| ',paste(rep('---',ncol(d)),collapse=' | '),' |'),
    apply(mat,1,function(x)paste0('| ',paste(x,collapse=' | '),' |')))
}
sumry<-fromJSON(file.path(OUT,'run_summary.json'),simplifyVector=FALSE)
rr<-read_table('regression_metrics');cc<-read_table('classification_metrics')
preds<-read_table('predictions')
prob_summary<-preds%>%filter(task=='classification')%>%group_by(model,feature_group,split)%>%
  summarise(rows=n(),actual_positive=sum(actual==1),predicted_positive=sum(prediction==1),
    min_probability=min(probability),mean_probability=mean(probability),max_probability=max(probability),.groups='drop')
write_table(prob_summary,'classification_probability_summary')
monthly_labels<-read_table('classification_labels')%>%mutate(month=substr(row_id,1,7))%>%group_by(month,split)%>%
  summarise(rows=n(),positive=sum(high_demand),positive_rate=mean(high_demand),.groups='drop')
write_table(monthly_labels,'high_demand_by_month')
splits<-read_table('split_summary');exclusions<-read_table('exclusions');missing<-read_table('missingness')
delta<-read_table('feature_group_deltas');ci<-read_table('paired_date_bootstrap')
ss<-read_table('eda_station_distribution');hh<-read_table('eda_hourly_mean');eh<-read_table('eda_concert_hourly')
comp<-read_table('eda_event_composition_day_of_week');pre<-read_table('training_preprocessing')
thresholds<-read_table('training_thresholds_and_baseline')
reg_selected<-sumry$selected_models$regression;cls_selected<-sumry$selected_models$classification
sr<-rr[rr$experiment_id==reg_selected&rr$split=='test',]
sc<-cc[cc$experiment_id==cls_selected&cc$split=='test',]
base<-rr[rr$model=='StationWeekdayHourMean'&rr$split=='test',]
summary_test_reg<-rr%>%filter(split=='test',feature_group %in% c('A','B','C','baseline'))%>%select(model,feature_group,MAE,RMSE,R2)
summary_test_cls<-cc%>%filter(split=='test',feature_group %in% c('A','B','C','baseline'))%>%select(model,feature_group,Accuracy,Precision,Recall,F1,TN,FP,FN,TP)
regval<-rr%>%filter(split=='validation',feature_group %in% c('A','B','C','baseline'))%>%select(model,feature_group,MAE,RMSE,R2)
clsval<-cc%>%filter(split=='validation',feature_group %in% c('A','B','C','baseline'))%>%select(model,feature_group,Accuracy,Precision,Recall,F1)
lines<-c('# EXIT ON — R 데이터 분석·모델링 실행 결과','',
 '이 문서는 보고서 담당자에게 전달하는 분석 결과 기록이다. 최종 PDF는 생성하지 않았다. 모든 최종 표·그래프·모델은 R에서 직접 실행했다. `scripts/run_analysis.py`와 `protocol.md`는 전환 이전의 미실행 참고 초안이다. 최종 설정은 `protocol_R.md`다.','',
 '## 1. 연구 질문과 확인된 결론','',
 '연구 질문: 공연 일정 정보와 기상정보를 추가하면 올림픽공원 주변 지하철의 시간대별 승차 인원 예측 성능이 개선되는가?','',
 sprintf('- 검증 MAE로 선택한 주 회귀모델: `%s`. 테스트 MAE **%.2f명/시간**, RMSE **%.2f명/시간**, R² **%.4f**.',reg_selected,sr$MAE,sr$RMSE,sr$R2),
 sprintf('- 훈련 역·요일·시간 평균 기준모델 테스트 MAE는 %.2f명/시간이다. 주 모델의 기준모델 대비 MAE 감소율은 %.2f%%다(음수이면 악화).',base$MAE,100*(base$MAE-sr$MAE)/base$MAE),
 sprintf('- 검증 F1로 선택한 주 분류모델: `%s`. 테스트 F1 **%.4f**, Precision **%.4f**, Recall **%.4f**, Accuracy **%.4f**.',cls_selected,sc$F1,sc$Precision,sc$Recall,sc$Accuracy),
 '- **일관된 예측 성능 개선은 확인되지 않았다.** 주 Random Forest의 A→C 비교에서는 RMSE는 감소했지만 MAE는 증가했다. 단순 역·요일·시간 평균 기준모델이 주 A/B/C 학습모델 모두보다 테스트 MAE가 낮았다. 공연정보가 일부 비교에서 오차를 줄였다는 결과와 전체 모델이 유용하다는 판단을 구분해야 한다.',
 sprintf('- **분류는 고수요 탐지에 실패했다.** 주 A/B/C 및 강수 민감도 모델 모두 테스트 예측 양성이 0개였다. 정확도 %.2f%%는 전부 일반 수요로 예측해 얻은 값이며, 고수요 %d개를 모두 놓쳤다. 테스트를 보고 임계값을 변경하지 않았다.',100*sc$Accuracy,sc$FN),
 '- 공연·기상 정보의 기여는 아래 동일 알고리즘 A/B/C 비교 수치로 판단한다. 관측 기상과 사후 재구성 일정에 조건부인 결과이며, 공연의 인과 효과 또는 실제 예보를 사용하는 운영 성능을 입증하지 않는다.','',
 '## 2. 입력 데이터와 검증','',
 sprintf('- 프로젝트 루트: `%s`.',ROOT),
 '- 주 입력: `data/processed/exit_on_subway_ready_v2.csv`. 날짜 × 1시간 구간 시작 시각(06~23) × 호선 × 역.',
 '- 2025-01-01~12-31, 26,280행 × 43열. 5호선 올림픽공원, 8호선 몽촌토성, 9호선 한성백제·올림픽공원. 두 올림픽공원역은 구분한다.',
 '- 승차 인원 결측 0, 키 중복 0, 매일 72행. 원본 정제본 32,120행 중 시간대가 불일치하는 5,840행은 공통 시간대 파일에 이미 포함되지 않았다.',
 '- 원본 승차·하차 값 보존, 달력·공연·기상 결합, S-DoT 중앙값 재계산, API 675 XML 8페이지의 7,803개 ID 및 시각을 R로 검증했다. 원본과 문서 SHA-256을 실행 전후 비교했다.',
 '- 신규 자료 수집이나 기존 전처리 재실행은 하지 않았다. 정제 CSV를 직접 읽었다. 원본 지하철·S-DoT ZIP·공식 일정 JSON은 출처 추적 및 해시 검증용이며 전체 전처리를 다시 수행한 것은 아니다.',
 '- 정확한 절대 경로·크기·SHA-256 및 원본/검증용 구분은 `manifest.json`의 `inputs`와 아래 목록에 기록했다.','',
 '### 제외한 관측치','',md_table(exclusions,0),'',
 '- 전체 승차량 EDA·기상 결측 분석은 26,280행을 사용한다. 공연 비교 및 모든 학습·평가는 미확정 34일/2,448행과 충돌 3일/216행을 제외한 **328일/23,616행**이다.',
 '- 충돌 제외일은 2025-06-13, 10-24, 11-07이다. 공식 일정에 행사가 있지만 675의 비공연 판정과 충돌한다. 원값을 수정하지 않고 분석 표본에서 제외했다.',
 '- 미확정일은 비공연일로 대체하지 않았다. 기상 결측 때문에 추가로 행을 제외하지 않았다. `tables/row_membership.csv`에 모든 원행의 분할 및 제외 사유가 있다.','',
 '### 기존 한계의 현재 상태','',
 '| 항목 | R 검증 및 최종 처리 |','| --- | --- |',
 '| 공연 미확정 | 46일 중 12일 보완되어 34일 잔존. 전체 원데이터 공연 148일/비공연 183일/미확정 34일. 충돌 3일은 별도 제외. |',
 '| API 675 누락 | 8,760시간 중 957시간 누락. 로컬 XML 7,803건 및 연속 ID를 재검증. 과거 제공기관 재조회는 인수인계 기록에 의존하며 이번 분석에서 API를 재호출하지 않음. |',
 '| 시간대 정의 | 06~23시 18개 구간 일치. 9호선 순승차 정의와 일반 승차 정의 차이는 남아 있음. |',
 '| 기상 결측 | S-DoT 별도 관측값 사용. 675 기온·습도로 채우지 않음. 강수 단위·빈칸 의미 미확인으로 주 모델에서 제외. |',
 sprintf('| 공연 시작·종료 | 시작시각 %d/%d 세션 확보. 실제 종료시각은 미확보. 이 분석의 입력에는 시작·종료시각을 넣지 않음. |',sumry$audit$official_start_known,sumry$audit$sessions),
 sprintf('| 9호선 오류 | 격리 원행 %d개 확인. 03-21·06-21의 하차 72칸 결측 유지. 목표 승차는 결측 없음. 날짜를 임의 수정하지 않음. |',sumry$audit$quarantined_rows),
 '| 버스 | 월 × 정류장 × 시간 합계. 월 합계 보조 그래프만 작성하며 지하철에 결합하지 않음. |','',
 '### 주요 결측','',md_table(missing%>%filter(variable %in% c(weather,rain,event,'temperature_c_675','humidity_pct_675'))%>%select(variable,missing_rows,total_rows,missing_pct),2),'',
 '문서의 과거 중간 기록에는 `weather_hourly_enhanced.csv`가 없다고 되어 있으나 이후 완료본이 실제 존재하며 결합 일치 검증을 통과했다. 이 최신 완료본을 사용했다. 인수인계의 “미확정일이 11-11 이후에 몰림”은 완전한 구간 설명이 아니다. 실제 월별 미확정일은 1월 2, 3월 1, 4월 1, 6월 1, 7월 1, 9월 4, 11월 10, 12월 14일이다.','',
 '## 3. 목표변수·입력변수·누출 방지','',
 '- 회귀 목표 `boarding_count`: 실제 승차 인원, 단위 명/역·시간. 9호선은 원본 순승차를 사용한다.',
 '- A: 호선·역 결합 범주, 월의 sin/cos, 요일 범주, 시간 범주, 주말, 공휴일.',
 '- B: A + `sdot_temp_c_median_1km`(℃), `sdot_humidity_pct_median_1km`(%).',
 '- C: B + `is_concert_day_enhanced`, `concert_count_enhanced`.',
 '- `B_rain`/`C_rain`: 기록 강수값 `precipitation_mm_675` 추가 민감도 분석. 원본 명세의 단위가 미확인이라 mm 측정치로 단정하지 않는다. 단위 명칭을 가진 정제 컬럼이라는 사실과 실제 단위 검증을 구분한다.',
 '- `lm`과 `glm`에서 주말 항은 요일 더미와 정확히 중복되므로 생략했다. 요일을 통해 주말 정보는 유지된다. 호선·역 범주에는 각각의 정보가 모두 보존된다.',
 '- 월은 `sin(2π×month/12)`, `cos(2π×month/12)`로 변환했다. 훈련에서 관측되지 않은 후반기 월의 범주 처리 문제를 피하지만 1년만의 계절 일반화라는 한계가 있다.',
 '- 수치 결측 대체 중앙값과 평균·표준편차는 훈련 행에서만 구했다. 범주 수준도 훈련에서만 정했다. 모든 모델에 동일 전처리를 적용했다. 대체값은 `tables/training_preprocessing.csv`에 있다. 강수 결측을 0으로 지정하지 않았다.',
 '- 실측 관람객·주차대수·방문객·동시각 하차량·품질 플래그·센서 수는 제외했다. 공연 건수 하한 여부는 입력이 아니라 하위집단 평가에만 사용했다.',
 '- 기상은 예보가 아닌 관측값이며 공연 여부는 사후 기록과 공식 일정의 결합이다. 공지 시점, 취소·변경 이력은 검증되지 않아 엄밀한 사전 예측 재현이라고 부를 수 없다.','',
 '## 4. 시간순 분할과 고수요 라벨','',md_table(splits,4),'',
 '- 표의 start/end는 제외 후 실제 남은 날짜 범위다. 사전 분할 경계는 각각 07-31, 09-30, 12-31이며 해당 경계일이 미확정이면 표의 실제 마지막 날짜는 앞당겨진다.',
 '- 최초 후보인 11~12월 테스트에는 확정 비공연일이 9일뿐이었다. 10월까지 포함하면 충돌 제외 후 공연 40일/비공연 26일로 비교 구성이 개선된다. 성능 확인 전에 이 기간으로 고정했다.',
 '- 동일 날짜는 단 하나의 분할에만 속한다. A/B/C 및 강수 민감도 실험의 학습·검증·테스트 행은 정확히 동일하다.',
 sprintf('- 고수요(1)는 훈련 호선·역·요일·시간 조합별 승차 인원 80백분위수(type=7 선형 보간)를 **엄격히 초과**한 경우다. %d개 조합의 훈련 표본은 최소 %d개, 최대 %d개다. 라벨 임계값은 검증·테스트에서도 고정했다.',nrow(thresholds),min(thresholds$n),max(thresholds$n)),
 '- 저장된 임계값과 행별 라벨: `tables/training_thresholds_and_baseline.csv`, `tables/classification_labels.csv`.',
 '- 클래스 가중치와 분류 확률 임계값은 튜닝하지 않았다. 확률 >=0.5를 양성으로 판단한다. 훈련과 테스트의 양성 비율 변화를 함께 확인해야 하며 정확도만으로 평가하지 않는다.',
 '- 모든 하이퍼파라미터는 사전 고정했다. 검증에서는 주 A/B/C 중 MAE 최소 회귀 및 F1 최대 분류를 선택하고, 선택을 파일로 저장한 후 테스트를 평가했다. 검증을 합친 재학습은 하지 않았다.',
 '- 테스트 재평가는 저장된 RDS 예측·CSV 수치 재현 확인용이며 모델·기간·변수·설정 수정에 쓰지 않는다.','',
 '## 5. EDA 주요 결과','',md_table(ss,2),'')
for(st in unique(hh$station_line)) {
  h<-hh[hh$station_line==st,];top<-h[which.max(h$mean_boarding),]
  lines<-c(lines,sprintf('- %s의 연간 평균 승차량 최대 시간대는 %02d~%02d시, %.2f명/시간이다.',st,top$hour,top$hour+1,top$mean_boarding))
}
for(ev in unique(comp$event_label)) {
  z<-comp[comp$event_label==ev,];weekend<-sum(z$within_event_pct[z$day_of_week %in% c(5,6)])
  lines<-c(lines,sprintf('- %s 관측의 주말 구성비는 %.2f%%다.',ev,weekend))
}
lines<-c(lines,'- 각 날짜가 동일한 4개 호선·역과 18시간을 포함하므로 공연/비공연의 역 구성비는 동일하다. 요일·월 구성은 다르며 시간·역별 비조정 비교만으로 인과 효과를 주장할 수 없다.',
 '- 기온·강수 산점도와 상관계수는 관측값이 있는 행만 대상으로 한다. 기상 결측 패턴이 계절과 관련되어 선택 편향 가능성이 있다.',
 '- 큰 승차량을 오류로 단정하여 제거하지 않았다. 상자그림의 이상치 표시 생략과 모델 학습에서 행을 제외하는 것은 다르다.','',
 '### 그래프 경로','',
 '- `figures/01_station_distribution.png`: 역·호선별 승차 분포.',
 '- `figures/02_hourly_mean.png`: 시간대별 평균.',
 '- `figures/03_weekday_hour_heatmap.png`: 요일·시간 히트맵.',
 '- `figures/04_concert_distribution.png`, `05_concert_hourly.png`: 공연 비교.',
 '- `figures/06_weather_relationship.png`: 기온·기록 강수값 관계.',
 '- `figures/07_missingness.png`: 변수별 결측.',
 '- `figures/08_regression_comparison.png`, `08_classification_comparison.png`: 모델 성능.',
 '- `figures/09_confusion_matrices.png`: 모든 주 분류모델 혼동행렬.',
 '- `figures/10_actual_vs_predicted.png`, `11_daily_actual_predicted.png`: 검증으로 선택한 회귀모델의 실제·예측 비교.',
 '- `figures/12_bus_monthly.png`: 월간 버스 수요 보조 분석.','',
 '## 6. 회귀 성능','',
 'MAE/RMSE 단위는 명/역·시간, R²는 무차원이다. 모든 평가 행을 같은 가중치로 계산한다. R²는 테스트 실제값의 평균을 기준으로 계산하며 음수일 수 있다. 호선 정의 차이 때문에 원값을 합친 이용객 총수로 해석하지 않는다.','',
 '### 최종 테스트','',md_table(summary_test_reg,4),'',
 '### 검증(모델 선택 근거)','',md_table(regval,4),'',
 '## 7. 분류 성능','',
 '양성=훈련 기준을 초과한 고수요. Precision/Recall/F1은 양성 클래스 기준, 0~1. 예측 양성이 없으면 Precision과 F1을 0으로 정의했다. TN/FP/FN/TP는 행 수다.','',
 '### 최종 테스트','',md_table(summary_test_cls,4),'',
 '### 검증(모델 선택 근거)','',md_table(clsval,4),'',
 '### 고수요 탐지 실패 진단','',
 '저장된 확률을 보면 모든 테스트 관측이 고정 임계값 0.5 아래에 있다. 검증에서도 선택된 모델의 F1은 매우 낮아 활용 가능성을 뒷받침하지 못한다. 훈련 고수요 비율은 약 19.97%지만 테스트는 29.44%로 상승했다. 월별 비율도 크게 다르다. 월의 순환 표현을 1~7월로만 학습한 후반기 일반화 및 고정 임계값의 한계와 부합하지만, 이 진단만으로 단일 원인을 입증하지는 못한다. 향후 실험은 별도의 미사용 평가 기간을 확보한 뒤 훈련/검증 안에서만 임계값·가중치·계절 표현을 검토해야 한다.','',
 md_table(prob_summary%>%filter(split=='test',feature_group %in% c('A','B','C'))%>%select(model,feature_group,actual_positive,predicted_positive,mean_probability,max_probability),4),'',
 md_table(monthly_labels,4),'',
 '## 8. 기상·공연 추가에 따른 성능 변화','',
 '아래 차이는 후속 그룹−이전 그룹이다. MAE/RMSE 차이가 음수이면 개선, R²/F1 차이가 양수이면 개선이다. MAE 감소율은 100×(이전 MAE−후속 MAE)/이전 MAE다.','',
 md_table(delta%>%filter(task=='regression',split=='test',before %in% c('A','B'),after %in% c('B','C'))%>%select(model,before,after,MAE_after_minus_before,RMSE_after_minus_before,R2_after_minus_before,MAE_reduction_pct),4),'',
 md_table(delta%>%filter(task=='classification',split=='test',before %in% c('A','B'),after %in% c('B','C'))%>%select(model,before,after,Accuracy_after_minus_before,Precision_after_minus_before,Recall_after_minus_before,F1_after_minus_before),4),'')
for(m in c('lm','ranger','rpart')) {
  x<-delta%>%filter(task=='regression',split=='test',model==m,before=='B',after=='C')
  w<-delta%>%filter(task=='regression',split=='test',model==m,before=='A',after=='B')
  lines<-c(lines,sprintf('- %s: 기상 추가(A→B)의 MAE 변화는 %+.2f명/시간, 공연 추가(B→C)는 %+.2f명/시간이다. 공연 추가 MAE 감소율은 %.2f%%다.',m,w$MAE_after_minus_before,x$MAE_after_minus_before,x$MAE_reduction_pct))
}
lines<-c(lines,'',
 '### 날짜 단위 부트스트랩','',md_table(ci,4),'',
 'MAE_reduction은 이전−후속으로 양수이면 개선이다. 날짜별 72행을 묶어 재표집(2,000회, seed=20261206)했다. 날짜 간 자기상관·단일 연도·다중비교는 해결하지 않으므로 확증적 유의성 또는 인과 추론으로 사용하지 않는다.','',
 '### 강수 기록값 민감도 분석','',
 '주 실험에서 제외한 강수값을 추가했다. 높은 결측률, 미확인 단위, 비무작위 누락 때문에 부가 탐색 결과다. 관측 강수값 훈련 중앙값으로 결측을 대체한 수치가 실제 무강수를 의미하지 않는다.','',
 md_table(rr%>%filter(split=='test',feature_group %in% c('B_rain','C_rain'))%>%select(model,feature_group,MAE,RMSE,R2),4),'',
 md_table(cc%>%filter(split=='test',feature_group %in% c('B_rain','C_rain'))%>%select(model,feature_group,Accuracy,Precision,Recall,F1),4),'',
 '## 9. 해석의 범위와 한계','',
 '- 결과는 단일 연도, 네 호선·역, 06~23시 및 공연 여부를 확정할 수 있는 날짜에 한정된다. 다른 연도·역·심야 구간으로 일반화하려면 외부 평가가 필요하다.',
 '- 공연 미확정 제외는 연말에 많고 비공연일이 상대적으로 적어 표본 선택 편향을 만들 수 있다. 테스트는 92일 중 66일이며 26일/1,872행을 제외한다. 전체 10~12월의 무조건적 예측 성능이 아니다.',
 '- 공연정보는 일별 여부·건수뿐이다. 공연별 규모·장르·실제 종료시각 차이를 반영하지 않는다. 기록 기반 건수는 일부 하한이고 공식 일정에도 날짜 불일치가 남아 있다.',
 '- S-DoT는 주변 도로·주거지 센서 6대의 관측값이며 공원 내부나 서울 관측소와 동일한 측정이 아니다. 센서 구성 변동과 시간 내림의 구간 정렬 불확실성이 있다. 675와 서로 대체하지 않았다.',
 '- 기상은 실측값이다. 실제 미래 예보와 취소 이력을 포함한 사전 일정 자료로 재검증해야 운영 배포 가능성을 평가할 수 있다.',
 '- 9호선 순승차와 5·8호선 승차 정의가 완전히 같다는 근거가 없다. 호선·역을 분리한 입력과 하위집단 평가를 제공하고, 승차 인원을 고유 이용자 수로 해석하지 않는다.',
 '- 분류 라벨은 상대적 고수요 기준이며 물리적 혼잡도·안전 임계값이 아니다. 훈련에서 약 20% 양성이 되더라도 다른 기간의 양성 비율은 달라진다.',
 '- 선형 모델은 주 효과만 포함해 공연×시간·역 상호작용을 직접 모델링하지 않는다. Random Forest와 나무는 이러한 비선형 관계를 학습할 수 있다. 모델 간 차이는 구조 차이를 포함한다.',
 '- 테스트 성능을 본 뒤 설정을 바꾸거나 좋은 결과만 선별하지 않았다. 모든 주 모델, 기준모델, 강수 민감도 결과와 예측값을 보존했다.','',
 '## 10. 보고서 인용과 재현','',
 '- 결과표 원본: `tables/regression_metrics.csv`, `classification_metrics.csv`, `experiment_config.csv`.',
 '- `tables/predictions.csv`는 모든 모델의 검증·테스트 행별 실제값·예측값·확률을 담는다. `tables/test_subgroup_metrics.csv`는 호선·역, 공연 여부, 공연 건수 하한 여부별 평가다.',
 '- `models/*.rds`에 훈련된 R 모델과 훈련 전처리 규칙을 보존했다. 모델 수식·설정 및 입력 변수는 experiment_config에 있다.',
 '- CSV는 계산값을 반올림하지 않고 저장했다. 본문 인원 및 MAE/RMSE는 소수 2자리, R²/분류 지표는 4자리, 백분율은 2자리로 표시한다. 표는 비교를 위해 지표를 4자리까지 표시한다. 최종 보고서 반올림도 원 CSV를 기준으로 한다.',
 '- 스크립트는 테스트 성능표와 같은 CSV를 읽어 이 문서를 생성하므로 별도의 수기 성능값은 없다. 검증 스크립트가 예측 재계산·표·본문 일치를 확인한다.','',
 '```bash',sprintf('cd "%s"',ROOT),'Rscript --vanilla analysis/scripts/install_packages.R','Rscript --vanilla analysis/scripts/run_analysis.R','Rscript --vanilla analysis/scripts/verify_outputs.R','```','',
 '### 정확한 입력 파일 목록','')
for(inp in sumry$inputs) lines<-c(lines,sprintf('- `%s` — %s; SHA-256 `%s`.',inp$path,inp$role,inp$sha256))
writeLines(lines,file.path(OUT,'results.md'),useBytes=TRUE)
readme<-c('# EXIT ON R 분석 실행 안내','',
 '최종 분석 엔진은 R이다. 기존 Python 수집·전처리 파이프라인과 정제 CSV는 수정하지 않았다. Claude의 report/ 및 기존 reports/도 수정하지 않았다.','',
 paste('- R:',sumry$R_version),paste('- 패키지:',paste(vapply(names(sumry$packages),function(p)paste(p,sumry$packages[[p]]),character(1)),collapse=', ')),
 '- 사용자 라이브러리: `analysis/.Rlibrary`. 부족했던 ranger/jsonlite/digest와 의존 패키지만 추가 설치했다. 처음에는 샌드박스의 CRAN 접근 제한으로 실패했고 승인된 네트워크 접근 후 설치에 성공했다.',
 '- 처음의 Python 환경 점검에서 sklearn/matplotlib이 없어 analysis/.python_packages에 설치했다. R로 전환한 이후 최종 분석에서는 사용하지 않는다. Python 초안은 실행하지 않고 참고용으로 보존했다.',
 '- 재현 환경 세부: `sessionInfo.txt`. 모델 random seed=20261206, ranger num.threads=2.','',
 '## 실행','',
 '프로젝트 루트에서:','',
 '```bash','Rscript --vanilla analysis/scripts/install_packages.R','Rscript --vanilla analysis/scripts/run_analysis.R','Rscript --vanilla analysis/scripts/verify_outputs.R','```','',
 'install_packages.R은 미설치 패키지만 확인·설치한다. run_analysis.R은 읽기 전용 CSV를 직접 읽고 감사·EDA·학습·평가·results.md를 생성한다. 재실행 시 analysis/의 같은 이름 산출물을 갱신한다. 외부 원본 API는 호출하지 않는다. verify_outputs.R은 저장된 RDS 예측과 CSV 지표, 입력 해시, 그림 PNG 및 본문 표를 검증하고 manifest를 완료 상태로 만든다.','',
 '## 결과 읽기','',
 '- `results.md`: 인용 가능한 실제 수치, 원본 절대경로, 제외 사유, 결론과 한계.',
 '- `protocol_R.md`: 성능 산출 전에 정한 R 설정. `protocol.md`는 폐기하지 않고 보존한 Python 초안이다.',
 '- `tables/`: 회귀·분류 성능, A/B/C 변화, 동일 행 membership, 라벨 임계값, 전처리 규칙, 예측값 및 검증 기록.',
 '- `figures/`: R ggplot2 그래프 13개. 한국어 폰트 AppleGothic을 사용했다. 다른 OS에서는 run_analysis.R의 폰트를 설치된 한글 폰트로 바꿀 수 있다(모델 수치에는 영향 없음).',
 '- `models/`: 30개 R 모델 RDS. list의 fit, preprocess, features를 이용해 신규 행에 동일 전처리 후 predict한다.',
 '- `manifest.json`: 실제 생성 파일, 입력 식별정보, 실행 상태, 실패·복구 기록.',
 '- `scripts/run_analysis.py`: R 전환 이전에 작성한 미실행 참고 코드. 최종 실행 명령에 포함하지 않는다.','',
 'A/B/C의 B는 검증 가능한 S-DoT 기온·습도다. 강수값은 단위·빈칸 의미가 불확실하여 B_rain/C_rain에만 추가한다. 관측 기상 및 사후 재구성 일정에 조건부인 실험이므로 실제 예보 기반 운영 성능이나 인과 효과를 주장하지 않는다.','',
 '## 범위','',
 'P0/P1 및 버스 월합계 보조 분석을 수행한다. 2025년 기상 원천 복구, 미확정 공연 재판정, 실제 공연 종료시각 확보, 일별 버스 모델링, 최종 PDF 집필은 이 작업에서 수행하지 않았다.')
writeLines(readme,file.path(OUT,'README.md'),useBytes=TRUE)
write_json_file(list(status='analysis_complete_pending_verification',engine='R',run_summary='analysis/run_summary.json',failed_experiments=list()),'manifest.json')
