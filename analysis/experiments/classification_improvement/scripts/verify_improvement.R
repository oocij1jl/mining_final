#!/usr/bin/env Rscript
a<-commandArgs(FALSE);s<-sub('^--file=','',a[grepl('^--file=',a)][1]);OUT<-normalizePath(file.path(dirname(s),'..'));ROOT<-normalizePath(file.path(OUT,'../../..'))
.libPaths(c(file.path(OUT,'.Rlibrary'),file.path(ROOT,'analysis/.Rlibrary'),.libPaths()))
suppressPackageStartupMessages({library(dplyr);library(ranger);library(rpart);library(jsonlite);library(digest)})
invisible(lapply(c('xgboost','glmnet'),function(p)requireNamespace(p,quietly=TRUE)))
rd<-function(n)read.csv(file.path(OUT,'tables',paste0(n,'.csv')),check.names=FALSE)
checks<-list();ck<-function(n,ok){checks[[length(checks)+1]]<<-data.frame(check=n,passed=isTRUE(ok));if(!isTRUE(ok))stop(n)}
near<-function(x,y)all((is.na(x)&is.na(y))|(!is.na(x)&!is.na(y)&abs(x-y)<1e-8))
raw<-read.csv(file.path(ROOT,'data/processed/exit_on_subway_ready_v2.csv'))
raw$row_id<-with(raw,paste(date,hour,line,station_code,sep='|'));raw$station_line<-with(raw,paste(line,station_name,sep=' | '))
raw<-raw[order(raw$date,raw$hour,raw$line,raw$station_code),]
audit<-rd('past_feature_audit');labels<-rd('fold_labels');splits<-rd('split_summary');probs<-rd('predictions');metrics<-rd('model_comparison');models<-rd('saved_models');thresholds<-read_json(file.path(OUT,'selected_thresholds.json'),simplifyVector=FALSE)
kk<-function(dt,h,l,st)paste(dt,h,l,st,sep='|')
keys<-with(raw,kk(date,hour,line,station_code));past<-matrix(NA_real_,nrow(raw),28)
for(k in 1:28)past[,k]<-raw$boarding_count[match(with(raw,kk(as.Date(date)-k,hour,line,station_code)),keys)]
raw$lag1<-past[,1];raw$lag7<-past[,7]
for(w in c(7,28)){z<-past[,1:w,drop=FALSE];ok<-rowSums(is.na(z))==0;raw[[paste0('mean',w)]]<-ifelse(ok,rowMeans(z),NA_real_);raw[[paste0('sd',w)]]<-ifelse(ok,apply(z,1,sd),NA_real_)}
ix<-match(with(raw,kk(as.Date(date)-1,hour,line,station_code)),keys)
raw$temp_lag1<-raw$sdot_temp_c_median_1km[ix];raw$humidity_lag1<-raw$sdot_humidity_pct_median_1km[ix]
for(f in c('lag1','lag7','mean7','mean28','sd7','sd28','temp_lag1','humidity_lag1'))ck(paste0('raw_recompute_',f),near(audit[[f]],raw[[f]][match(audit$row_id,raw$row_id)]))
ck('feature_dates_strictly_before_target',all(as.Date(audit$source_latest_date)<as.Date(audit$date)))
cache<-list()
for(stage in splits$stage){
  lab<-labels[labels$stage==stage,];tr<-lab[lab$role=='train',];ev<-lab[lab$role=='evaluation',]
  td<-raw[match(tr$row_id,raw$row_id),];q<-td%>%group_by(station_line,day_of_week,hour)%>%summarise(qcheck=quantile(boarding_count,.8,type=7),n=n(),.groups='drop')
  dd<-raw[match(lab$row_id,raw$row_id),];dd<-left_join(dd,q,by=c('station_line','day_of_week','hour'))
  ck(paste(stage,'training_quantiles'),near(dd$qcheck,lab$q80)&&all(dd$n==lab$stratum_n))
  ck(paste(stage,'labels'),all(lab$y==as.integer(lab$boarding_count>lab$q80)))
  ck(paste(stage,'date_disjoint'),max(tr$date)<min(ev$date)&&!length(intersect(tr$date,ev$date)))
  # Recompute full-precision quantiles from raw training rows: do not round-trip
  # target-derived features through CSV decimals at decision-tree split boundaries.
  x<-raw[match(ev$row_id,raw$row_id),];x$q80<-dd$qcheck[lab$role=='evaluation']
  x$ratio1<-x$lag1/pmax(1,x$q80);x$ratio7<-x$lag7/pmax(1,x$q80);x$change<-(x$lag1-x$lag7)/pmax(1,x$lag7)
  for(f in c('lag1','lag7','mean7','mean28','sd7','sd28','ratio1','ratio7'))x[[paste0('log_',f)]]<-log1p(x[[f]])
  x$change_signed_log<-sign(x$change)*log1p(abs(x$change));x$ratio_weekend<-x$log_ratio7*x$is_weekend;x$month_sin<-sin(2*pi*x$month/12);x$month_cos<-cos(2*pi*x$month/12)
  for(f in c('station_line','day_of_week','hour'))x[[f]]<-factor(as.character(x[[f]]),levels=sort(unique(as.character(td[[f]]))))
  cache[[stage]]<-x
  for(id in unique(probs$experiment[probs$stage==stage])){p<-probs[probs$stage==stage&probs$experiment==id,];ck(paste(stage,id,'same_rows'),identical(p$row_id,ev$row_id)&&all(p$actual==ev$y))}
}
for(i in seq_len(nrow(models))){
  r<-models[i,];b<-readRDS(r$path);x<-cache[[r$stage]]
  for(j in seq_len(nrow(b$prep))){p<-b$prep[j,];x[[p$variable]][is.na(x[[p$variable]])]<-p$median;x[[p$variable]]<-(x[[p$variable]]-p$center)/p$scale}
  algo<-b$config$algo
  if(algo=='glm')out<-as.numeric(predict(b$fit,x,type='response'))else if(algo=='rpart')out<-as.numeric(predict(b$fit,x,type='prob')[,'1'])else if(algo=='ranger')out<-as.numeric(predict(b$fit,x,num.threads=2)$predictions[,'1'])else{
    mm<-model.matrix(b$matrix_formula,x)[,b$matrix_cols,drop=FALSE]
    if(algo=='xgboost')out<-as.numeric(predict(b$fit,xgboost::xgb.DMatrix(mm)))else out<-as.numeric(predict(b$fit,mm,s=b$config$lambda,type='response'))
  }
  p<-probs[probs$stage==r$stage&probs$experiment==r$experiment,]
  if(!near(out,p$probability))cat('REPLAY DIFFERENCE',r$stage,r$experiment,'max=',max(abs(out-p$probability)),'n=',sum(abs(out-p$probability)>1e-8),'\n')
  ck(paste(r$stage,r$experiment,'new_process_saved_model_replay'),near(out,p$probability))
}
ck('probability_range',all(is.finite(probs$probability)&probs$probability>=0&probs$probability<=1))
eval<-metrics[metrics$stage %in% splits$stage,]
for(i in seq_len(nrow(eval))){r<-eval[i,];d<-probs[probs$stage==r$stage&probs$experiment==r$experiment,];y<-d$actual;p<-d$probability;z<-as.integer(p>=r$threshold)
  cm<-table(factor(y,levels=0:1),factor(z,levels=0:1));tn<-cm[1,1];fp<-cm[1,2];fn<-cm[2,1];tp<-cm[2,2]
  ck(paste(r$stage,r$experiment,r$threshold_method,'counts'),all(c(tn,fp,fn,tp)==c(r$TN,r$FP,r$FN,r$TP))&&r$n==length(y))
  ck(paste(r$stage,r$experiment,r$threshold_method,'metrics'),near(c((tn+tp)/length(y),(tp/(tp+fn)+tn/(tn+fp))/2,if(tp+fp)tp/(tp+fp)else NA_real_,tp/(tp+fn),2*tp/(2*tp+fp+fn)),unlist(r[c('Accuracy','BalancedAccuracy','Precision','Recall','F1')],use.names=FALSE)))
  o<-order(p,decreasing=TRUE);ys<-y[o];ps<-p[o];ends<-cumsum(rle(ps)$lengths);npositive<-diff(c(0,cumsum(ys)[ends]));ap<-sum(cumsum(ys)[ends]/ends*npositive)/sum(y)
  auc<-(sum(rank(p)[y==1])-sum(y)*(sum(y)+1)/2)/(sum(y)*sum(1-y))
  ck(paste(r$stage,r$experiment,r$threshold_method,'ranking_and_brier'),near(c(ap,auc,mean((p-y)^2)),c(r$AveragePrecision,r$ROC_AUC,r$Brier)))
  if(r$threshold_method=='july_constrained_F1')ck(paste(r$stage,r$experiment,'threshold_frozen'),near(r$threshold,thresholds[[r$experiment]]$threshold))
}
# Re-select thresholds using calibration ONLY to check both rule and frozen value.
grid<-rd('threshold_comparison')
for(id in names(thresholds)){
  d<-grid[grid$stage=='calibrate'&grid$experiment==id,];floorp<-thresholds[[id]]$precision_floor
  keep<-!is.na(d$Precision)&d$Precision>=floorp&d$Recall>=.2&d$PredictedPositiveRate<=.5
  feasible<-any(keep);d<-if(feasible)d[keep,]else d[d$PredictedPositiveRate<=.5,]
  if(nrow(d)){d<-d[order(-d$F1,-ifelse(is.na(d$Precision),-1,d$Precision),-d$threshold),];t<-d$threshold[1]}else t<-1
  ck(paste(id,'july_rule_recomputed'),near(t,thresholds[[id]]$threshold)&&identical(feasible,thresholds[[id]]$feasible))
}
text<-paste(readLines(file.path(OUT,'results.md'),warn=FALSE),collapse='\n')
for(line in rd('report_value_checks')$required_text)ck('report_required_text',grepl(line,text,fixed=TRUE))
q4<-metrics[metrics$stage=='q4'&metrics$threshold_method=='july_constrained_F1'&grepl('^(glm|rpart|ranger|xgboost|glmnet)_[ABC]$',metrics$experiment),]
for(i in seq_len(nrow(q4))){r<-q4[i,];values<-unlist(r[c('threshold','Accuracy','BalancedAccuracy','Precision','Recall','F1','ROC_AUC','AveragePrecision')],use.names=FALSE);line<-paste0('| ',r$experiment,' | ',paste(ifelse(is.na(values),'NA',sprintf('%.4f',values)),collapse=' | '),' |');ck(paste(r$experiment,'report_numeric_row'),grepl(line,text,fixed=TRUE))}
readonly<-rd('readonly_before');actual<-vapply(readonly$path,function(f)digest(file=f,algo='sha256'),character(1));ck('existing_files_preserved',all(actual==readonly$sha256))
figs<-list.files(file.path(OUT,'figures'),pattern='\\.png$',full.names=TRUE)
ck('seven_figures',length(figs)==7)
for(f in figs){con<-file(f,'rb');sig<-readBin(con,'raw',8);close(con);ck(basename(f),identical(as.integer(sig),c(137L,80L,78L,71L,13L,10L,26L,10L))&&file.info(f)$size>10000)}
write.csv(bind_rows(checks),file.path(OUT,'tables/independent_verification.csv'),row.names=FALSE)
man<-read_json(file.path(OUT,'manifest.json'),simplifyVector=FALSE)
man$status<-'completed_verified';man$independent_checks_passed<-length(checks);man$independent_verification_at<-as.character(Sys.time())
files<-list.files(OUT,recursive=TRUE,full.names=TRUE,all.files=FALSE);files<-files[!file.info(files)$isdir&!grepl('/manifest.json$',files)&!grepl('/verification_execution.log$',files)]
man$files<-data.frame(path=files,bytes=file.info(files)$size,sha256=vapply(files,function(f)digest(file=f,algo='sha256'),character(1)))
write_json(man,file.path(OUT,'manifest.json'),pretty=TRUE,auto_unbox=TRUE,na='null',digits=16)
cat('PASS:',length(checks),'independent checks;',nrow(models),'saved models replayed;',length(figs),'figures;',nrow(readonly),'existing files preserved.\n')
