# Read saved CSVs only; may be sourced by run_improvement.R or run standalone.
if(!exists('OUT')){a<-commandArgs(FALSE);s<-sub('^--file=','',a[grepl('^--file=',a)][1]);OUT<-normalizePath(file.path(dirname(s),'..'));ROOT<-normalizePath(file.path(OUT,'../../..'));.libPaths(c(file.path(OUT,'.Rlibrary'),file.path(ROOT,'analysis/.Rlibrary'),.libPaths()))}
suppressPackageStartupMessages({library(dplyr);library(tidyr);library(ggplot2);library(jsonlite)})
rd<-function(n)read.csv(file.path(OUT,'tables',paste0(n,'.csv')),check.names=FALSE)
res<-rd('model_comparison');pr<-rd('predictions');splitinfo<-rd('split_summary');params<-rd('parameter_selection');ablation<-rd('feature_ablation');versions<-rd('package_versions');checksout<-rd('verification_checks')
cfgout<-rd('experiment_config');cfgout$feature_count<-lengths(strsplit(cfgout$features,';',fixed=TRUE))
cfgout$resolved_mtry<-vapply(seq_len(nrow(cfgout)),function(i){if(cfgout$algorithm[i]!='ranger')return(NA_real_);v<-fromJSON(cfgout$parameters[i]);if(v$mtry=='sqrt')floor(sqrt(cfgout$feature_count[i]))else max(1,floor(cfgout$feature_count[i]/2))},numeric(1))
cfgwrite<-cfgout;for(k in names(cfgwrite))if(is.double(cfgwrite[[k]]))cfgwrite[[k]]<-ifelse(is.na(cfgwrite[[k]]),NA_character_,sprintf('%.17g',cfgwrite[[k]]))
write.csv(cfgwrite,file.path(OUT,'tables/experiment_config.csv'),row.names=FALSE,na='NA')
persist17<-function(d,name){for(k in names(d))if(is.double(d[[k]]))d[[k]]<-ifelse(is.na(d[[k]]),NA_character_,sprintf('%.17g',d[[k]]));write.csv(d,file.path(OUT,'tables',paste0(name,'.csv')),row.names=FALSE,na='NA')}
meta<-res%>%filter(threshold_method=='fixed_0.5',!grepl('_train$',stage))%>%select(stage,experiment,eval_start,eval_end,n,positive_rate,feature_group,evaluation_status,availability)
thr<-rd('threshold_comparison')%>%select(-any_of(setdiff(names(meta),c('stage','experiment'))))%>%left_join(meta,by=c('stage','experiment'),relationship='many-to-one')
persist17(thr,'threshold_comparison')
ablation<-ablation%>%select(-any_of(c('eval_start','eval_end','evaluation_status','feature_group','reference_mtry','comparison_mtry')))%>%left_join(splitinfo%>%select(stage,eval_start,eval_end,evaluation_status=status),by='stage')%>%mutate(feature_group='B',reference_mtry=4,comparison_mtry=case_when(comparison=='rf_ablation_calendar_B'~2,comparison=='rf_ablation_reference_B'~3,TRUE~4),note=ifelse(comparison_mtry==reference_mtry,note,'same sqrt(p) rule, different numeric mtry; not a pure feature-only effect'))
persist17(ablation,'feature_ablation')
rec<-read_json(file.path(OUT,'recommended_model.json'))$selected_before_outer_evaluation
primary<-grepl('^(glm|rpart|ranger|xgboost|glmnet)_[ABC]$',res$experiment)
main<-res%>%filter(primary,stage %in% c('august','september','q4'),threshold_method=='july_constrained_F1')
q4<-filter(main,stage=='q4');recrows<-filter(main,experiment==rec)
best<-q4%>%arrange(desc(F1),desc(AveragePrecision))%>%slice_head(n=1)
familylabs<-c(glm='Logistic',rpart='Decision tree',ranger='Random forest',xgboost='XGBoost',glmnet='Regularized logistic',baseline='Baseline')
cols<-c(glm='#805AD5',rpart='#C05621',ranger='#2F855A',xgboost='#2B6CB0',glmnet='#B7791F')
theme_set(theme_minimal(base_size=11,base_family='AppleGothic')+theme(legend.position='bottom',panel.grid.minor=element_blank(),plot.title=element_text(face='bold',size=15),plot.subtitle=element_text(size=10),plot.caption=element_text(hjust=0,size=9),plot.margin=margin(12,16,12,12)))
saveplot<-function(g,name,w=12,h=7)ggsave(file.path(OUT,'figures',paste0(name,'.png')),g,width=w,height=h,dpi=160,bg='white')
stage_labs<-c(august='8월',september='9월',q4='10~12월')
z<-main%>%filter(feature_group=='B')%>%mutate(period=factor(stage,levels=names(stage_labs),labels=stage_labs))%>%pivot_longer(c(F1,ROC_AUC,AveragePrecision),names_to='metric',values_to='value')
saveplot(ggplot(z,aes(period,value,color=algorithm,group=algorithm))+geom_line(linewidth=.8)+geom_point(size=2)+facet_wrap(~metric,nrow=1)+scale_color_manual(values=cols,labels=familylabs,name='알고리즘')+coord_cartesian(ylim=c(0,1))+labs(title='기간별 분류 성능: B (과거 수요 + 전일 기상)',subtitle='동일 평가 행 · 6월 후보 선택 / 7월 확률 기준 고정 · 모두 개발·탐색 평가',x='평가 기간 (2025년)',y='지표 (0~1)',caption='각 기간 직전까지 재학습하며 고수요 80백분위수도 다시 산정. 독립 검증 결과가 아님.'),'01_temporal_comparison',14,6)
z<-q4%>%pivot_longer(c(Precision,Recall,F1,ROC_AUC,AveragePrecision),names_to='metric',values_to='value')
saveplot(ggplot(z,aes(algorithm,value,fill=feature_group))+geom_col(position=position_dodge(.8),width=.7)+facet_wrap(~metric,ncol=3)+scale_fill_manual(values=c(A='#718096',B='#2B6CB0',C='#C05621'),name='변수 그룹')+scale_x_discrete(labels=familylabs)+coord_cartesian(ylim=c(0,1))+theme(axis.text.x=element_text(angle=35,hjust=1))+labs(title='알고리즘 및 A/B/C 비교',subtitle='2025년 10~12월 4,752행 · 7월에서 선택한 확률 기준 · 탐색적 재평가',x=NULL,y='지표 (0~1)',caption='A: 과거 수요 포함 / B: 전일 기상 추가 / C: 사후 재구성 공연정보 추가(조건부 실험).'),'02_abc_q4',14,9)
tc<-rd('threshold_comparison')%>%filter(experiment==rec,stage %in% c('calibrate','q4'))%>%pivot_longer(c(Precision,Recall,F1,Accuracy),names_to='metric',values_to='value')
cut<-recrows$threshold[1]
saveplot(ggplot(tc,aes(threshold,value,color=metric))+geom_line(linewidth=.8,na.rm=TRUE)+geom_vline(xintercept=cut,linetype=2,color='#222222')+facet_wrap(~stage,nrow=1,labeller=as_labeller(c(calibrate='7월: 임계값 결정',q4='10~12월: 설명용, 재선택 금지')))+scale_color_manual(values=c(Precision='#2B6CB0',Recall='#C05621',F1='#2F855A',Accuracy='#805AD5'))+labs(title=paste('고정 추천 모델의 확률 기준과 탐지 성능:',rec),subtitle=sprintf('점선: 7월에서 정한 기준 %.2f · 이후 평가에도 그대로 적용',cut),x='고수요 확률 기준',y='지표 (0~1)',caption='평가 구간 곡선은 변화 설명용이며 최적 기준을 다시 고르는 데 사용하지 않음.'),'03_threshold_tradeoff',13,6)
ids<-q4$experiment[q4$feature_group=='B'];pc<-list()
for(id in ids){v<-pr%>%filter(stage=='q4',experiment==id);g<-v%>%group_by(probability)%>%summarise(pos=sum(actual),n=n(),.groups='drop')%>%arrange(desc(probability));pc[[id]]<-data.frame(experiment=id,algorithm=sub('_B$','',id),recall=cumsum(g$pos)/sum(v$actual),precision=cumsum(g$pos)/cumsum(g$n))}
saveplot(ggplot(bind_rows(pc),aes(recall,precision,color=algorithm))+geom_step(linewidth=.7)+geom_hline(yintercept=q4$positive_rate[1],linetype=2)+scale_color_manual(values=cols,labels=familylabs,name='알고리즘')+coord_cartesian(xlim=c(0,1),ylim=c(0,1))+labs(title='B 모델의 Precision–Recall 곡선',subtitle=sprintf('2025년 10~12월 · n=%s · 실제 양성 %.2f%% · 탐색적 재평가',format(q4$n[1],big.mark=','),100*q4$positive_rate[1]),x='Recall',y='Precision',caption='점선: 무조건 양성 모델의 Precision. Average Precision은 계단식 적분으로 계산.'),'04_pr_curves',10,7)
cb<-rd('calibration_bins')%>%filter(stage=='q4',experiment %in% ids)%>%mutate(algorithm=sub('_B$','',experiment))
saveplot(ggplot(cb,aes(mean_probability,observed_rate,color=algorithm))+geom_abline(slope=1,intercept=0,linetype=2,color='grey50')+geom_line()+geom_point(aes(size=n),alpha=.8)+scale_color_manual(values=cols,labels=familylabs,name='알고리즘')+scale_size_continuous(breaks=c(500,1500,2500),range=c(1,6))+guides(color=guide_legend(order=1,nrow=2,byrow=TRUE),size=guide_legend(order=2,nrow=1))+theme(legend.box='vertical')+coord_cartesian(xlim=c(0,1),ylim=c(0,1))+labs(title='확률 보정 상태: B 모델',subtitle='2025년 10~12월 탐색 평가 · 고정 0.1 폭 확률 구간 · 별도 보정 모델 미적용',x='평균 예측 확률',y='실제 고수요 비율',size='구간 표본 수',caption='대각선에 가까울수록 빈도와 일치. 가중치 모델의 출력은 실제 발생확률로 보장되지 않음.'),'05_calibration',11,8)
cm<-recrows%>%select(stage,TP,FP,FN,TN)%>%pivot_longer(c(TP,FP,FN,TN),names_to='cell',values_to='count')%>%mutate(actual=ifelse(cell %in% c('TP','FN'),'고수요(1)','일반(0)'),pred=ifelse(cell %in% c('TP','FP'),'고수요(1)','일반(0)'),period=factor(stage,levels=names(stage_labs),labels=stage_labs))
cm$pred<-factor(cm$pred,levels=c('일반(0)','고수요(1)'))
saveplot(ggplot(cm,aes(pred,actual,fill=count))+geom_tile()+geom_text(aes(label=paste0(cell,'\n',count)),size=4)+facet_wrap(~period,nrow=1)+scale_fill_gradient(low='#F7FAFC',high='#63B3ED',name='관측 수',breaks=c(0,1000,2000),guide=guide_colorbar(barwidth=grid::unit(7,'cm'),barheight=grid::unit(.35,'cm')))+labs(title=paste('평가 이전에 선택한 모델:',rec),subtitle=sprintf('7월 확률 기준 %.2f 유지 · 각 기간 직전까지 재학습 · 개발·탐색 평가',cut),x='예측',y='실제'),'06_confusion_recommended',13,5)
z<-res%>%filter(stage=='q4',grepl('rf_ablation',experiment),threshold_method=='fixed_0.5')%>%pivot_longer(c(F1,ROC_AUC,AveragePrecision),names_to='metric',values_to='value')
saveplot(ggplot(z,aes(reorder(experiment,value),value,fill=metric))+geom_col()+coord_flip()+facet_wrap(~metric,nrow=1)+scale_fill_manual(values=c(F1='#2F855A',ROC_AUC='#2B6CB0',AveragePrecision='#C05621'),guide='none')+labs(title='Random Forest 특징·가중치 비교',subtitle='같은 평가 행, 고정 기준 0.5 · 2025년 10~12월 탐색적 재평가',x=NULL,y='지표',caption='full을 기준으로 한 번에 한 요소 변경. reference는 과거 진단의 두 lag 비율+당일기상 recipe로 여러 요소가 달라 단일 특징 효과가 아님.'),'07_ablation',15,6)

