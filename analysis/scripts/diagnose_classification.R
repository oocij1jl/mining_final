#!/usr/bin/env Rscript
# Exploratory diagnosis only. Original results/models remain unchanged.
# New candidates are evaluated ONLY on Aug-Sep validation, not Oct-Dec test.
args <- commandArgs(FALSE)
script <- sub('^--file=', '', args[grepl('^--file=', args)][1])
root <- normalizePath(file.path(dirname(script), '../..'))
out <- file.path(root, 'analysis')
.libPaths(c(file.path(out, '.Rlibrary'), .libPaths()))
suppressPackageStartupMessages({library(dplyr);library(ranger);library(rpart);library(digest)})
read <- function(n) read.csv(file.path(out,'tables',paste0(n,'.csv')),check.names=FALSE)
save <- function(d,n) write.csv(d,file.path(out,'tables',paste0('diagnostic_',n,'.csv')),row.names=FALSE,na='NA')
rawpath <- file.path(root,'data/processed/exit_on_subway_ready_v2.csv')
hash <- digest(file=rawpath,algo='sha256')
raw <- read.csv(rawpath)
raw$row_id <- with(raw,paste(date,hour,line,station_code,sep='|'))
d <- inner_join(raw,read('classification_labels'),by=c('row_id','boarding_count')) %>%
  mutate(station_line=paste(line,station_name,sep=' | '),month_sin=sin(2*pi*month/12),month_cos=cos(2*pi*month/12))
