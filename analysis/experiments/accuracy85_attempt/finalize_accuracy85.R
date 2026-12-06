#!/usr/bin/env Rscript
# Summarizes only outputs of the R experiments in this directory.
args<-commandArgs(FALSE);script<-sub('^--file=','',args[grepl('^--file=',args)][1])
OUT<-normalizePath(dirname(script));ROOT<-normalizePath(file.path(OUT,'../../..'))
suppressPackageStartupMessages({library(dplyr);library(ggplot2)})
readtab<-function(name)read.csv(file.path(OUT,paste0(name,'.csv')),fileEncoding='UTF-8-BOM')
tab<-function(x,name){x<-as.data.frame(x);for(k in names(x))if(is.double(x[[k]]))x[[k]]<-ifelse(is.na(x[[k]]),NA_character_,sprintf('%.17g',x[[k]]));write.csv(x,file.path(OUT,paste0(name,'.csv')),row.names=FALSE,na='NA',fileEncoding='UTF-8')}
assert<-function(ok,msg)if(!isTRUE(ok))stop(msg)
fmt<-function(x,d=3)ifelse(is.na(x),'NA',sprintf(paste0('%.',d,'f'),x))
mdtab<-function(x){x<-as.data.frame(x);paste(c(paste0('| ',paste(names(x),collapse=' | '),' |'),paste0('| ',paste(rep('---',ncol(x)),collapse=' | '),' |'),apply(x,1,function(r)paste0('| ',paste(r,collapse=' | '),' |'))),collapse='\n')}
base<-readtab('model_comparison')%>%filter(family %in% c('baseline','direct_classifier','regression_to_classification'))
feature<-readtab('feature_comparison')
tuning_path<-file.path(OUT,'limited_tuning.csv')
tuning<-if(file.exists(tuning_path)&&file.info(tuning_path)$size>5)readtab('limited_tuning') else data.frame()
all<-bind_rows(base,feature%>%filter(family=='feature_expansion')%>%select(all_of(names(base))),
               if(nrow(tuning))tuning%>%select(all_of(names(base))) else NULL)
assert(!anyDuplicated(all$model),'Duplicate model ID')
assert(all(all$n==6408)&&all(all$TP+all$FP+all$FN+all$TN==all$n),'Wrong evaluation row denominator')
assert(all(abs(all$Accuracy-(all$TP+all$TN)/all$n)<1e-12),'Accuracy inconsistency')
tab(all,'model_comparison')
if(file.exists(file.path(OUT,'weekly_predictions.csv'))){
  weekly_pred<-readtab('weekly_predictions')
  main_pred<-readtab('predictions')%>%filter(family %in% c('baseline','direct_classifier','regression_to_classification'))
  extension_pred<-readtab('extension_predictions')
  all_pred<-bind_rows(weekly_pred%>%filter(!model %in% main_pred$model),main_pred,extension_pred)
  assert(setequal(unique(all_pred$model),all$model) &&
           all(table(all_pred$model)==6408) && !anyDuplicated(paste(all_pred$model,all_pred$row_id)),
         'Prediction coverage differs from model comparison')
  for(id in unique(all_pred$model)){
    p<-all_pred[all_pred$model==id,]
    z<-p$p>=p$threshold[1];y<-p$y
    counts<-c(TP=sum(z&y==1),FP=sum(z&y==0),FN=sum(!z&y==1),TN=sum(!z&y==0))
    published<-all[all$model==id,]
    assert(all(counts==unlist(published[names(counts)])) &&
             abs(mean(z==y)-published$Accuracy)<1e-12,
           paste('Prediction-level confusion check failed:',id))
  }
  tab(all_pred,'predictions')
}
roll<-all%>%filter(family %in% c('direct_classifier','baseline'))
tab(roll,'rolling_window_comparison')
reg<-readtab('regression_to_classification')
old<-read.csv(file.path(ROOT,'analysis/experiments/missingness_sensitivity/cohort_performance.csv'))
for(algo in c('xgboost','ranger')){
  a<-all%>%filter(model==paste0('existing_',algo,'_A'))
  b<-old%>%filter(experiment==paste0(algo,'_A'),cohort=='expanded_89')
  assert(nrow(a)==1&&nrow(b)==1&&max(abs(a$Accuracy-b$Accuracy),abs(a$F1-b$F1),abs(a$ROC_AUC-b$ROC_AUC))<1e-10,
         'Saved model mismatch with prior 89-day sensitivity analysis')
}
success<-all%>%filter(Accuracy>=.85,Recall>=.70,Precision>=.80)
best_acc<-all%>%filter(family!='baseline')%>%arrange(desc(Accuracy),desc(F1))%>%slice_head(n=1)
best_f1<-all%>%filter(family!='baseline')%>%arrange(desc(F1),desc(Accuracy))%>%slice_head(n=1)
best_ap<-all%>%filter(family!='baseline')%>%arrange(desc(AveragePrecision))%>%slice_head(n=1)
view<-function(x)x%>%transmute(model,family,strategy,cadence,n,Accuracy=fmt(Accuracy),Precision=fmt(Precision),Recall=fmt(Recall),F1=fmt(F1),BalancedAccuracy=fmt(BalancedAccuracy),ROC_AUC=fmt(ROC_AUC),AveragePrecision=fmt(AveragePrecision),TP,FP,FN,TN,positive_rate=fmt(positive_rate),predicted_positive_rate=fmt(predicted_positive_rate))
regview<-reg%>%transmute(model,MAE=fmt(MAE,1),RMSE=fmt(RMSE,1),Accuracy=fmt(Accuracy),Precision=fmt(Precision),Recall=fmt(Recall),F1=fmt(F1),ROC_AUC=fmt(ROC_AUC),AveragePrecision=fmt(AveragePrecision))
viewshort<-function(x)x%>%transmute(model,Accuracy=fmt(Accuracy),Precision=fmt(Precision),Recall=fmt(Recall),F1=fmt(F1),ROC_AUC=fmt(ROC_AUC),AveragePrecision=fmt(AveragePrecision))
ranked<-all%>%filter(family!='baseline')%>%arrange(desc(F1))
status<-if(nrow(success))'달성한 후보가 있다' else '달성하지 못했다'

