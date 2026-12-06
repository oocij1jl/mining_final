#!/usr/bin/env Rscript
# Exploratory next-day high-demand forecasting. Only writes to this directory.
args <- commandArgs(FALSE)
script <- sub('^--file=', '', args[grepl('^--file=', args)][1])
OUT <- normalizePath(dirname(script)); ROOT <- normalizePath(file.path(OUT,'../../..'))
OLD <- file.path(ROOT,'analysis/experiments/classification_improvement')
MISS <- file.path(ROOT,'analysis/experiments/missingness_sensitivity')
.libPaths(c(file.path(OLD,'.Rlibrary'),file.path(ROOT,'analysis/.Rlibrary'),.libPaths()))
need <- c('dplyr','ggplot2','jsonlite','ranger','xgboost','Matrix')
missing <- need[!vapply(need,requireNamespace,logical(1),quietly=TRUE)]
if(length(missing)) stop('Missing required R packages: ',paste(missing,collapse=', '))
suppressPackageStartupMessages({library(dplyr);library(ggplot2);library(ranger);library(xgboost)})
set.seed(20261206);options(stringsAsFactors=FALSE)
dir.create(file.path(OUT,'figures'),showWarnings=FALSE)
assert <- function(ok,msg) if(!isTRUE(ok)) stop(msg)
tab <- function(x,name){x<-as.data.frame(x);for(k in names(x))if(is.double(x[[k]]))x[[k]]<-ifelse(is.na(x[[k]]),NA_character_,sprintf('%.17g',x[[k]]));write.csv(x,file.path(OUT,paste0(name,'.csv')),row.names=FALSE,na='NA',fileEncoding='UTF-8')}
mdtab <- function(x){x<-as.data.frame(x);paste(c(paste0('| ',paste(names(x),collapse=' | '),' |'),paste0('| ',paste(rep('---',ncol(x)),collapse=' | '),' |'),apply(x,1,function(r)paste0('| ',paste(r,collapse=' | '),' |'))),collapse='\n')}
fmt <- function(x) ifelse(is.na(x),'NA',sprintf('%.3f',x))

# Establish original configuration, thresholds and exact Q4 labels before new fits.
recipes <- jsonlite::fromJSON(file.path(OLD,'recipes.json'))
thresholds <- jsonlite::fromJSON(file.path(OLD,'selected_thresholds.json'))
old_scores <- read.csv(file.path(OLD,'tables/model_comparison.csv'))
old_89 <- read.csv(file.path(MISS,'cohort_performance.csv'))
raw <- read.csv(file.path(ROOT,'data/processed/exit_on_subway_ready_v2.csv'),fileEncoding='UTF-8-BOM')
mem <- read.csv(file.path(ROOT,'analysis/tables/row_membership.csv'))
raw <- raw %>% mutate(row_id=paste(date,hour,line,station_code,sep='|'),station_line=paste(line,station_name,sep=' | ')) %>% arrange(date,hour,line,station_code) %>% left_join(select(mem,row_id,exclusion_reason),by='row_id')
assert(nrow(raw)==26280 && !anyDuplicated(raw$row_id) && all(table(raw$date)==72),'Source data or membership changed')
key <- function(date,line,station,hour)paste(date,line,station,hour,sep='|')
keys <- with(raw,key(date,line,station_code,hour)); mat <- matrix(NA_real_,nrow(raw),28)
for(k in 1:28){ix<-match(key(as.Date(raw$date)-k,raw$line,raw$station_code,raw$hour),keys);mat[,k]<-raw$boarding_count[ix]}
for(k in c(1,2,3,7,14,21,28))raw[[paste0('lag',k)]]<-mat[,k]
for(w in c(7,28)){
  z<-mat[,1:w,drop=FALSE]; complete<-rowSums(!is.na(z))==w
  raw[[paste0('mean',w)]]<-ifelse(complete,rowMeans(z),NA_real_)
  raw[[paste0('median',w)]]<-ifelse(complete,apply(z,1,median,na.rm=TRUE),NA_real_)
  raw[[paste0('sd',w)]]<-ifelse(complete,apply(z,1,sd),NA_real_)
}
qtrain <- raw %>% filter(date<='2025-09-30',exclusion_reason=='included')
q <- qtrain %>% group_by(station_line,day_of_week,hour) %>% summarise(q80=quantile(boarding_count,.8,type=7),.groups='drop')
raw <- raw %>% left_join(q,by=c('station_line','day_of_week','hour')) %>%
  mutate(y=as.integer(boarding_count>q80),ratio1=lag1/pmax(1,q80),
         ratio7=lag7/pmax(1,q80),change=(lag1-lag7)/pmax(1,lag7))