for(n in c('station_line','day_of_week','hour')) d[[n]] <- factor(as.character(d[[n]]),levels=sort(unique(as.character(d[[n]][d$split=='train']))))
stopifnot(nrow(d)==23616,!anyDuplicated(d$row_id),all(d$high_demand==as.integer(d$boarding_count>d$threshold)))
# Exact calendar-day joins, not row shifts across missing/excluded dates.
for(k in c(1,7)) {
  h <- raw %>% transmute(date=as.character(as.Date(date)+k),hour=as.character(hour),line,station_code,lag_count=boarding_count)
  names(h)[5] <- paste0('lag',k)
  d <- left_join(d,h,by=c('date','hour','line','station_code'),relationship='many-to-one')
  d[[paste0('lag',k,'_ratio')]] <- d[[paste0('lag',k)]]/pmax(1,d$threshold)
}
d$hour<-factor(d$hour,levels=sort(unique(d$hour[d$split=='train'])))
train <- filter(d,split=='train'); val <- filter(d,split=='validation')
metrics <- function(y,p,t=.5) {
  z<-p>=t;tp<-sum(z&y==1);fp<-sum(z&y==0);fn<-sum(!z&y==1);tn<-sum(!z&y==0)
  c(Accuracy=(tp+tn)/length(y),Precision=if(tp+fp)tp/(tp+fp)else NA_real_,Recall=tp/(tp+fn),
    F1=2*tp/(2*tp+fp+fn),TP=tp,FP=fp,FN=fn,TN=tn)
}
auc <- function(y,p) (sum(rank(p)[y==1])-sum(y==1)*(sum(y==1)+1)/2)/(sum(y==1)*sum(y==0))
ap <- function(y,p) {
  a<-aggregate(cbind(pos=y,n=rep(1,length(y))),list(p=p),sum);a<-a[order(-a$p),]
  sum((cumsum(a$pos)/cumsum(a$n))*a$pos)/sum(y)
}
rows<-list();curves<-list();structures<-list();monthly<-list()
record <- function(id,split,y,p) {
  stopifnot(all(is.finite(p)),all(p>=0&p<=1))
  rows[[length(rows)+1]] <<- cbind(data.frame(experiment=id,split=split,cutoff=.5,selection='fixed',ROC_AUC=auc(y,p),AveragePrecision=ap(y,p),mean_probability=mean(p)),as.data.frame(as.list(metrics(y,p))))
  # Threshold search is confined to validation. Values are descriptive in-sample tuning scores.
  if(split=='validation') {
    ts<-sort(unique(c(0,.5,1,p)))
    cr<-as.data.frame(t(vapply(ts,function(t)metrics(y,p,t),numeric(8))))
    cr$cutoff<-ts;cr$experiment<-id
    curves[[length(curves)+1]] <<- cr
    for(objective in c('F1','Accuracy')) {
      ix<-order(-cr[[objective]],-cr$Recall,cr$cutoff)[1]
      rows[[length(rows)+1]] <<- cbind(data.frame(experiment=id,split=split,cutoff=ts[ix],selection=paste0('validation_best_',objective),ROC_AUC=auc(y,p),AveragePrecision=ap(y,p),mean_probability=mean(p)),cr[ix,names(metrics(y,p)),drop=FALSE])
    }
  }
}
pred <- read('predictions') %>% filter(task=='classification',feature_group %in% c('A','B','C'))
for(id in unique(pred$experiment_id)) {
  for(s in c('validation','test')) {z<-filter(pred,experiment_id==id,split==s);record(id,s,z$actual,z$probability)}
  obj<-readRDS(file.path(out,'models',paste0(id,'.rds')))
  if(obj$model=='rpart') structures[[length(structures)+1]]<-data.frame(experiment=id,nodes=nrow(obj$fit$frame),leaves=sum(obj$fit$frame$var=='<leaf>'))
  if(obj$model=='glm_binomial') {
    x<-d
    for(i in seq_len(nrow(obj$preprocess))) {a<-obj$preprocess[i,];x[[a$variable]][is.na(x[[a$variable]])]<-a$median;x[[a$variable]]<-(x[[a$variable]]-a$center)/a$scale}
    x$probability<-as.numeric(predict(obj$fit,x,type='response'))
    x$month_logit<-as.numeric(predict(obj$fit,x,type='terms')[,'month_sin']+predict(obj$fit,x,type='terms')[,'month_cos'])
    monthly[[length(monthly)+1]]<-x%>%group_by(month,split)%>%summarise(positive_rate=mean(high_demand),mean_probability=mean(probability),month_logit=mean(month_logit),.groups='drop')%>%mutate(experiment=id)
  }
}
base<-c('station_line','day_of_week','hour','is_weekend','is_holiday')
weather<-c('sdot_temp_c_median_1km','sdot_humidity_pct_median_1km')
groups<-list(A=base,B=c(base,weather),C=c(base,weather,'is_concert_day_enhanced','concert_count_enhanced'))
candidate_predictions<-list()
for(group in names(groups)) for(variant in c('glm_no_month','ranger_no_month','rpart_no_month','ranger_lags_no_month')) {
  features<-groups[[group]]
  if(grepl('lags',variant))features<-c(features,'lag1_ratio','lag7_ratio')
  if(grepl('glm',variant))features<-setdiff(features,'is_weekend')
  tr<-train;va<-val
  for(f in features[vapply(tr[features],is.numeric,logical(1))]) {
    med<-median(tr[[f]],na.rm=TRUE);tr[[f]][is.na(tr[[f]])]<-med;va[[f]][is.na(va[[f]])]<-med
  }
  form<-reformulate(features,response='high_demand')
  id<-paste(variant,group,sep='_');cat('DIAGNOSTIC',id,'\n');flush.console()
  if(grepl('glm',variant)) {
    fit<-glm(form,tr,family=binomial());stopifnot(fit$converged);p<-predict(fit,va,type='response')
  } else {
    tr$high_demand<-factor(tr$high_demand,levels=c(0,1))
    if(grepl('ranger',variant)) {
      fit<-ranger(form,tr,num.trees=200,max.depth=16,min.node.size=5,mtry=floor(sqrt(length(features))),probability=TRUE,respect.unordered.factors='order',num.threads=2,seed=20261206)
      p<-predict(fit,va,num.threads=2)$predictions[,'1']
    } else {
      fit<-rpart(form,tr,method='class',control=rpart.control(cp=.005,maxdepth=12,minsplit=20,minbucket=5,xval=0))
      p<-predict(fit,va,type='prob')[,'1']
      structures[[length(structures)+1]]<-data.frame(experiment=id,nodes=nrow(fit$frame),leaves=sum(fit$frame$var=='<leaf>'))
    }
  }
  record(id,'validation',va$high_demand,p)
  candidate_predictions[[id]]<-data.frame(experiment=id,row_id=va$row_id,actual=va$high_demand,probability=p)
}
save(bind_rows(rows),'metrics');save(bind_rows(curves),'validation_thresholds')
save(bind_rows(structures),'tree_structure');save(bind_rows(monthly),'glm_month_effect')
save(bind_rows(candidate_predictions),'validation_predictions')
save(d%>%group_by(split,station_line,day_of_week,hour)%>%summarise(n=n(),positive_rate=mean(high_demand),.groups='drop'),'stratum_positive_rates')
stopifnot(identical(hash,digest(file=rawpath,algo='sha256')))
cat('COMPLETE: new candidates use validation only; original test outputs and models unchanged.\n')
print(bind_rows(rows)%>%filter(split=='validation',selection=='validation_best_F1')%>%arrange(desc(F1))%>%select(experiment,cutoff,Accuracy,Precision,Recall,F1,ROC_AUC,AveragePrecision),row.names=FALSE)
