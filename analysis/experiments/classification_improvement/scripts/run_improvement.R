#!/usr/bin/env Rscript
args<-commandArgs(FALSE);script<-sub('^--file=','',args[grepl('^--file=',args)][1])
OUT<-normalizePath(file.path(dirname(script),'..'));ROOT<-normalizePath(file.path(OUT,'../../..'))
.libPaths(c(file.path(OUT,'.Rlibrary'),file.path(ROOT,'analysis/.Rlibrary'),.libPaths()))
suppressPackageStartupMessages({library(dplyr);library(tidyr);library(ggplot2);library(rpart);library(ranger);library(Matrix);library(jsonlite);library(digest)})
SEED<-20261206L;set.seed(SEED);options(stringsAsFactors=FALSE)
for(x in c('tables','figures','models'))dir.create(file.path(OUT,x),showWarnings=FALSE)
tab<-function(d,n){
  # 17 significant digits preserve binary doubles across CSV round trips.
  # Otherwise almost-equal tree probabilities can become tied and alter ROC-AUC.
  d<-as.data.frame(d)
  for(k in names(d))if(is.double(d[[k]]))d[[k]]<-ifelse(is.na(d[[k]]),NA_character_,sprintf('%.17g',d[[k]]))
  write.csv(d,file.path(OUT,'tables',paste0(n,'.csv')),row.names=FALSE,na='NA',fileEncoding='UTF-8')
}
js<-function(x,n)write_json(x,file.path(OUT,n),pretty=TRUE,auto_unbox=TRUE,digits=16,na='null')
checks<-list();warnings_seen<-list();configs<-list();preds<-list();scores<-list();curves<-list();calibration<-list();nodes<-list();coefs<-list();preps<-list();labels<-list();splits<-list();choices<-list();fits_saved<-list()
check<-function(n,ok,detail=''){checks[[length(checks)+1]]<<-data.frame(check=n,passed=isTRUE(ok),detail=as.character(detail));if(!isTRUE(ok))stop(n,': ',detail)}
hashfiles<-function(fs)data.frame(path=fs,bytes=file.info(fs)$size,sha256=vapply(fs,function(f)digest(file=f,algo='sha256'),character(1)))
readonly<-c(list.files(file.path(ROOT,'data/processed'),full.names=TRUE,recursive=TRUE),list.files(file.path(ROOT,'reports'),full.names=TRUE,recursive=TRUE),list.files(file.path(ROOT,'analysis'),full.names=TRUE,recursive=TRUE,all.files=FALSE))
readonly<-readonly[!startsWith(readonly,paste0(OUT,'/'))&!file.info(readonly)$isdir]
before<-hashfiles(readonly);tab(before,'readonly_before')
started<-as.character(Sys.time());js(list(status='running',started=started,scope=OUT,seed=SEED),'manifest.json')
raw<-read.csv(file.path(ROOT,'data/processed/exit_on_subway_ready_v2.csv'),fileEncoding='UTF-8-BOM')
mem<-read.csv(file.path(ROOT,'analysis/tables/row_membership.csv'))
old_diag<-lapply(c('diagnostic_metrics','diagnostic_validation_thresholds','diagnostic_validation_predictions','diagnostic_tree_structure','diagnostic_glm_month_effect','diagnostic_stratum_positive_rates'),function(n)read.csv(file.path(ROOT,'analysis/tables',paste0(n,'.csv'))))
tab(data.frame(file=c('metrics','thresholds','predictions','trees','month','strata'),rows=vapply(old_diag,nrow,integer(1))),'prior_diagnostic_inventory')
tab(old_diag[[1]],'historical_reference')
raw<-raw%>%mutate(row_id=paste(date,hour,line,station_code,sep='|'),station_line=paste(line,station_name,sep=' | '))%>%arrange(date,hour,line,station_code)
check('raw_unique_complete',nrow(raw)==26280&&!anyDuplicated(raw$row_id)&&!anyNA(raw$boarding_count))
check('calendar_complete',all(table(raw$date)==72)&&length(unique(raw$date))==365)