for(f in c('lag1','lag7','mean7','mean28','sd7','sd28','ratio1','ratio7'))raw[[paste0('log_',f)]]<-log1p(raw[[f]])
raw$change_signed_log<-sign(raw$change)*log1p(abs(raw$change))
for(f in c('station_line','day_of_week','hour'))raw[[f]]<-factor(as.character(raw[[f]]),levels=sort(unique(as.character(qtrain[[f]]))))
assert(!anyNA(raw$y[raw$date>='2025-10-01'&raw$date<='2025-12-28']),'Missing Q4 labels')
original_labels<-read.csv(file.path(OLD,'tables/fold_labels.csv')) %>% filter(stage=='q4',role=='evaluation')
z<-raw %>% filter(row_id %in% original_labels$row_id) %>% inner_join(select(original_labels,row_id,old_y=y,old_q80=q80),by='row_id')
assert(nrow(z)==4752 && all(z$y==z$old_y) && max(abs(z$q80-z$old_q80))<1e-9,'Original q80 label replay failed')
eval<-raw %>% filter(date>='2025-10-01',date<='2025-12-28')
assert(nrow(eval)==6408 && n_distinct(eval$date)==89 && all(complete.cases(eval[c('lag1','lag7','mean7','mean28','sd7','sd28')])),'Q4 A availability failed')

base <- c('station_line','day_of_week','hour','is_weekend','is_holiday')
history <- c(paste0('log_',c('lag1','lag7','mean7','mean28','sd7','sd28','ratio1','ratio7')),'change_signed_log')
features_a <- c(base,history)
prep_fit <- function(tr,f){n<-f[vapply(tr[f],is.numeric,logical(1))];data.frame(variable=n,median=vapply(tr[n],median,numeric(1),na.rm=TRUE),center=vapply(tr[n],function(x){x[is.na(x)]<-median(x,na.rm=TRUE);mean(x)},numeric(1)),scale=vapply(tr[n],function(x){x[is.na(x)]<-median(x,na.rm=TRUE);s<-sd(x);if(is.finite(s)&&s>0)s else 1},numeric(1)))}
prep_apply <- function(x,pp){for(i in seq_len(nrow(pp))){a<-pp[i,];x[[a$variable]][is.na(x[[a$variable]])]<-a$median;x[[a$variable]]<-(x[[a$variable]]-a$center)/a$scale};x}

fit_predict <- function(tr,ev,algo,kind='classification',features=features_a,weights=NULL,config=NULL){
  pp<-prep_fit(tr,features);tr<-prep_apply(tr,pp);ev<-prep_apply(ev,pp)
  if(is.null(weights))weights<-rep(1,nrow(tr))
  if(algo=='ranger'){
    if(kind=='classification')tr$target<-factor(tr$y,levels=c(0,1)) else tr$target<-log1p(tr$boarding_count)
    cfg<-if(is.null(config))recipes$ranger_A$cfg else config
    fit<-ranger(reformulate(features,response='target'),tr,num.trees=200,max.depth=16,
       min.node.size=cfg$minnode,mtry=if(cfg$mtry=='sqrt')floor(sqrt(length(features)))else max(1,floor(length(features)/2)),
       probability=kind=='classification',case.weights=weights,
       class.weights=if(kind=='classification')c(1,cfg$weight) else NULL,
       respect.unordered.factors='order',num.threads=2,seed=20261206)
    p<-predict(fit,ev,num.threads=2)$predictions
    if(kind=='classification')as.numeric(p[,'1']) else pmax(0,expm1(as.numeric(p)))
  }else{
    cfg<-if(is.null(config))recipes$xgboost_A$cfg else config
    mf<-reformulate(features);mmtr<-model.matrix(mf,tr);keep<-colnames(mmtr)!='(Intercept)';cols<-colnames(mmtr)[keep]
    mmtr<-mmtr[,keep,drop=FALSE];mmev<-model.matrix(mf,ev)[,cols,drop=FALSE]
    target<-if(kind=='classification')tr$y else log1p(tr$boarding_count)
    fit<-xgboost::xgb.train(params=list(objective=if(kind=='classification')'binary:logistic' else 'reg:squarederror',
       eval_metric=if(kind=='classification')'logloss' else 'rmse',tree_method='hist',
       max_depth=cfg$depth,eta=cfg$eta,min_child_weight=cfg$child,subsample=cfg$subsample,
       colsample_bytree=cfg$colsample,alpha=cfg$alpha,lambda=cfg$lambda,
       scale_pos_weight=if(kind=='classification')cfg$weight else 1,nthread=2,seed=20261206),
       data=xgboost::xgb.DMatrix(Matrix::Matrix(mmtr,sparse=TRUE),label=target,weight=weights),nrounds=cfg$rounds,verbose=0)
    p<-as.numeric(predict(fit,xgboost::xgb.DMatrix(Matrix::Matrix(mmev,sparse=TRUE))))
    if(kind=='classification')p else pmax(0,expm1(p))
  }
}

