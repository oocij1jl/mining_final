# Sourced by run_accuracy85.R with EXITON_STAGE=extensions. Reuses its exact labels,
# past-only source data, model fitting functions, and saved-model baselines.
scores_from<-function(d)bind_rows(lapply(split(d,d$model),score))
tr_fixed<-raw%>%filter(date<='2025-09-30',exclusion_reason=='included')
assert(nrow(tr_fixed)==18864,'Unexpected pre-Q4 training cohort')

# All new demand inputs are dated at least one day before prediction.
for(k in c(2,3,14,21,28))raw[[paste0('log_lag',k)]]<-log1p(raw[[paste0('lag',k)]])
for(w in c(7,28))raw[[paste0('log_median',w)]]<-log1p(raw[[paste0('median',w)]])
raw$trend_7_28<-log1p(raw$mean7)-log1p(raw$mean28)
for(k in c(-1,1)){
  ix<-match(key(as.Date(raw$date)-1,raw$line,raw$station_code,as.integer(as.character(raw$hour))+k),keys)
  valid<-which(!is.na(ix))
  assert(all(as.Date(raw$date[ix[valid]])==as.Date(raw$date[valid])-1),
         'Adjacent-hour feature uses a non-prior day')
  raw[[if(k==-1)'log_lag1_prev_hour' else 'log_lag1_next_hour']]<-log1p(raw$boarding_count[ix])
}
calendar<-raw%>%distinct(date,is_holiday)
for(k in c(-1,1)){
  ix<-match(as.character(as.Date(raw$date)+k),calendar$date)
  raw[[if(k==-1)'holiday_previous_day' else 'holiday_next_day']]<-calendar$is_holiday[ix]
}
tr_fixed<-raw%>%filter(date<='2025-09-30',exclusion_reason=='included')
ev_fixed<-raw%>%filter(date>='2025-10-01',date<='2025-12-28')
variants<-list(short_lags=c('log_lag2','log_lag3'),
               older_weekly_lags=c('log_lag14','log_lag21','log_lag28'),
               robust_trend=c('log_median7','log_median28','trend_7_28'),
               adjacent_prior_hours=c('log_lag1_prev_hour','log_lag1_next_hour'),
               holiday_context=c('holiday_previous_day','holiday_next_day'))
extra_pred<-list()
for(v in names(variants))for(algo in c('xgboost','ranger')){
  f<-c(features_a,variants[[v]])
  id<-paste0('P2_',algo,'_',v)
  cat(id,'\n');flush.console()
  p<-fit_predict(tr_fixed,ev_fixed,algo,features=f)
  addpred(id,'feature_expansion',v,'fixed_sep30',ev_fixed,p,thresholds[[paste0(algo,'_A')]]$threshold)
}
feature_scores<-scores_from(bind_rows(preds))%>%filter(family %in% c('feature_expansion','baseline'))
feature_scores$feature_count<-ifelse(feature_scores$family=='feature_expansion',
  length(features_a)+vapply(feature_scores$strategy,function(v)length(variants[[v]]),integer(1)),
  ifelse(grepl('existing_',feature_scores$model),length(features_a),0))
tab(feature_scores,'feature_comparison')

# P4 uses a small predeclared set only if P2 has at least a 1-point F1 gain without
# sacrificing more than 3 points of accuracy on this previously seen development set.
base_scores<-feature_scores%>%filter(grepl('existing_',model))
candidate_scores<-feature_scores%>%filter(family=='feature_expansion')
promising_algo<-character()
for(algo in c('xgboost','ranger')){
  b<-base_scores[base_scores$model==paste0('existing_',algo,'_A'),]
  c<-candidate_scores[candidate_scores$model==paste0('P2_',algo,'_short_lags'),]
  if(c$F1>=b$F1+.01 && c$Accuracy>=b$Accuracy-.03)promising_algo<-c(promising_algo,algo)
}
tune_rows<-data.frame()
if(length(promising_algo)){
  configs<-list(
    xgb_depth3=list(depth=3,eta=.05,rounds=150,child=10,subsample=.8,colsample=.8,alpha=0,lambda=5,weight=1),
    xgb_more_rounds=list(depth=2,eta=.03,rounds=250,child=10,subsample=.8,colsample=.8,alpha=0,lambda=5,weight=1),
    rf_smooth=list(mtry='sqrt',minnode=20,weight=3),
    rf_unweighted=list(mtry='sqrt',minnode=5,weight=1))
  for(nm in names(configs)){
    algo<-if(startsWith(nm,'xgb'))'xgboost' else 'ranger'
    if(!algo %in% promising_algo)next
    # Same predetermined feature set per algorithm: baseline plus short lags.
    f<-c(features_a,variants$short_lags)
    id<-paste0('P4_',algo,'_',nm,'_short_lags')
    cat(id,'\n');flush.console()
    p<-fit_predict(tr_fixed,ev_fixed,algo,features=f,config=configs[[nm]])
    addpred(id,'limited_tuning',nm,'fixed_sep30',ev_fixed,p,thresholds[[paste0(algo,'_A')]]$threshold)
  }
  tune_rows<-scores_from(bind_rows(preds))%>%filter(family=='limited_tuning')
}
tab(tune_rows,'limited_tuning')
extension_pred<-bind_rows(preds)%>%filter(family %in% c('feature_expansion','limited_tuning'))
tab(extension_pred,'extension_predictions')
cat('P2/P4 extensions complete; P4 algorithms=',paste(promising_algo,collapse=','),'\n')