# Exact calendar keys. Target day and all future values are absent from all lag windows.
past_features<-function(r){
  kk<-function(date,line,station,hour)paste(date,line,station,hour,sep='|')
  keys<-with(r,kk(date,line,station_code,hour));mat<-matrix(NA_real_,nrow(r),28)
  for(k in 1:28){dates<-as.Date(r$date)-k;ix<-match(kk(dates,r$line,r$station_code,r$hour),keys);mat[,k]<-r$boarding_count[ix];check(paste0('past_join_',k),all(as.Date(r$date[ix[!is.na(ix)]])<as.Date(r$date[!is.na(ix)])))}
  r$lag1<-mat[,1];r$lag7<-mat[,7]
  for(w in c(7,28)){
    z<-mat[,1:w,drop=FALSE];complete<-rowSums(!is.na(z))==w
    r[[paste0('mean',w)]]<-ifelse(complete,rowMeans(z),NA_real_)
    r[[paste0('sd',w)]]<-ifelse(complete,apply(z,1,sd),NA_real_)
  }
  ix<-match(kk(as.Date(r$date)-1,r$line,r$station_code,r$hour),keys)
  r$temp_lag1<-r$sdot_temp_c_median_1km[ix];r$humidity_lag1<-r$sdot_humidity_pct_median_1km[ix]
  r$source_latest_date<-as.character(as.Date(r$date)-1);r$source_earliest_date<-as.character(as.Date(r$date)-28)
  r
}
rawfeat<-past_features(raw)
# Future perturbation invariance: changing target/future demand cannot change earlier lag features.
perturbed<-raw;perturbed$boarding_count[perturbed$date>='2025-08-01']<-perturbed$boarding_count[perturbed$date>='2025-08-01']+100000
pf<-past_features(perturbed)
histcols<-c('lag1','lag7','mean7','mean28','sd7','sd28','temp_lag1','humidity_lag1')
check('future_perturbation_invariance',isTRUE(all.equal(rawfeat[rawfeat$date<='2025-08-01',histcols],pf[pf$date<='2025-08-01',histcols])))
rm(perturbed,pf)
d<-rawfeat%>%inner_join(select(mem,row_id,exclusion_reason),by='row_id')%>%filter(exclusion_reason=='included')
check('same_cohort_as_original',nrow(d)==23616&&setequal(d$row_id,mem$row_id[mem$exclusion_reason=='included']))
tab(mem%>%count(exclusion_reason,name='rows'),'exclusions')
tab(d%>%select(row_id,date,station_line,hour,all_of(histcols),source_earliest_date,source_latest_date),'past_feature_audit')
tab(data.frame(variable=histcols,missing_rows=vapply(d[histcols],function(x)sum(is.na(x)),integer(1)),treatment='fold_training_median_no_row_exclusion'),'feature_missingness')
availability<-data.frame(feature=c('calendar_station_hour','lag_boarding_rollings','lag1_SDoT_weather','same_day_SDoT_weather','enhanced_concert_flag_count','actual_audience_API675_names','current_boarding_alighting'),
  availability=c('known_in_advance','past_observed_assumed_available','past_observed_assumed_available','not_available_next_day','prior_publication_history_unverified','after_event_excluded','target_or_after_event_excluded'),
  use=c('A_B_C','A_B_C','B_C','separate_observed_sensitivity_and_legacy_references','C_conditional_retrospective','never','never'))
tab(availability,'feature_availability')