p<-ggplot(all%>%filter(!is.na(Precision)),aes(x=Recall,y=Precision,colour=family))+
  annotate('rect',xmin=.7,xmax=1,ymin=.8,ymax=1,fill='#b5e4be',alpha=.35)+
  geom_point(size=3,alpha=.85)+
  geom_hline(yintercept=.8,linetype='dashed',colour='grey50')+
  geom_vline(xintercept=.7,linetype='dashed',colour='grey50')+
  coord_equal(xlim=c(0,1),ylim=c(0,1))+
  scale_colour_discrete(labels=c('Baseline','Direct classifier','Added features','Regression to classification'))+
  labs(title='High-demand detection and the 85% feasibility target',
       subtitle='Green zone requires recall ≥0.70 and precision ≥0.80; no model reached 85% accuracy',
       x='Recall',y='Precision',colour='Experiment')+
  theme_minimal(base_size=12)+theme(legend.position='bottom',legend.text=element_text(size=9))+
  guides(colour=guide_legend(nrow=2,byrow=TRUE))
ggsave(file.path(OUT,'figures/precision_recall_feasibility.png'),p,width=10,height=6.5,dpi=180)
p2<-ggplot(roll%>%filter(family=='direct_classifier'),aes(x=strategy,y=F1,fill=cadence))+
  geom_col(position='dodge')+facet_wrap(~ifelse(grepl('xgboost',model),'XGBoost','Random Forest'))+
  labs(title='Rolling and expanding retraining on the same 89 days',
       subtitle='Original fixed probability thresholds; exploratory 2025 evaluation',
       x='Training strategy',y='F1',fill='Retraining cadence')+
  theme_minimal(base_size=11)+theme(axis.text.x=element_text(angle=35,hjust=1),legend.position='bottom')
ggsave(file.path(OUT,'figures/rolling_window_f1.png'),p2,width=10,height=5.5,dpi=180)