metric <- function(y,p,t){z<-p>=t;tp<-sum(z&y==1);fp<-sum(z&y==0);fn<-sum(!z&y==1);tn<-sum(!z&y==0)
  auc<-if(length(unique(y))==2)(sum(rank(p)[y==1])-sum(y)*(sum(y)+1)/2)/(sum(y)*sum(1-y)) else NA_real_
  ap<-if(sum(y)>0){a<-data.frame(p=p,y=y)%>%group_by(p)%>%summarise(pos=sum(y),n=n(),.groups='drop')%>%arrange(desc(p));sum(cumsum(a$pos)/cumsum(a$n)*a$pos/sum(y))}else NA_real_
  data.frame(Accuracy=(tp+tn)/length(y),Precision=if(tp+fp)tp/(tp+fp) else NA_real_,Recall=if(tp+fn)tp/(tp+fn) else NA_real_,F1=if(2*tp+fp+fn)2*tp/(2*tp+fp+fn) else NA_real_,BalancedAccuracy=if(tp+fn>0 && tn+fp>0)(tp/(tp+fn)+tn/(tn+fp))/2 else NA_real_,ROC_AUC=auc,AveragePrecision=ap,TP=tp,FP=fp,FN=fn,TN=tn,positive_rate=mean(y),predicted_positive_rate=mean(z),n=length(y))}
score <- function(d){m<-metric(d$y,d$p,d$threshold[1]);cbind(data.frame(model=d$model[1],family=d$family[1],strategy=d$strategy[1],cadence=d$cadence[1],threshold=d$threshold[1],days=n_distinct(d$date)),m)}

# Original saved baseline probabilities over identical 89 rows, plus two trivial baselines.
oldpred<-read.csv(file.path(MISS,'cohort_performance.csv'))
oldp<-read.csv(file.path(OLD,'tables/predictions.csv')) %>% filter(stage=='q4',experiment %in% c('xgboost_A','ranger_A'))
baseline_script<-file.path(MISS,'run_missingness_sensitivity.R')
# Exact 89-day saved-model probabilities are recreated below using the original bundle.
saved_predict<-function(id,x){b<-readRDS(file.path(OLD,'models',paste0('q4__',id,'.rds')));x<-prep_apply(x,b$prep)
  if(b$config$algo=='xgboost'){mm<-model.matrix(b$matrix_formula,x)[,b$matrix_cols,drop=FALSE];as.numeric(predict(b$fit,xgboost::xgb.DMatrix(mm)))}
  else as.numeric(predict(b$fit,x,num.threads=2)$predictions[,'1'])}
preds<-list();addpred<-function(model,family,strategy,cadence,rows,p,threshold){assert(length(p)==nrow(rows)&&all(is.finite(p)),'Invalid prediction');preds[[length(preds)+1]]<<-data.frame(model,family,strategy,cadence,row_id=rows$row_id,date=rows$date,y=rows$y,p=p,threshold,actual_count=rows$boarding_count,q80=rows$q80)}
for(id in c('xgboost_A','ranger_A')){
  p<-saved_predict(id,eval);j<-oldp[oldp$experiment==id,];replay<-match(eval$row_id,j$row_id);ok<-!is.na(replay)
  assert(sum(ok)==4752&&max(abs(p[ok]-j$probability[replay[ok]]))<1e-10,'Saved-model replay failed')
  addpred(paste0('existing_',id),'baseline','saved_sep30','none',eval,p,thresholds[[id]]$threshold)
}
addpred('always_normal','baseline','constant','none',eval,rep(0,nrow(eval)),.5)
addpred('always_high','baseline','constant','none',eval,rep(1,nrow(eval)),.5)
if(Sys.getenv('EXITON_STAGE')=='extensions'){
  source(file.path(OUT,'run_extensions.R'),local=TRUE)
  quit(save='no',status=0)
}

# P0: all strategy settings fixed before reading their Q4 scores. In rolling fits the
# label threshold remains the same Sep-29 quantile, rather than being refit to each window.
strategies<-data.frame(strategy=c('expanding','rolling56','rolling84','rolling120','expanding_weighted'),window=c(Inf,56,84,120,Inf),half_life=c(NA,NA,NA,NA,56))
days<-sort(unique(eval$date));weeks<-split(days,ceiling(seq_along(days)/7))
training_rows<-function(first_day,st){cutoff<-as.Date(first_day)-1;d<-raw%>%filter(as.Date(date)<=cutoff,as.Date(date)>=as.Date('2025-01-01'),
  (date<'2025-10-01'&exclusion_reason=='included')|date>='2025-10-01')
  if(is.finite(st$window))d<-d%>%filter(as.Date(date)>cutoff-st$window)
  assert(max(as.Date(d$date))<as.Date(first_day),'Train/evaluation date leakage')
  d}