make_fold<-function(stage,end,start,stopdate){
  tr<-filter(d,date<=end);ev<-filter(d,date>=start,date<=stopdate)
  q<-tr%>%group_by(station_line,day_of_week,hour)%>%summarise(q80=quantile(boarding_count,.8,type=7),stratum_n=n(),.groups='drop')
  check(paste0(stage,'_min_label_n'),min(q$stratum_n)>=20,min(q$stratum_n))
  check(paste0(stage,'_chronology'),max(tr$date)<min(ev$date)&&!length(intersect(unique(tr$date),unique(ev$date))))
  transform<-function(x){x<-left_join(x,q,by=c('station_line','day_of_week','hour'),relationship='many-to-one')%>%mutate(y=as.integer(boarding_count>q80),
    ratio1=lag1/pmax(1,q80),ratio7=lag7/pmax(1,q80),change=(lag1-lag7)/pmax(1,lag7),month_sin=sin(2*pi*month/12),month_cos=cos(2*pi*month/12))
    for(f in c('lag1','lag7','mean7','mean28','sd7','sd28','ratio1','ratio7'))x[[paste0('log_',f)]]<-log1p(x[[f]])
    x$change_signed_log<-sign(x$change)*log1p(abs(x$change));x$ratio_weekend<-x$log_ratio7*x$is_weekend
    x}
  tr<-transform(tr);ev<-transform(ev)
  for(f in c('station_line','day_of_week','hour')){lev<-sort(unique(as.character(tr[[f]])));tr[[f]]<-factor(as.character(tr[[f]]),levels=lev);ev[[f]]<-factor(as.character(ev[[f]]),levels=lev);check(paste0(stage,'_known_levels_',f),!anyNA(ev[[f]]))}
  check(paste0(stage,'_labels_complete'),!anyNA(tr$y)&&!anyNA(ev$y))
  tab(mutate(q,stage=stage),'label_thresholds_tmp') # replaced by consolidated table below; kept inside allowed scope
  labels[[stage]]<<-bind_rows(mutate(select(tr,row_id,date,boarding_count,q80,stratum_n,y),role='train'),mutate(select(ev,row_id,date,boarding_count,q80,stratum_n,y),role='evaluation'))%>%mutate(stage=stage)
  splits[[stage]]<<-data.frame(stage=stage,train_start=min(tr$date),train_end=max(tr$date),train_n=nrow(tr),train_days=n_distinct(tr$date),eval_start=min(ev$date),eval_end=max(ev$date),eval_n=nrow(ev),eval_days=n_distinct(ev$date),positive_rate=mean(ev$y),label_min_n=min(q$stratum_n),status=if(stage=='tune')'internal_parameter_development'else if(stage=='calibrate')'internal_threshold_development'else'exploratory_previously_seen_period')
  list(train=tr,eval=ev,stage=stage)
}
folds<-list(tune=make_fold('tune','2025-06-15','2025-06-16','2025-06-30'),calibrate=make_fold('calibrate','2025-06-30','2025-07-01','2025-07-31'),
  august=make_fold('august','2025-07-31','2025-08-01','2025-08-31'),september=make_fold('september','2025-08-31','2025-09-01','2025-09-30'),q4=make_fold('q4','2025-09-30','2025-10-01','2025-12-31'))
tab(bind_rows(labels),'fold_labels');tab(bind_rows(splits),'split_summary')
oldlab<-read.csv(file.path(ROOT,'analysis/tables/classification_labels.csv'));z<-inner_join(select(folds$august$train,row_id,y,q80),oldlab,by='row_id')
check('july_training_labels_match_original',all(z$y==z$high_demand)&max(abs(z$q80-z$threshold))<1e-8)