result_lines<-c('# EXIT ON 정확도 85% 구조 개선 실험','',
  paste0('**결론: 89일 전체 6,408행에서 Accuracy≥0.85, Recall≥0.70, Precision≥0.80의 동시 목표를 ',status,'.** 2025년 10~12월은 이미 반복 검토된 자료이므로 모든 새 점수는 탐색적 평가이며 미래 독립 검증이 아니다.'),'',
  '고수요 라벨은 2025년 9월 29일까지의 기존 포함 학습행에서 역·요일·시간별 승차량 80백분위수(type=7)로 계산한 기준을 89일 전체에 고정했다. 당일 승차량과 당일 다른 시간대 승차량은 설명변수에 넣지 않았다. 매주/매일 재학습 시 평가일 이전에 끝난 날짜만 학습했다. 전날 데이터가 다음 날 예측 전에 공개된다는 운영 가정은 실제 공개 시각을 확인하지 못했다.','',
  '## 기존 모델과 기준선','',mdtab(viewshort(all%>%filter(family=='baseline'))),'',
  '항상 일반 수요 모델은 양성 예측이 없어 Precision=NA, Recall=0이다. Accuracy만 높아도 성공 모델로 취급하지 않는다.','',
  '## P0: 시간창·재학습 빈도','',
  'Expanding, 56/84/120일 rolling, 최근 56일 반감기 지수 가중 expanding을 같은 89일에서 비교했다. 각 알고리즘의 기존 7월 선택 확률 기준(XGBoost 0.29, RF 0.26)을 고정했고, rolling별 라벨 기준은 재계산하지 않았다. 주간 재학습은 7일 단위로 모델을 고정하되 특징은 매일 이전 승차기록으로 갱신한다. 일간 재학습은 expanding과 rolling84를 비교했다.','',
  mdtab(viewshort(roll%>%filter(family=='direct_classifier'))),'',
  '## P1: 승차량 회귀 후 분류','',
  '같은 과거·달력 특징으로 log1p(승차량)을 회귀하고 expm1로 인원을 복원했다. 예측 인원이 기존 q80 기준을 초과하면 고수요로 분류한다. 분류용 확률 기준을 Q4 성능에 맞춰 선택하지 않았다. ROC-AUC/AP의 순위 점수는 예측 인원/q80이며 확률로 해석하지 않는다.','',
  mdtab(regview),'',
  '## P2: 과거 특징 검토','',
  '동일한 89일·동일 고정 1~9월 학습 자료에서 특징 묶음만 바꿨다. 전일의 인접 시간 승차량을 포함해 모든 추가 수요 특징은 예측일 전 자료다. 모델마다 특징 수와 결과가 feature_comparison.csv에 있다. 점수 개선이 없거나 복잡도만 증가하는 묶음은 추천 설정으로 채택하지 않는다.','',
  mdtab(viewshort(feature%>%filter(family=='feature_expansion'))),'',
  '## P4: 제한적 설정 실험','',
  if(nrow(tuning))mdtab(viewshort(tuning)) else 'P2의 사전 지정 short-lags 특징이 F1을 0.01 이상 높이고 Accuracy 감소가 0.03 이내인 알고리즘이 없어 추가 설정 실험을 실행하지 않았다.',
  '',
  'P4가 실행된 경우에도 위 설정은 이미 확인된 Q4 자료에서 제한적으로 비교한 값이다. 별도 미사용 기간이 없으므로 가장 높은 후보를 독립 최종 성능으로 선언하지 않는다.','',
  '## 전체 후보 중 관측 최고치','',mdtab(viewshort(bind_rows(best_acc,best_f1,best_ap)%>%distinct(model,.keep_all=TRUE))),'',
  '성능 원수치와 TP/FP/FN/TN, Balanced Accuracy, 양성비율, 예측 양성비율은 [model_comparison.csv](model_comparison.csv)에 있다. 각 모델은 동일한 89일 6,408행을 평가했다. B/C는 공연정보 미확정 23일과 입력 가용성이 달라 이번 A 구조 개선 전체 평가에서 제외했으며, 기존 [결측 민감도 분석](../missingness_sensitivity/missingness_impact.md)의 동일 관측치 비교를 참고한다.','',
  '## P3 범위','',
  '2024년 공식 원본 추가 확보는 이번 실행에서 생략했다. 2025년 원본과 호환성을 검증한 2024년 자료가 없으므로 추가 연도 효과를 주장하지 않는다.','',
  '![정밀도·재현율 목표 영역](figures/precision_recall_feasibility.png)','',
  '![학습 기간별 F1](figures/rolling_window_f1.png)','')
writeLines(result_lines,file.path(OUT,'results.md'),useBytes=TRUE)