trace<-list()
if(Sys.getenv('EXITON_SKIP_WEEKLY')!='1'){
for(si in seq_len(nrow(strategies)))for(algo in c('xgboost','ranger')){
  st<-strategies[si,];id<-paste0('P0_',algo,'_',st$strategy,'_weekly');cat(id,'\n');flush.console()
  for(w in weeks){first<-w[1];last<-tail(w,1);tr<-training_rows(first,st);ev<-eval%>%filter(date>=first,date<=last)
    age<-as.numeric(as.Date(first)-as.Date(tr$date));wt<-if(is.na(st$half_life))rep(1,nrow(tr)) else 2^(-age/st$half_life)
    p<-fit_predict(tr,ev,algo,weights=wt)
    addpred(id,'direct_classifier',st$strategy,'weekly',ev,p,thresholds[[paste0(algo,'_A')]]$threshold)
    trace[[length(trace)+1]]<-data.frame(model=id,first_eval=first,last_eval=last,train_start=min(tr$date),train_end=max(tr$date),train_n=nrow(tr),n_eval=nrow(ev),min_lag_date=as.character(as.Date(first)-28))
  }
}
tab(bind_rows(trace),'fit_chronology')
pr<-bind_rows(preds)
scores_from<-function(d)bind_rows(lapply(split(d,d$model),score))
weekly_scores<-scores_from(pr)
tab(weekly_scores,'rolling_window_comparison')
tab(pr,'weekly_predictions')
if(Sys.getenv('EXITON_WEEKLY_ONLY')=='1')quit(save='no',status=0)
}else{
  weekly_scores<-read.csv(file.path(OUT,'rolling_window_comparison.csv'))
  assert(nrow(weekly_scores)==14,'Weekly checkpoint is missing or incomplete')
  scores_from<-function(d)bind_rows(lapply(split(d,d$model),score))
}
cat('P0 weekly completed; evaluating daily cadence for expanding and rolling84.\n');flush.console()
for(stname in c('expanding','rolling84'))for(algo in c('xgboost','ranger')){
  st<-strategies[strategies$strategy==stname,];id<-paste0('P0_',algo,'_',stname,'_daily');cat(id,'\n');flush.console()
  for(day in days){tr<-training_rows(day,st);ev<-eval%>%filter(date==.env$day);p<-fit_predict(tr,ev,algo)
    addpred(id,'direct_classifier',stname,'daily',ev,p,thresholds[[paste0(algo,'_A')]]$threshold)
  }
}

# P1: regression estimates passengers, then applies the fixed training q80 count cutoff.
# This is intentionally a separate structural comparison, with no Q4 threshold tuning.
tr_reg<-training_rows('2025-10-01',strategies[1,]);assert(max(tr_reg$date)<'2025-10-01','Regression leakage')
regrows<-list()
for(algo in c('xgboost','ranger')){
  cat('P1 regression ',algo,'\n');flush.console()
  counts<-fit_predict(tr_reg,eval,algo,kind='regression')
  assert(all(is.finite(counts)&counts>=0),'Invalid regression output')
  pred_ratio<-counts/pmax(1,eval$q80)
  assert(all((pred_ratio>=1+1e-12)==(counts>eval$q80)),'Count cutoff disagreement')
  addpred(paste0('P1_',algo,'_regression'),'regression_to_classification','fixed_sep30','none',eval,pred_ratio,1+1e-12)
  regrows[[length(regrows)+1]]<-data.frame(model=paste0('P1_',algo,'_regression'),row_id=eval$row_id,date=eval$date,
    actual_count=eval$boarding_count,predicted_count=counts,q80=eval$q80,
    actual_high=eval$y,predicted_high=as.integer(counts>eval$q80))
}
regpred<-bind_rows(regrows);tab(regpred,'regression_predictions')
reg_summary<-regpred%>%group_by(model)%>%summarise(MAE=mean(abs(predicted_count-actual_count)),
  RMSE=sqrt(mean((predicted_count-actual_count)^2)),.groups='drop')
finalpred<-bind_rows(preds);tab(finalpred,'predictions')
all_scores<-scores_from(finalpred)
all_scores<-bind_rows(weekly_scores,all_scores%>%filter(!model %in% weekly_scores$model))
reg_scores<-all_scores%>%filter(family=='regression_to_classification')%>%left_join(reg_summary,by='model')
tab(reg_scores,'regression_to_classification')
tab(all_scores,'model_comparison')