base<-c('station_line','day_of_week','hour','is_weekend','is_holiday')
history<-c(paste0('log_',c('lag1','lag7','mean7','mean28','sd7','sd28','ratio1','ratio7')),'change_signed_log')
weather<-c('temp_lag1','humidity_lag1');observed<-c('sdot_temp_c_median_1km','sdot_humidity_pct_median_1km');event<-c('is_concert_day_enhanced','concert_count_enhanced')
feature_list<-function(group='B',variant='full',algo='ranger',interaction=FALSE){
  f<-base
  if(variant=='legacy')f<-c(f,'month_sin','month_cos',observed)else{
    if(variant=='reference')f<-c(f,'ratio1','ratio7')else if(variant!='calendar')f<-c(f,history)
    if(group %in% c('B','C'))f<-c(f,if(variant %in% c('observed','reference'))observed else weather)
    if(group=='C')f<-c(f,event)
    if(variant=='month')f<-c(f,'month_sin','month_cos')
  }
  if(algo %in% c('glm','glmnet'))f<-setdiff(f,'is_weekend')
  if(interaction)f<-c(f,'ratio_weekend')
  check('forbidden_predictors_absent',!any(f %in% c('boarding_count','alighting_count','y','obs_concert_audience_at_hour_675','obs_concert_names_at_hour_675')))
  unique(f)
}
prep_fit<-function(tr,f){
  n<-f[vapply(tr[f],is.numeric,logical(1))]
  data.frame(variable=n,median=vapply(tr[n],median,numeric(1),na.rm=TRUE),center=vapply(tr[n],function(x){x[is.na(x)]<-median(x,na.rm=TRUE);mean(x)},numeric(1)),scale=vapply(tr[n],function(x){x[is.na(x)]<-median(x,na.rm=TRUE);s<-sd(x);if(is.finite(s)&&s>0)s else 1},numeric(1)))
}
prep_apply<-function(x,pp){for(i in seq_len(nrow(pp))){a<-pp[i,];x[[a$variable]][is.na(x[[a$variable]])]<-a$median;x[[a$variable]]<-(x[[a$variable]]-a$center)/a$scale};x}
auc<-function(y,p)(sum(rank(p)[y==1])-sum(y)*(sum(y)+1)/2)/(sum(y)*sum(1-y))
prcurve<-function(y,p){a<-data.frame(probability=p,y=y)%>%group_by(probability)%>%summarise(pos=sum(y),n=n(),.groups='drop')%>%arrange(desc(probability));a$recall<-cumsum(a$pos)/sum(y);a$precision<-cumsum(a$pos)/cumsum(a$n);a$ap_increment<-a$precision*a$pos/sum(y);a}
calbins<-function(y,p){data.frame(y=y,p=p,bin=pmin(9,floor(p*10)))%>%group_by(bin)%>%summarise(n=n(),mean_probability=mean(p),observed_rate=mean(y),.groups='drop')}
metric<-function(y,p,t=.5){z<-p>=t;tp<-sum(z&y==1);fp<-sum(z&y==0);fn<-sum(!z&y==1);tn<-sum(!z&y==0);cb<-calbins(y,p);pp<-pmax(1e-15,pmin(1-1e-15,p))
  c(Accuracy=mean(z==y),BalancedAccuracy=(tp/(tp+fn)+tn/(tn+fp))/2,Precision=if(tp+fp)tp/(tp+fp)else NA_real_,Recall=tp/(tp+fn),F1=2*tp/(2*tp+fp+fn),ROC_AUC=auc(y,p),AveragePrecision=sum(prcurve(y,p)$ap_increment),PredictedPositive=tp+fp,PredictedPositiveRate=mean(z),TP=tp,FP=fp,FN=fn,TN=tn,Brier=mean((p-y)^2),LogLoss=-mean(y*log(pp)+(1-y)*log(1-pp)),ECE=sum(cb$n*abs(cb$mean_probability-cb$observed_rate))/length(y))}
threshold_grid<-function(y,p){
  rankmetrics<-metric(y,p,.5); ts<-round(seq(.05,.95,.01),2)
  bind_rows(lapply(ts,function(t){z<-p>=t;tp<-sum(z&y==1);fp<-sum(z&y==0);fn<-sum(!z&y==1);tn<-sum(!z&y==0)
    data.frame(threshold=t,Accuracy=mean(z==y),BalancedAccuracy=(tp/(tp+fn)+tn/(tn+fp))/2,Precision=if(tp+fp)tp/(tp+fp)else NA_real_,Recall=tp/(tp+fn),F1=2*tp/(2*tp+fp+fn),PredictedPositive=tp+fp,PredictedPositiveRate=mean(z),TP=tp,FP=fp,FN=fn,TN=tn)}))
}
pick_threshold<-function(y,p){g<-threshold_grid(y,p);g$eligible<-!is.na(g$Precision)&g$Precision>=max(.35,mean(y)+.05)&g$Recall>=.2&g$PredictedPositiveRate<=.5
  pool<-g[g$eligible,];feasible<-nrow(pool)>0;if(!feasible)pool<-g[g$PredictedPositiveRate<=.5,];if(!nrow(pool)){t<-1;feasible<-FALSE}else{pool<-pool[order(-pool$F1,-ifelse(is.na(pool$Precision),-1,pool$Precision),-pool$threshold),];t<-pool$threshold[1]}
  list(threshold=t,feasible=feasible,precision_floor=max(.35,mean(y)+.05),grid=g)}

# Finite, predeclared hyperparameter combinations. Candidate selection uses June only.
candidate<-function(id,algo,...)c(list(candidate=id,algo=algo),list(...))
candidates<-list(candidate('glm_log','glm',interaction=FALSE),candidate('glm_interaction','glm',interaction=TRUE),
 candidate('tree_base','rpart',cp=.005,minsplit=40,minbucket=15,cost=1),candidate('tree_finer','rpart',cp=.001,minsplit=80,minbucket=25,cost=1),candidate('tree_cost3','rpart',cp=.001,minsplit=80,minbucket=25,cost=3),
 candidate('rf_base','ranger',mtry='sqrt',minnode=5,weight=1),candidate('rf_smooth','ranger',mtry='half',minnode=30,weight=1),candidate('rf_weight3','ranger',mtry='sqrt',minnode=5,weight=3),candidate('rf_smooth_weight3','ranger',mtry='half',minnode=30,weight=3))