feas<-c('# EXIT ON 85% 목표 달성 가능성','',
  paste0('1. **달성 여부:** ',if(nrow(success))'탐색 후보 중 동시 기준 충족이 관측됐다.' else '89일 전체에서 Accuracy 0.85, Recall 0.70, Precision 0.80 동시 기준을 충족한 후보는 0개다.'),
  paste0('2. **기간·표본·조건:** 모든 비교는 2025-10-01~2025-12-28, 89일, 6,408행, 동일한 학습 기반 q80 라벨이다. 최고 Accuracy 후보는 ',best_acc$model,' (',fmt(best_acc$Accuracy),').'),
  paste0('3. **탐지 성능:** 최고 Accuracy 후보의 Precision=',fmt(best_acc$Precision),', Recall=',fmt(best_acc$Recall),', F1=',fmt(best_acc$F1),'. 양성 0건 예측의 Accuracy는 목표 달성으로 세지 않는다.'),
  paste0('4. **기존 모델 대비:** 기존 XGBoost A Accuracy=',fmt(all$Accuracy[all$model=='existing_xgboost_A']),', F1=',fmt(all$F1[all$model=='existing_xgboost_A']),'; 기존 RF A Accuracy=',fmt(all$Accuracy[all$model=='existing_ranger_A']),', F1=',fmt(all$F1[all$model=='existing_ranger_A']),'. 전체 후보 중 최고 F1은 ',best_f1$model,'의 ',fmt(best_f1$F1),'이다. 이 최고치는 사후 관측값이다.'),
  paste0('5. **유용했던 접근:** 일간 expanding RF의 F1은 기존 RF의 ',fmt(all$F1[all$model=='existing_ranger_A']),'에서 ',fmt(all$F1[all$model=='P0_ranger_expanding_daily']),'로 상승했지만 Accuracy는 ',fmt(all$Accuracy[all$model=='P0_ranger_expanding_daily']),'였다. 회귀 후 분류의 최고 Accuracy는 ',fmt(best_acc$Accuracy),'이나 Recall은 ',fmt(best_acc$Recall),'에 그쳤다. P2 추가 특징은 목표에 가까운 동시 개선을 만들지 못했다. 2024년 자료는 사용하지 않았다.'),
  '6. **핵심 제한:** 1년의 학습 자료와 계절 변화, 제한된 과거 수요 신호에서 기존 ROC-AUC가 약 0.70이다. 높은 정확도와 높은 재현율·정밀도를 함께 얻기에는 양성·음성 구분력이 부족할 수 있다. 이는 관측 성능에 근거한 해석이며 원인 확증이나 85% 불가능성 증명은 아니다.',
  '7. **검증 성격:** 2025년 10~12월은 이미 확인된 개발·탐색 기간이다. 실험 방식이나 후보를 이 점수로 선택하면 선택 편향이 생긴다. 새 미래 자료에서 독립적으로 검증하지 않았다.',
  paste0('8. **보고서에 사용 가능한 수치:** 같은 89일의 저장 모델 XGBoost A Accuracy=',fmt(all$Accuracy[all$model=='existing_xgboost_A']),', F1=',fmt(all$F1[all$model=='existing_xgboost_A']),', ROC-AUC=',fmt(all$ROC_AUC[all$model=='existing_xgboost_A']),'; 이 실험의 모든 후보 원수치는 model_comparison.csv. 탐색적이라고 명시해야 한다.'),
  '',
  '고수요 정의나 평가 행을 바꾸지 않았고, 정확도만 높은 항상 일반 수요 예측을 성공으로 포장하지 않았다.','')
writeLines(feas,file.path(OUT,'accuracy85_feasibility.md'),useBytes=TRUE)
readme<-c('# R 실행 안내','',
  paste0('R 버전: ',R.version.string,'. 사용 패키지: dplyr, ggplot2, jsonlite, ranger, xgboost, Matrix. 설치된 패키지만 사용했으며 새 설치는 하지 않았다.'),'',
  '프로젝트 루트에서 다음 순서로 실행한다:','',
  '```bash',
  'Rscript analysis/experiments/accuracy85_attempt/run_accuracy85.R',
  'EXITON_STAGE=extensions Rscript analysis/experiments/accuracy85_attempt/run_accuracy85.R',
  'Rscript analysis/experiments/accuracy85_attempt/finalize_accuracy85.R',
  '```','',
  '첫 단계는 P0/P1, 둘째 단계는 P2 및 조건부 P4, 셋째 단계는 전체 보고서와 그래프를 생성한다. 모든 파일은 이 폴더에만 기록한다. 실행 시간이 긴 일간 Random Forest 적합이 포함된다.','',
  '고정 라벨: 2025년 9월 29일까지의 기존 포함 학습행에서 계산한 역·요일·시간별 80백분위수(type=7). 기준은 Q4 평가 도중 변경하지 않는다. 고정 직접 분류 확률 임계값: XGBoost A 0.29, RF A 0.26. 회귀는 예측 인원이 q80을 초과하는지 직접 비교한다.','',
  '학습은 평가일 이전 날짜까지 사용한다. 이전 날짜의 승차량이 다음 날 예측 전에 확인 가능하다는 운영 가정은 실제 공개 시각으로 검증되지 않았다. predictions.csv의 p는 직접 분류에서 확률, 회귀 후 분류에서 예측 인원/q80 비율이다. 기존 모델·자료·보고서·PDF를 수정하지 않는다.','')
writeLines(readme,file.path(OUT,'README.md'),useBytes=TRUE)
cat('Finalized ',nrow(all),' same-row models; success=',nrow(success),'\n')