fmt<-function(x)ifelse(is.na(x),'NA',sprintf('%.4f',x))
mdtable<-function(x){x<-as.data.frame(x);for(n in names(x))if(is.numeric(x[[n]]))x[[n]]<-fmt(x[[n]]);x[]<-lapply(x,function(v)gsub('|','/',as.character(v),fixed=TRUE));c(paste0('| ',paste(names(x),collapse=' | '),' |'),paste0('| ',paste(rep('---',ncol(x)),collapse=' | '),' |'),apply(x,1,function(v)paste0('| ',paste(v,collapse=' | '),' |')))}
metriccols<-c('Accuracy','BalancedAccuracy','Precision','Recall','F1','ROC_AUC','AveragePrecision')
qt<-q4%>%select(experiment,threshold,all_of(metriccols))
refs<-res%>%filter(stage=='q4',experiment %in% c('always_zero','always_one','rf_legacy_B','rf_ablation_reference_B','rf_ablation_full_B',rec),threshold_method=='july_constrained_F1'|algorithm=='baseline')%>%select(experiment,threshold,all_of(metriccols))
recommended_text<-sprintf('사전 추천 %s의 10~12월 결과: n=%d, 양성비율=%.4f, threshold=%.2f, Accuracy=%.4f, Precision=%.4f, Recall=%.4f, F1=%.4f, ROC-AUC=%.4f, AP=%.4f.',rec,q4$n[1],q4$positive_rate[1],filter(q4,experiment==rec)$threshold,filter(q4,experiment==rec)$Accuracy,filter(q4,experiment==rec)$Precision,filter(q4,experiment==rec)$Recall,filter(q4,experiment==rec)$F1,filter(q4,experiment==rec)$ROC_AUC,filter(q4,experiment==rec)$AveragePrecision)
best_text<-sprintf('평가 후 관측된 10~12월 최고 F1 후보는 %s: Accuracy=%.4f, Precision=%.4f, Recall=%.4f, F1=%.4f, ROC-AUC=%.4f, AP=%.4f. 이는 탐색적 최고점이며 독립적으로 선택·확증된 최종 우승 모델이 아니다.',best$experiment,best$Accuracy,best$Precision,best$Recall,best$F1,best$ROC_AUC,best$AveragePrecision)
goal<-q4%>%filter(Accuracy>=.85)
warningsout<-rd('model_warnings');trees<-rd('tree_structure');co<-rd('coefficients')
stability<-co%>%filter(stage %in% c('calibrate','august','september','q4'))%>%group_by(experiment)%>%summarise(max_abs_coefficient=max(abs(coefficient)),max_standard_error=if(all(is.na(standard_error)))NA_real_ else max(standard_error,na.rm=TRUE),.groups='drop')
write.csv(stability,file.path(OUT,'tables/coefficient_stability.csv'),row.names=FALSE,na='NA')
probsummary<-pr%>%group_by(stage,experiment)%>%summarise(n=n(),positive_rate=mean(actual),min_probability=min(probability),q05=quantile(probability,.05),median_probability=median(probability),mean_probability=mean(probability),q95=quantile(probability,.95),max_probability=max(probability),predicted_positive_at_half=sum(probability>=.5),.groups='drop')
write.csv(probsummary,file.path(OUT,'tables/probability_summary.csv'),row.names=FALSE)
weightcompare<-res%>%filter(stage=='q4',experiment %in% c('rf_ablation_full_B','rf_ablation_weight3_B'),threshold_method=='fixed_0.5')%>%select(experiment,Accuracy,Precision,Recall,F1,AveragePrecision,Brier)%>%left_join(probsummary%>%filter(stage=='q4')%>%select(experiment,mean_probability,q05,q95),by='experiment')
write.csv(weightcompare,file.path(OUT,'tables/weight_comparison.csv'),row.names=FALSE,na='NA')
rank<-q4%>%arrange(desc(F1))
negab<-ablation%>%filter(stage=='q4',threshold_method=='fixed_0.5',delta_AP<0)%>%select(comparison,delta_AP,delta_ROC_AUC,delta_F1)
rfA<-filter(q4,experiment=='ranger_A');xA<-filter(q4,experiment=='xgboost_A')
always1<-filter(res,stage=='q4',experiment=='always_one');always0<-filter(res,stage=='q4',experiment=='always_zero')
fitgap<-res%>%filter(stage %in% c('q4_train','q4'),experiment %in% c('ranger_A','xgboost_A'),threshold_method=='fixed_0.5')%>%select(stage,experiment,n,positive_rate,ROC_AUC,AveragePrecision,Brier)
lines<-c('# EXIT ON 고수요 분류 개선 실험 결과','',
'## 결론',recommended_text,'',best_text,'',
sprintf('주요 A/B/C 10~12월 후보 중 Accuracy≥85%%: %d개. 정확도만으로 성공을 판단하지 않으며 Recall·Precision·항상0/항상1 기준을 함께 확인한다.',nrow(goal)),
'모든 이후 평가 기간은 이전에 확인한 2025년 자료다. 이 결과는 개발·탐색 실험이며 새로운 독립 일반화 성능이 아니다. 과거 승차량과 전일 기상이 예측 시점에 확보된다고 가정한 일별 갱신 후향 실험이다. C는 공연정보 가용성까지 조건부다.','',
sprintf('추천 XGBoost A의 F1 %.4f는 무조건 양성 F1 %.4f보다 %.4f 높지만 차이가 작다. Accuracy %.4f는 무조건 음성 %.4f보다 낮다. 탐지와 순위 구분에는 개선이 있으나 높은 운영 품질을 달성했다고 볼 수 없다.',xA$F1,always1$F1,xA$F1-always1$F1,xA$Accuracy,always0$Accuracy),'',
'## 1. 개선 대상으로 삼은 실패 원인',
'기존 RF B의 고수요 순위 구분 부족, 월 sin/cos의 미관측 계절 외삽, rpart의 상수 나무, 고정 0.5에서 발생한 탐지 실패를 개선 대상으로 삼았다. 과거 진단의 AUC 0.702/F1 0.422는 당시 검증에서 임계값을 최적화한 결과로 신규 독립 성능이 아니다. historical_reference.csv에 기존 수치를 별도 보존했다.','',
'## 2. 예측 과제·특징·가용성',
'각 학습 구간에서 역·요일·시간별 80백분위수(type=7)를 계산하고 이를 초과하면 1이다. 실제 시설 혼잡이 아니라 평소 대비 이례적인 승차 수요다. 같은 날짜는 항상 한 집합에만 포함한다. 모델은 각 평가 구간 직전까지 학습하고 구간 중 파라미터는 고정하되 과거 관측 특징은 매일 갱신한다.',
'A는 달력·역·시간에 전일/7일 전 같은 시간 승차량, 이전 7/28일 평균·표준편차, 전일/전주를 학습 고수요 기준으로 나눈 비율, (전일−전주)/max(전주,1)을 추가했다. 양수 특징은 log1p, 변화율은 signed-log1p로 변환한다. 정확한 달력 날짜로 조인하며 7/28일 전체가 없으면 결측으로 두고 학습 중앙값으로만 대체한다. 제외된 공연 날짜의 과거 승차 관측은 유효한 과거값이므로 사용한다.',
'기본 B는 전일 같은 시간 S-DoT 기온·습도이며 기상 예보가 아니다. 당일 실측 기상은 observed/legacy/reference 별도 실험에만 사용한다. C는 B+기존 재구성 공연 여부·건수다. API 675 사후 공연명과 사전 공지 일정을 동일시하지 않으며 당시 공개·취소·변경 이력은 확인되지 않았다. 실제 관객수, 당일 승차/하차, 품질 플래그는 입력하지 않았다.',
'기존 A는 과거 수요가 없고 월 sin/cos가 있었다. 기존 B는 당일 실측 기상을 썼다. 이번 A/B/C와 다르므로 이름만 보고 과거 점수와 직접 차감하면 안 된다. 전일 자료의 실제 공개 속도는 검증되지 않았으므로 운영 가능한 서비스 성능으로 주장하지 않는다.','',
'## 3. 공통 기간과 내부 선택',mdtable(splitinfo%>%select(stage,train_start,train_end,train_n,eval_start,eval_end,eval_n,eval_days,positive_rate,label_min_n)),
'숫자 단위: train_n/eval_n은 행, eval_days는 일, positive_rate는 0~1 비율. 34일 공연 미확정+3일 충돌 제외는 모든 모델에서 동일하다. 신규 특징 때문에 추가로 제외한 평가 행은 0개다. 각 폴드의 라벨 기준·결측 대체·표준화·인코딩은 그 학습 자료만으로 계산했다.',
'6월 후반 AP 최대(동률 Brier 최소)로 B에서 알고리즘별 후보를 선택하고 같은 설정을 A/B/C에 적용했다. 7월에서만 확률 기준을 선택했다. 8월/9월/10~12월의 기준은 다시 최적화하지 않았다. 각 폴드의 라벨 기준은 재학습되므로 1~7월 기준으로 고정한 기존 테스트 라벨과 9월/Q4 라벨이 다를 수 있다. 이 차이는 알고리즘 효과가 아니다.','',
'## 4. 알고리즘과 선택된 설정',
sprintf('아래는 내부 후보 선택용 B 그룹, %s~%s, n=%d, 양성비율 %.4f의 결과다. 1~6월 15일 학습이며 AP로 후보를 선택했다. 기준 0.5를 기록했지만 AP/AUC는 임계값과 무관하다. 독립 검증이 아니다.',params$eval_start[1],params$eval_end[1],params$n[1],params$positive_rate[1]),
mdtable(params%>%select(experiment,algorithm,AveragePrecision,ROC_AUC,Brier)),
'정확한 후보 조합은 candidate_grid.json, 실제 실행 설정은 tables/experiment_config.csv에 있다. XGBoost는 약한 나무를 순차 결합해 상호작용을 학습하기 위해 도입했다. binary:logistic/hist, 고정 반복 횟수 3개 조합을 내부 기간에서만 비교했다. 조기 종료를 평가 구간에 적용하지 않았다. Elastic Net은 상관된 lag/이동 통계의 계수 안정화를 위해 alpha×lambda 6개 조합을 내부 시간 구간에서 비교했다. 랜덤 CV는 사용하지 않았다. GAM은 선택 사항으로 생략했다.',
'glmnet에서 선택된 enet_0_0.01은 alpha=0, lambda=0.01인 Ridge Logistic이다. Elastic Net 계열 후보 비교에서 L2 끝점이 선택된 것이며 L1/L2 혼합 모델이 우승했다고 표현하지 않는다.',
'ranger는 지원되는 class.weights=c(1,3)를 비교하며 이는 분할 비용 가중치다. rpart는 실제 양성→음성 오분류 비용을 3으로 주는 loss 행렬을 비교했다. 단순히 확률에 배수를 곱하지 않았다. 가중치 모델의 확률이 보정되었다고 가정하지 않는다.','',
'## 5. 기존 기법·기준모델과 비교',
sprintf('아래는 모두 2025-10-01~12-31의 포함된 %d행, %d일, 양성비율 %.4f, 1~9월 학습 기준 라벨이다. 모든 값은 탐색적 재평가다. always 모델 외 threshold는 7월 선택값이다.',q4$n[1],q4$days[1],q4$positive_rate[1]),
mdtable(refs),
'rf_legacy_B는 과거 RF B의 변수와 설정을 이번 폴드에 재학습한 비교 recipe다. 과거 저장 모델의 새로운 독립 성능이 아니다. rf_ablation_reference_B는 기존 유망 두 lag 비율+당일 실측 기상 recipe다. rf_ablation_full_B는 확장 과거 특징+전일 기상이며 고정 RF 설정이다. 당일 기상 recipe는 사전 예측 가용성 조건이 다르다.','',
'## 6. Track A/B 및 A/B/C 비교',
'아래 각 행의 기간·표본·양성비율은 직전 표와 같다. 모두 7월 기준을 고정한 Q4 탐색 평가다. 그룹은 experiment 마지막 글자 A/B/C이며 A/B/C 정의와 가용성은 2절을 따른다. 모든 지표는 0~1이다.',mdtable(qt),
'같은 RF 설정·같은 행·고정 확률 기준에서 한 특징씩 바꾼 결과는 feature_ablation.csv와 07_ablation.png를 사용한다. reference는 여러 특징 구성이 달라 단일 특징 효과로 해석하지 않는다. A/B/C 비교에서도 B와 C가 항상 유리하다고 가정하지 않는다.','',
'RF ablation은 동일 sqrt(p) mtry 규칙을 적용한다. full/month/observed/weight3의 실제 mtry는 모두 4라 해당 비교는 수치 설정도 같다. calendar는 2, reference는 3이므로 full과의 차이를 과거 특징만의 순수 효과라고 단정하지 않는다. experiment_config.csv에 feature_count와 resolved_mtry를 함께 기록했다.','',
sprintf('동일 Q4 A 그룹에서 XGBoost는 RF보다 AP가 높았다(%.4f 대 %.4f). 반면 7월에 고정한 각 기준에서 F1은 RF가 높았다(%.4f 대 %.4f). 신규 알고리즘이 모든 지표에서 우세한 것은 아니다.',xA$AveragePrecision,rfA$AveragePrecision,rfA$F1,xA$F1),
'A/B/C 차이는 알고리즘별로 일관되지 않았다. 특히 선형 B/C는 Q4 순위 구분력이 남아 있어도 7월 기준에서 Recall이 낮았다. 월·기상에 따른 확률 분포 변화와 고정 기준의 이전 가능성이 후속 점검 대상이며, 본 실험에서 원인을 확증하지는 않았다.','',
'## 7. 확률 기준·보정·과적합',
'7월에서 Precision≥max(0.35,양성비율+0.05), Recall≥0.20, 예측 양성비율≤0.50인 후보 중 F1 최대 기준을 선택했다. 동률은 Precision, 큰 기준 순이다. 충족 후보가 없으면 양성비율≤0.50에서 F1 최대를 택하고 calibration_constraints_met=FALSE로 표시한다. 따라서 전부 양성으로 예측하는 후보를 F1만으로 채택하지 않는다. 0.5 점수도 model_comparison.csv에 모두 보존했다.',
sprintf('주요 A/B/C 후보 %d개 중 7월 제약을 충족한 후보는 %d개(%s)였다. 나머지는 대체 규칙으로 기준을 정했으므로 제약을 달성한 모델로 보고하면 안 된다.',nrow(q4),sum(q4$calibration_constraints_met),paste(q4$experiment[q4$calibration_constraints_met],collapse=', ')),
'양성 예측 0건이면 Precision=NA이며, 양성이 있는 데이터에서 TP=0이면 Recall/F1=0이다. AP는 동률 확률을 묶은 계단식 Average Precision이며 사다리꼴 PR 면적과 다르다. Brier/log loss/고정 10구간 ECE 및 calibration_bins.csv로 확률의 빈도 일치를 점검했다. 별도 확률 보정 모형은 훈련하지 않았다.',
'각 fit의 학습 재대입 점수도 *_train으로 저장하여 평가와의 차이를 볼 수 있다. 이는 일반화 성능이 아니다. tree_structure.csv에는 노드·잎·분기변수·양성 예측 수가 있다. 큰 나무나 높은 학습 정확도 자체를 성공으로 보지 않는다.',
'아래는 A 그룹의 1~9월 학습 재대입과 10~12월 평가 비교다. 모두 고정 기준 0.5이며 AP/AUC/Brier는 확률 지표다. RF의 큰 학습·평가 차이는 과적합을 경계할 근거다. AP는 양성 비율에도 영향을 받으므로 기간 간 차이를 전부 과적합으로 설명하지 않는다.',mdtable(fitgap),
'RF의 같은 설정·행·특징에서 클래스 가중치만 (1,1)→(1,3)으로 바꾼 Q4 고정 기준 0.5 비교는 아래와 같다. probability_summary.csv에는 모든 단계의 확률 분위수를 기록했다.',mdtable(weightcompare),
sprintf('저장된 모델 경고 %d건. 로지스틱 수렴/설계행렬 full rank를 실행 중 검사했다. 계수와 표준오차는 coefficients.csv, 최대 절댓값 요약은 coefficient_stability.csv에 있다. 입력 분산에 따른 표준화 계수라 서로 다른 폴드 계수의 단순 차이는 인과 변화가 아니다.',nrow(warningsout)),
mdtable(stability),'',
'glmnet 후보 중 선택된 Ridge의 최대 계수 절댓값이 모든 그룹에서 glm보다 작아진 것은 아니며, B/C 탐지 성능도 뚜렷하게 개선되지 않았다. 규제 도입만으로 안정성·성능 향상이 보장되지 않았다. 7월 제약을 만족한 기준도 이후 기간에서 같은 Precision/Recall/예측양성비율을 보장하지 않는다.','',
'## 8. 개선되지 않은 설정과 한계',
'다음은 고정 RF full B 대비 Q4 AP가 낮아진 설정이다. 평가 후 관측된 차이로만 해석하며 원인에 대한 확증적 주장은 하지 않는다.',if(nrow(negab))mdtable(negab)else '이번 Q4 ablation에서 AP 감소 행은 없었다.',
'확률 기준을 내리면 탐지를 늘릴 수 있지만 오경보도 늘어난다. 가중치나 복잡한 신규 알고리즘은 무조건 개선을 보장하지 않는다. 제한된 1년 자료, 학습/평가 시기의 양성비율 변화, 공연 미확정일의 선택적 제외, 미래 공개 시점 미확인 및 단일 내부 선택 기간이 남은 한계다. 독립된 다음 기간 또는 외부 자료로 설정 확정 후 확인해야 한다. 일 단위 자기상관을 고려한 통계적 유의성이나 인과 효과를 주장하지 않는다.','',
'## 9. 인용 가능한 추천 모델의 기간별 결과',
mdtable(recrows%>%select(stage,experiment,eval_start,eval_end,n,positive_rate,threshold,all_of(metriccols))),
'위 모델은 7월에서 선택하여 이후 점수를 보기 전에 고정한 추천이다. Q4 최고 F1 후보를 사후에 골라 이 추천과 혼동하지 않는다. 모든 행은 개발/탐색 성능이다.','',
'## 10. 검증·재현',
sprintf('R=%s. 실행 중 검증 %d개 모두 통과. 기존 입력·모델·표·그림·문서 SHA-256 전후 일치, 동일 평가 row_id 순서, 저장 RDS 예측 재생, 확률 범위, 별도 table() 혼동행렬 재계산, 미래 승차량 교란에 대한 과거 특징 불변성을 검사했다.',R.version.string,nrow(checksout)),
'미래 정보 누출 검사 통과는 과거 특징/학습·평가 분리의 코드 검증을 뜻한다. observed/legacy/reference의 당일 기상과 C의 재구성 일정은 사전 가용성이 충족되지 않는 후향적 조건이며 이를 숨기지 않는다.',
'```bash','cd "/Users/minseo/Desktop/mining final"','Rscript --vanilla analysis/experiments/classification_improvement/scripts/install_packages.R','Rscript --vanilla analysis/experiments/classification_improvement/scripts/run_improvement.R','Rscript --vanilla analysis/experiments/classification_improvement/scripts/verify_improvement.R','```',
'새 패키지는 이 실험 폴더의 .Rlibrary에만 설치했다. 최초 샌드박스 CRAN 접속 실패 후 승인된 네트워크 접근으로 설치했다. 기존 analysis와 data/reports/report 및 git 상태를 수정하지 않았다. 실행 시 같은 실험 폴더의 산출물만 갱신한다.','',
'독립 재생 검사에서 처음 발견된 불일치는 고수요 기준을 CSV에서 읽을 때의 소수점 반올림에 따른 나무 경계 차이였다. 검증기는 원본 학습 자료에서 기준을 다시 계산하도록 수정했다. 이어 거의 같은 나무 확률이 CSV 저장에서 동률이 되어 ROC-AUC가 미세하게 달라지는 현상을 확인했다. 숫자를 17 유효숫자로 저장하고 AP도 정확한 double 동률을 묶도록 수정한 후 동일 사전 후보군을 재실행했다. 검증 허용오차를 늘려 통과시키지 않았다. 모델 선택에 평가 점수를 추가로 사용하지 않았다.','',
'## 참고 문서',
'- [XGBoost R 공식 설명](https://xgboost.readthedocs.io/en/stable/R-package/xgboost_introduction.html)',
'- [glmnet 공식 설명](https://glmnet.stanford.edu/articles/glmnet.html)',
'- [ranger 클래스 가중치](https://imbs-hl.github.io/ranger/reference/ranger.html)',
'- [시간순 재표본화](https://rsample.tidymodels.org/articles/Common_Patterns.html)')
writeLines(lines,file.path(OUT,'results.md'),useBytes=TRUE)
write.csv(data.frame(required_text=c(recommended_text,best_text,apply(qt,1,function(r)as.character(r[['experiment']])))),file.path(OUT,'tables/report_value_checks.csv'),row.names=FALSE)
readme<-c('# 분류 개선 실험 실행 안내','',R.version.string,'',
'이 폴더만 쓰기 대상으로 사용한다. 기존 data/processed와 analysis 결과는 읽기 전용이다. 기존 Python 파이프라인은 그대로 유지한다. 보고서 PDF를 만들지 않는다.','',
'```bash','cd "/Users/minseo/Desktop/mining final"','Rscript --vanilla analysis/experiments/classification_improvement/scripts/install_packages.R','Rscript --vanilla analysis/experiments/classification_improvement/scripts/run_improvement.R','Rscript --vanilla analysis/experiments/classification_improvement/scripts/verify_improvement.R','```','',
'설치 스크립트는 필요한 패키지만 새 .Rlibrary에 설치하며 기존 analysis/.Rlibrary도 읽어 사용한다. XGBoost/glmnet 및 의존 iterators/data.table/foreach/shape가 추가되었다. 최초 실패 원인은 CRAN 접근 제한이었다. 설치된 버전:',mdtable(versions),'',
'- protocol.md: 사전 고정 설계. candidate_grid.json: 유한 후보군.',
'- run_improvement.R: 특징, 폴드 라벨, 내부 선택, 학습, 평가, 저장/검사.',
'- render_results.R: 저장 표에서 results.md, 인수인계, 그래프 생성. 단독 실행 가능.',
'- verify_improvement.R: 새 R 프로세스에서 결과와 이전 산출물 보존을 독립 확인.',
'- tables/model_comparison.csv: train/internal/outer 구분, 기간·행 수·양성비율·기준·가용성 포함.',
'- models/: 학습된 RDS; 전처리와 특징, 모델 설정 포함.',
'- manifest.json, sessionInfo.txt, execution.log: 재현·실행 증거.',
'- 01~07 PNG: ggplot2 정적 그림. AppleGothic 사용; 다른 OS는 render_results.R의 폰트 변경 필요.',
'모든 성능은 이미 확인된 자료의 개발/탐색 결과다. 운영 자료 공개 지연과 독립 미래 성능은 미검증이다. 새 실행에서 XGBoost/glmnet 설치가 불가능하면 P0 모델만 실행하고 누락 알고리즘을 manifest에 확인해야 한다.')
writeLines(readme,file.path(OUT,'README.md'),useBytes=TRUE)
handoff<-c('# Claude 인수인계: 고수요 분류 개선 실험','',recommended_text,'',best_text,'',
'이번 산출물만 참고하고 기존 실패 결과를 삭제하거나 덮어쓰지 말 것. 본 실험은 기존 진단을 바탕으로 추가한 개발 실험이다. 85%나 실운영 성능 달성을 무조건 주장하지 말 것.','',
'## 보고서 표·그림 위치',
paste0('- ',file.path(OUT,c('tables/model_comparison.csv','tables/abc_comparison.csv','tables/feature_ablation.csv','tables/threshold_comparison.csv','tables/confusion_matrices.csv','tables/experiment_config.csv','tables/split_summary.csv','tables/calibration_bins.csv','tables/coefficient_stability.csv'))),
paste0('- ',file.path(OUT,'figures',paste0(c('01_temporal_comparison','02_abc_q4','03_threshold_tradeoff','04_pr_curves','05_calibration','06_confusion_recommended','07_ablation'),'.png'))),'',
'## 인용 규칙',
'각 수치에 eval_start/end, n, positive_rate, threshold/threshold_method, feature_group와 exploratory 상태를 함께 기재한다. 수치는 반올림 전 CSV가 원본이다. results.md의 표는 CSV에서 자동 생성했다.',
'8월/9월/Q4 라벨 기준은 각 학습 기간에서 다시 계산했다. 기존 고정 1~7월 라벨 결과와 단순 전후 차감하지 말 것. 같은 폴드 내 rf_legacy_B recipe와 비교한다. historical_reference는 과거 진단으로 분리한다.',
'A는 과거 수요 포함, B는 전일 기상, C는 재구성 공연정보 조건부다. observed/reference/legacy는 당일 실측 기상을 사용하여 사전 예측으로 주장할 수 없다. C도 당시 공지 이력이 검증되지 않았다. 과거 승차량/기상의 운영 시점 공개 속도는 확인하지 못했다.',
'7월 선택 모델과 Q4에서 사후에 가장 높은 모델을 구분할 것. 0.5와 july_constrained_F1 점수를 혼합하지 말 것. Precision NA는 양성 예측 없음이며 0으로 임의 대체하지 말 것. AP는 계단식 Average Precision이다.',
'학습 점수는 *_train, 후보 선택은 tune, 확률 기준 선택은 calibrate다. 이를 독립 테스트 성능으로 사용하지 말 것. 10~12월도 탐색적 재평가다. 신규 독립 검증은 후속 미사용 기간이 필요하다.',
'report/와 기존 PDF는 수정하지 않았다. 이 인수인계 파일은 저장만 했으며 외부 메시지를 전송하지 않았다.')
writeLines(handoff,file.path(OUT,'codex_handoff.md'),useBytes=TRUE)