if(requireNamespace('xgboost',quietly=TRUE))candidates<-c(candidates,list(
 candidate('xgb_shallow','xgboost',depth=2,eta=.05,rounds=150,child=10,subsample=.8,colsample=.8,alpha=0,lambda=5,weight=1),
 candidate('xgb_deeper','xgboost',depth=4,eta=.05,rounds=200,child=20,subsample=.8,colsample=.8,alpha=1,lambda=10,weight=1),
 candidate('xgb_weight3','xgboost',depth=2,eta=.03,rounds=200,child=20,subsample=.9,colsample=.9,alpha=1,lambda=10,weight=3)))
if(requireNamespace('glmnet',quietly=TRUE))for(a in c(0,.5,1))for(l in c(.01,.1))candidates[[length(candidates)+1]]<-candidate(paste0('enet_',a,'_',l),'glmnet',alpha=a,lambda=l)
js(candidates,'candidate_grid.json')

model_predict<-function(bundle,x){x<-prep_apply(x,bundle$prep);a<-bundle$config$algo
  if(a=='glm')as.numeric(predict(bundle$fit,x,type='response'))else if(a=='rpart')as.numeric(predict(bundle$fit,x,type='prob')[,'1'])else if(a=='ranger')as.numeric(predict(bundle$fit,x,num.threads=2)$predictions[,'1'])else{
    mm<-model.matrix(bundle$matrix_formula,x);mm<-mm[,bundle$matrix_cols,drop=FALSE]
    if(a=='xgboost')as.numeric(predict(bundle$fit,xgboost::xgb.DMatrix(mm)))else as.numeric(predict(bundle$fit,mm,s=bundle$config$lambda,type='response'))
  }}
fit_one<-function(fold,cfg,id,group='B',variant='full',save_model=TRUE){
  cat('FIT',fold$stage,id,cfg$candidate,'\n');flush.console()
  f<-feature_list(group,variant,cfg$algo,isTRUE(cfg$interaction));pp<-prep_fit(fold$train,f);tr<-prep_apply(fold$train,pp);form<-reformulate(f,response='y')
  bundle<-list(config=cfg,prep=pp,features=f,group=group,variant=variant)
  t0<-proc.time()[3]
  fit<-withCallingHandlers({
    if(cfg$algo=='glm')glm(form,data=tr,family=binomial(),control=glm.control(maxit=100))else if(cfg$algo %in% c('rpart','ranger')){
      tr$y<-factor(tr$y,levels=c(0,1))
      if(cfg$algo=='rpart')rpart(form,tr,method='class',parms=list(loss=matrix(c(0,cfg$cost,1,0),nrow=2)),control=rpart.control(cp=cfg$cp,minsplit=cfg$minsplit,minbucket=cfg$minbucket,maxdepth=12,xval=0))else
        ranger(form,tr,num.trees=200,max.depth=16,min.node.size=cfg$minnode,mtry=if(cfg$mtry=='sqrt')floor(sqrt(length(f)))else max(1,floor(length(f)/2)),class.weights=c(1,cfg$weight),probability=TRUE,respect.unordered.factors='order',num.threads=2,seed=SEED)
    }else{
      mf<-reformulate(f);mm<-model.matrix(mf,tr);keep<-colnames(mm)!='(Intercept)';bundle$matrix_formula<-mf;bundle$matrix_cols<-colnames(mm)[keep];mm<-mm[,keep,drop=FALSE]
      if(cfg$algo=='xgboost')xgboost::xgb.train(params=list(objective='binary:logistic',eval_metric='logloss',tree_method='hist',max_depth=cfg$depth,eta=cfg$eta,min_child_weight=cfg$child,subsample=cfg$subsample,colsample_bytree=cfg$colsample,alpha=cfg$alpha,lambda=cfg$lambda,scale_pos_weight=cfg$weight,nthread=2,seed=SEED),data=xgboost::xgb.DMatrix(mm,label=tr$y),nrounds=cfg$rounds,verbose=0)else
        glmnet::glmnet(mm,tr$y,family='binomial',alpha=cfg$alpha,lambda=cfg$lambda,standardize=FALSE,control=list(thresh=1e-8,maxit=100000))
    }
  },warning=function(w){warnings_seen[[length(warnings_seen)+1]]<<-data.frame(stage=fold$stage,experiment=id,message=conditionMessage(w));invokeRestart('muffleWarning')})
  bundle$fit<-fit
  p<-model_predict(bundle,fold$eval);pt<-model_predict(bundle,fold$train)
  check(paste(fold$stage,id,'probability_range'),all(is.finite(p)&p>=0&p<=1)&&all(is.finite(pt)&pt>=0&pt<=1))
  if(cfg$algo=='glm'){check(paste(fold$stage,id,'glm_convergence'),fit$converged);check(paste(fold$stage,id,'full_rank'),fit$rank==length(coef(fit)));coefs[[length(coefs)+1]]<<-data.frame(stage=fold$stage,experiment=id,term=names(coef(fit)),coefficient=unname(coef(fit)),standard_error=sqrt(diag(vcov(fit))))}
  if(cfg$algo=='glmnet'){cc<-as.matrix(coef(fit,s=cfg$lambda));coefs[[length(coefs)+1]]<<-data.frame(stage=fold$stage,experiment=id,term=rownames(cc),coefficient=cc[,1],standard_error=NA_real_)}
  if(cfg$algo=='rpart'){nodes[[length(nodes)+1]]<<-data.frame(stage=fold$stage,experiment=id,nodes=nrow(fit$frame),leaves=sum(fit$frame$var=='<leaf>'),split_variables=paste(unique(fit$frame$var[fit$frame$var!='<leaf>']),collapse=';'),predicted_positive_at_half=sum(p>=.5),train_positive_at_half=sum(pt>=.5))}
  if(save_model){path<-file.path(OUT,'models',paste0(fold$stage,'__',id,'.rds'));saveRDS(bundle,path);replay<-model_predict(readRDS(path),fold$eval);check(paste(fold$stage,id,'saved_model_replay'),max(abs(p-replay))<1e-10);fits_saved[[length(fits_saved)+1]]<<-data.frame(stage=fold$stage,experiment=id,path=path)}
  configs[[length(configs)+1]]<<-data.frame(stage=fold$stage,experiment=id,candidate=cfg$candidate,algorithm=cfg$algo,group=group,variant=variant,features=paste(f,collapse=';'),parameters=as.character(toJSON(cfg,auto_unbox=TRUE)),seed=SEED,train_start=min(fold$train$date),train_end=max(fold$train$date),train_n=nrow(fold$train),eval_start=min(fold$eval$date),eval_end=max(fold$eval$date),eval_n=nrow(fold$eval),fit_seconds=proc.time()[3]-t0)
  preps[[length(preps)+1]]<<-mutate(pp,stage=fold$stage,experiment=id)
  list(p=p,pt=pt,bundle=bundle)
}
record<-function(fold,id,algo,group,variant,p,pt=NULL,t=.5,rule='fixed_0.5',eligible=NA){
  info<-data.frame(stage=fold$stage,experiment=id,algorithm=algo,feature_group=group,variant=variant,eval_start=min(fold$eval$date),eval_end=max(fold$eval$date),n=nrow(fold$eval),days=n_distinct(fold$eval$date),positive_rate=mean(fold$eval$y),threshold=t,threshold_method=rule,calibration_constraints_met=eligible,evaluation_status=if(fold$stage=='tune')'internal_parameter_development'else if(fold$stage=='calibrate')'internal_threshold_development'else'exploratory_previously_seen_period',availability=if(variant %in% c('observed','reference','legacy'))'same_day_observed_weather_retrospective'else if(group=='C')'concert_information_conditional_retrospective'else'past_data_access_assumed')
  met<-metric(fold$eval$y,p,t)
  scores[[length(scores)+1]]<<-cbind(info,as.data.frame(as.list(met)))
  if(rule=='fixed_0.5'){
    preds[[length(preds)+1]]<<-data.frame(stage=fold$stage,experiment=id,row_id=fold$eval$row_id,date=fold$eval$date,actual=fold$eval$y,probability=p)
    calibration[[length(calibration)+1]]<<-mutate(calbins(fold$eval$y,p),stage=fold$stage,experiment=id)
    curves[[length(curves)+1]]<<-mutate(threshold_grid(fold$eval$y,p),stage=fold$stage,experiment=id,usage=if(fold$stage=='calibrate')'threshold_selection'else'descriptive_only_no_reselection')
    if(!is.null(pt))scores[[length(scores)+1]]<<-cbind(mutate(info,stage=paste0(fold$stage,'_train'),eval_start=min(fold$train$date),eval_end=max(fold$train$date),n=nrow(fold$train),days=n_distinct(fold$train$date),positive_rate=mean(fold$train$y),evaluation_status='resubstitution_not_validation'),as.data.frame(as.list(metric(fold$train$y,pt,t))))
  }
}

for(cfg in candidates){o<-fit_one(folds$tune,cfg,cfg$candidate,save_model=FALSE);record(folds$tune,cfg$candidate,cfg$algo,'B','full',o$p,o$pt)}
tuning<-bind_rows(scores)%>%filter(stage=='tune')
selected<-tuning%>%arrange(desc(AveragePrecision),Brier,experiment)%>%group_by(algorithm)%>%slice_head(n=1)%>%ungroup()
tab(selected,'parameter_selection');js(selected,'parameter_selection.json')
recipes<-list()
for(a in selected$algorithm){cfg<-candidates[[which(vapply(candidates,function(c)c$candidate==selected$experiment[selected$algorithm==a],logical(1)))]];for(g in c('A','B','C'))recipes[[paste(a,g,sep='_')]]<-list(cfg=cfg,group=g,variant='full',role='primary')}
refcfg<-candidate('rf_fixed_reference','ranger',mtry='sqrt',minnode=5,weight=1)
for(v in c('calendar','reference','full','month','observed'))recipes[[paste0('rf_ablation_',v,'_B')]]<-list(cfg=refcfg,group='B',variant=v,role='ablation')
recipes$rf_ablation_weight3_B<-list(cfg=candidate('rf_fixed_weight3','ranger',mtry='sqrt',minnode=5,weight=3),group='B',variant='full',role='ablation')
recipes$rf_legacy_B<-list(cfg=refcfg,group='B',variant='legacy',role='legacy_recipe')
js(recipes,'recipes.json')
thresholds<-list()
for(id in names(recipes)){
  r<-recipes[[id]];o<-fit_one(folds$calibrate,r$cfg,id,r$group,r$variant)
  th<-pick_threshold(folds$calibrate$eval$y,o$p);thresholds[[id]]<-th[c('threshold','feasible','precision_floor')]
  record(folds$calibrate,id,r$cfg$algo,r$group,r$variant,o$p,o$pt)
  record(folds$calibrate,id,r$cfg$algo,r$group,r$variant,o$p,t=th$threshold,rule='july_constrained_F1',eligible=th$feasible)
}
js(thresholds,'selected_thresholds.json')
recommendation<-bind_rows(scores)%>%filter(stage=='calibrate',threshold_method=='july_constrained_F1',experiment %in% names(recipes)[vapply(recipes,function(r)r$role=='primary',logical(1))])%>%arrange(desc(calibration_constraints_met),desc(F1),desc(AveragePrecision))%>%slice_head(n=1)
tab(recommendation,'pre_evaluation_recommendation');js(list(selected_before_outer_evaluation=recommendation$experiment,basis='July constraints then F1 then AP; no outer scores used'),'recommended_model.json')
for(stage in c('august','september','q4')){
  fold<-folds[[stage]]
  for(id in names(recipes)){
    r<-recipes[[id]];o<-fit_one(fold,r$cfg,id,r$group,r$variant);th<-thresholds[[id]]
    record(fold,id,r$cfg$algo,r$group,r$variant,o$p,o$pt)
    record(fold,id,r$cfg$algo,r$group,r$variant,o$p,t=th$threshold,rule='july_constrained_F1',eligible=th$feasible)
  }
  for(b in c('always_zero','always_one'))record(fold,b,'baseline','none','constant',rep(as.numeric(b=='always_one'),nrow(fold$eval)))
}
res<-bind_rows(scores);pr<-bind_rows(preds);cfgs<-bind_rows(configs)
tab(res,'model_comparison');tab(pr,'predictions');tab(cfgs,'experiment_config');tab(bind_rows(curves),'threshold_comparison');tab(bind_rows(calibration),'calibration_bins');tab(bind_rows(nodes),'tree_structure');tab(bind_rows(coefs),'coefficients');tab(bind_rows(preps),'preprocessing');tab(bind_rows(fits_saved),'saved_models')
tab(res%>%select(stage,experiment,eval_start,eval_end,n,positive_rate,feature_group,threshold,threshold_method,evaluation_status,TP,FP,FN,TN),'confusion_matrices')
ab<-list()
for(st in c('august','september','q4'))for(rule in c('fixed_0.5','july_constrained_F1')){
  z<-res%>%filter(stage==st,threshold_method==rule);baseid<-'rf_ablation_full_B';ref<-filter(z,experiment==baseid)
  for(id in names(recipes)[grepl('rf_ablation',names(recipes))]){
    v<-filter(z,experiment==id);ab[[length(ab)+1]]<-data.frame(stage=st,threshold_method=rule,reference=baseid,comparison=id,n=v$n,positive_rate=v$positive_rate,reference_threshold=ref$threshold,comparison_threshold=v$threshold,delta_Accuracy=v$Accuracy-ref$Accuracy,delta_Precision=v$Precision-ref$Precision,delta_Recall=v$Recall-ref$Recall,delta_F1=v$F1-ref$F1,delta_ROC_AUC=v$ROC_AUC-ref$ROC_AUC,delta_AP=v$AveragePrecision-ref$AveragePrecision,note=if(rule=='fixed_0.5')'same_model_settings_rows_and_threshold'else'same_model_settings_rows; July thresholds chosen separately')
  }
}
tab(bind_rows(ab),'feature_ablation')
tab(res%>%filter(experiment %in% names(recipes)[vapply(recipes,function(r)r$role=='primary',logical(1))],stage %in% c('august','september','q4')),'abc_comparison')
tab(if(length(warnings_seen))bind_rows(warnings_seen)else data.frame(stage=character(),experiment=character(),message=character()),'model_warnings')

# Independent saved-probability / confusion-matrix reconciliation, same rows for every recipe.
for(st in c('tune','calibrate','august','september','q4')){
  z<-pr[pr$stage==st,];expected<-folds[[st]]$eval$row_id
  for(id in unique(z$experiment))check(paste(st,id,'identical_eval_rows'),identical(z$row_id[z$experiment==id],expected))
}
evalres<-res[res$stage %in% names(folds),]
for(i in seq_len(nrow(evalres))){a<-evalres[i,];p<-pr[pr$stage==a$stage&pr$experiment==a$experiment,];cm<-table(factor(p$actual,levels=0:1),factor(as.integer(p$probability>=a$threshold),levels=0:1))
 check(paste(a$stage,a$experiment,a$threshold_method,'confusion_recompute'),identical(as.numeric(cm),c(a$TN,a$FN,a$FP,a$TP))&&abs(sum(diag(cm))/sum(cm)-a$Accuracy)<1e-12)}
after<-hashfiles(readonly);check('all_existing_readonly_files_unchanged',identical(before,after));tab(after,'readonly_after')
tab(bind_rows(checks),'verification_checks')
writeLines(capture.output(sessionInfo()),file.path(OUT,'sessionInfo.txt'))
pkgs<-c('dplyr','tidyr','ggplot2','rpart','ranger','Matrix','jsonlite','digest','xgboost','glmnet')
tab(data.frame(package=pkgs,version=vapply(pkgs,function(p)if(requireNamespace(p,quietly=TRUE))as.character(packageVersion(p))else NA_character_,character(1))),'package_versions')
source(file.path(OUT,'scripts/render_results.R'),local=TRUE)
files<-list.files(OUT,recursive=TRUE,full.names=TRUE,all.files=FALSE);files<-files[!file.info(files)$isdir&!grepl('/manifest.json$',files)]
js(list(status='completed_verified',started=started,finished=as.character(Sys.time()),engine=R.version.string,seed=SEED,
  checks_passed=length(checks),candidate_fits=length(candidates),total_model_fits=nrow(cfgs),saved_models=length(fits_saved),recommendation_before_evaluation=recommendation$experiment,
  independence='All outer periods were previously inspected; exploratory only',packages=read.csv(file.path(OUT,'tables/package_versions.csv')),
  limitations=c('No independent future data','Boarding/weather publication latency unverified','C uses retrospectively reconstructed events','B uses prior-day weather, not forecasts','No post-fit probability calibration','No GAM: optional and unnecessary for bounded comparison'),
  files=hashfiles(files)),'manifest.json')
cat('COMPLETE',nrow(cfgs),'fits;',length(checks),'checks; recommendation:',recommendation$experiment,'\n')
