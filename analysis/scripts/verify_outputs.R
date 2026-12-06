#!/usr/bin/env Rscript
# Independent checks from saved R artifacts. Does not fit models or select settings.
args<-commandArgs(trailingOnly=FALSE)
script<-sub('^--file=','',args[grepl('^--file=',args)][1])
ROOT<-normalizePath(file.path(dirname(script),'../..'));OUT<-file.path(ROOT,'analysis')
.libPaths(c(file.path(OUT,'.Rlibrary'),.libPaths()))
suppressPackageStartupMessages({library(dplyr);library(jsonlite);library(digest);library(ranger);library(rpart)})
read_table<-function(name)read.csv(file.path(OUT,'tables',paste0(name,'.csv')),fileEncoding='UTF-8',check.names=FALSE)
checks<-list()
check<-function(name,ok,detail='') {
  checks[[length(checks)+1]]<<-data.frame(check=name,passed=isTRUE(ok),detail=as.character(detail))
  if(!isTRUE(ok))stop(paste(name,detail))
}
same<-function(a,b)isTRUE(all.equal(as.numeric(a),as.numeric(b),tolerance=1e-9,check.attributes=FALSE))
main<-function() {
  sumry<-fromJSON(file.path(OUT,'run_summary.json'),simplifyVector=FALSE)
  rr<-read_table('regression_metrics');cc<-read_table('classification_metrics');p<-read_table('predictions')
  membership<-read_table('row_membership');labels<-read_table('classification_labels');config<-read_table('experiment_config')
  check('R_engine',sumry$engine=='R')
  check('33_experiments',nrow(config)==33)
  check('34_regression_metric_rows',nrow(rr)==34)
  check('32_classification_metric_rows',nrow(cc)==32)
  check('all_metrics_finite',all(is.finite(as.matrix(rr[c('MAE','RMSE','R2')]))))
  check('all_classification_metrics_finite',all(is.finite(as.matrix(cc[c('Accuracy','Precision','Recall','F1','TN','FP','FN','TP')]))))
  check('all_date_splits_disjoint',all(tapply(membership$split,membership$date,function(x)length(unique(x)))==1))
  for(sp in c('validation','test')) {
    expected<-membership$row_id[membership$split==sp&membership$exclusion_reason=='included']
    z<-p[p$split==sp,]
    for(eid in unique(z$experiment_id)) {
      q<-z[z$experiment_id==eid,]
      check(paste('same_rows',sp,eid),length(expected)==nrow(q)&&!anyDuplicated(q$row_id)&&setequal(expected,q$row_id))
      metrics<-if(q$task[1]=='regression')rr else cc
      met<-metrics[metrics$split==sp&metrics$experiment_id==eid,]
      y<-q$actual;pred<-q$prediction
      if(q$task[1]=='regression') {
        actual<-c(mean(abs(y-pred)),sqrt(mean((y-pred)^2)),1-sum((y-pred)^2)/sum((y-mean(y))^2))
        check(paste('recomputed_metrics',eid,sp),same(actual,unlist(met[c('MAE','RMSE','R2')],use.names=FALSE)))
      } else {
        tn<-sum(y==0&pred==0);fp<-sum(y==0&pred==1);fn<-sum(y==1&pred==0);tp<-sum(y==1&pred==1)
        actual<-c(mean(y==pred),if(tp+fp>0)tp/(tp+fp)else 0,if(tp+fn>0)tp/(tp+fn)else 0,if(2*tp+fp+fn>0)2*tp/(2*tp+fp+fn)else 0,tn,fp,fn,tp)
        check(paste('recomputed_metrics',eid,sp),same(actual,unlist(met[c('Accuracy','Precision','Recall','F1','TN','FP','FN','TP')],use.names=FALSE)))
        check(paste('probability_rule',eid,sp),all(pred==as.integer(q$probability>=.5)))
      }
    }
  }
  d<-read.csv(file.path(ROOT,'data/processed/exit_on_subway_ready_v2.csv'),fileEncoding='UTF-8-BOM',check.names=FALSE)
  d$row_id<-paste(d$date,d$hour,d$line,d$station_code,sep='|')
  d$station_line<-paste(d$line,d$station_name,sep=' | ')
  d<-d%>%left_join(select(membership,row_id,split,exclusion_reason),by='row_id',relationship='one-to-one')%>%filter(exclusion_reason=='included')%>%arrange(date,hour,line,station_code)
  d$month_sin<-sin(2*pi*d$month/12);d$month_cos<-cos(2*pi*d$month/12)
  train<-d[d$split=='train',]
  thresh<-train%>%group_by(station_line,day_of_week,hour)%>%summarise(threshold=quantile(boarding_count,.8,type=7),baseline_mean=mean(boarding_count),.groups='drop')
  d<-d%>%left_join(thresh,by=c('station_line','day_of_week','hour'),relationship='many-to-one')
  li<-match(d$row_id,labels$row_id)
  check('training_only_threshold_recalculation',same(d$threshold,labels$threshold[li]))
  check('classification_labels_recomputed',all(as.integer(d$boarding_count>d$threshold)==labels$high_demand[li]))
  for(col in c('station_line','day_of_week','hour'))d[[col]]<-factor(d[[col]],levels=sort(unique(as.character(d[[col]][d$split=='train']))))
  for(i in seq_len(nrow(config))) {
    eid<-config$experiment_id[i];path<-file.path(OUT,'models',paste0(eid,'.rds'))
    if(config$role[i]=='baseline')next
    obj<-readRDS(path);prep<-obj$preprocess;x<-d
    check(paste('forbidden_features',eid),!any(grepl('obs_|audience|parking|visitor|alighting|n_sensors|api675|availability',obj$features)))
    for(j in seq_len(nrow(prep))) {
      col<-prep$variable[j];raw_train<-train[[col]]
      check(paste('train_median',eid,col),same(median(raw_train,na.rm=TRUE),prep$median[j]))
      x[[col]][is.na(x[[col]])]<-prep$median[j];x[[col]]<-(x[[col]]-prep$center[j])/prep$scale[j]
    }
    for(sp in c('validation','test')) {
      z<-x[x$split==sp,];saved<-p[p$experiment_id==eid&p$split==sp,];saved<-saved[match(z$row_id,saved$row_id),]
      if(obj$model=='lm')pr<-as.numeric(predict(obj$fit,newdata=z))else
      if(obj$model=='glm_binomial')pr<-as.numeric(predict(obj$fit,newdata=z,type='response'))else
      if(obj$model=='ranger') {pr<-predict(obj$fit,data=z,num.threads=2)$predictions;if(obj$task=='classification')pr<-pr[,'1']}else
      if(obj$task=='classification')pr<-predict(obj$fit,newdata=z,type='prob')[,'1']else pr<-as.numeric(predict(obj$fit,newdata=z))
      if(obj$task=='classification')check(paste('RDS_probability_replay',eid,sp),same(pr,saved$probability))else
        check(paste('RDS_prediction_replay',eid,sp),same(pmax(0,pr),saved$prediction))
    }
  }
  # Verify training-only baselines independently.
  for(sp in c('validation','test')) {
    z<-d[d$split==sp,]
    for(model in c('GlobalMean','StationWeekdayHourMean')) {
      pr<-if(model=='GlobalMean')rep(mean(train$boarding_count),nrow(z))else z$baseline_mean
      sav<-p[p$model==model&p$split==sp,];sav<-sav[match(z$row_id,sav$row_id),]
      check(paste('baseline_recomputed',model,sp),same(pr,sav$prediction))
    }
  }
  rv<-rr[rr$split=='validation'&rr$feature_group %in% c('A','B','C'),]
  cv<-cc[cc$split=='validation'&cc$feature_group %in% c('A','B','C'),]
  check('selected_by_validation_MAE',rv$experiment_id[which.min(rv$MAE)]==sumry$selected_models$regression)
  check('selected_by_validation_F1',cv$experiment_id[which.max(cv$F1)]==sumry$selected_models$classification)
  # Every displayed primary test metric row must match the saved CSV at 4 decimals.
  report<-readLines(file.path(OUT,'results.md'),encoding='UTF-8',warn=FALSE)
  for(task in c('regression','classification')) {
    z<-if(task=='regression')rr else cc
    z<-z[z$split=='test'&z$feature_group %in% c('A','B','C','baseline'),]
    cols<-if(task=='regression')c('MAE','RMSE','R2')else c('Accuracy','Precision','Recall','F1','TN','FP','FN','TP')
    for(i in seq_len(nrow(z))) {
      line<-paste0('| ',paste(c(z$model[i],z$feature_group[i],vapply(z[i,cols,drop=FALSE],function(v)formatC(v,format='f',digits=4),character(1))),collapse=' | '),' |')
      check(paste('report_csv_consistency',z$experiment_id[i]),line %in% report)
    }
  }
  # Open every CSV, JSON and PNG from saved outputs; inspect PNG IHDR dimensions in R.
  csvs<-list.files(file.path(OUT,'tables'),pattern='\\.csv$',full.names=TRUE)
  for(f in csvs){v<-read.csv(f,fileEncoding='UTF-8',check.names=FALSE);check(paste('CSV_readable',basename(f)),ncol(v)>0)}
  pngs<-list.files(file.path(OUT,'figures'),pattern='\\.png$',full.names=TRUE)
  check('13_final_figures',length(pngs)==13)
  pnginfo<-list()
  for(f in pngs) {
    bytes<-readBin(f,'raw',n=24)
    check(paste('PNG_signature',basename(f)),identical(as.integer(bytes[1:8]),c(137L,80L,78L,71L,13L,10L,26L,10L)))
    width<-readBin(bytes[17:20],integer(),n=1,size=4,endian='big');height<-readBin(bytes[21:24],integer(),n=1,size=4,endian='big')
    check(paste('PNG_dimensions',basename(f)),width>=1000&&height>=800)
    pnginfo[[length(pnginfo)+1]]<-data.frame(path=basename(f),width=width,height=height,bytes=file.info(f)$size)
  }
  for(inp in sumry$inputs)check(paste('source_hash_unchanged',inp$relative_path),identical(digest(file=inp$path,algo='sha256'),inp$sha256))
  write.csv(bind_rows(pnginfo),file.path(OUT,'tables/figure_validation.csv'),row.names=FALSE,fileEncoding='UTF-8')
  write.csv(bind_rows(checks),file.path(OUT,'tables/output_verification.csv'),row.names=FALSE,fileEncoding='UTF-8')
  files<-list.files(OUT,recursive=TRUE,full.names=TRUE,all.files=FALSE)
  files<-files[!file.info(files)$isdir&basename(files)!='manifest.json']
  records<-lapply(files,function(f)list(path=substring(f,nchar(ROOT)+2),bytes=unname(file.info(f)$size),sha256=digest(file=f,algo='sha256')))
  records[[length(records)+1]]<-list(path='analysis/manifest.json',sha256=NULL,note='self excluded from hash')
  manifest<-list(status='completed_and_verified',engine='R',R_version=sumry$R_version,packages=sumry$packages,
    completed_at=as.character(Sys.time()),scope='R EDA, regression/classification A/B/C, rain sensitivity, baselines, bus monthly description',
    inputs=sumry$inputs,files=records,checks_passed=length(checks),failed_experiments=list(),
    predictive_limitations=list(classification='All 15 fitted classifiers predicted zero positives on test at fixed cutoff 0.5; F1 and recall zero.',
      regression='Training station-weekday-hour mean baseline outperformed all primary A/B/C fitted regression models by test MAE.',
      meaning='Runtime execution completed; predictive usefulness was not established. No post-test tuning was performed.'),
    recovered_run_failures=list(list(stage='R first-run configuration table serialization',reason='jsonlite json class incompatible with character baseline row in dplyr bind_rows',resolution='cast parameters JSON to character; reran unchanged model settings before any validation/test evaluation',log='analysis/execution_attempt_01.log'),
      list(stage='R performance figure labels',reason='ggplot aesthetic resolved task to a data column instead of a scalar',resolution='use .env$task; finalize-only regenerated figures and prose from exact saved predictions with no refit or new test evaluation',log='analysis/execution_attempt_02.log')),
    environment_issues=sumry$environment_notes,excluded_runtime_directories=c('analysis/.Rlibrary','analysis/.python_packages','analysis/.matplotlib'),
    reference_only=c('analysis/scripts/run_analysis.py','analysis/protocol.md'),
    unfinished=c('actual forecast-based prospective evaluation','recovery of source weather gaps and unknown event dates','official concert end times','daily bus modeling','Claude report/PDF (outside assigned scope)'))
  write_json(manifest,file.path(OUT,'manifest.json'),pretty=TRUE,auto_unbox=TRUE,na='null',digits=16)
  invisible(fromJSON(file.path(OUT,'manifest.json')))
  cat('VERIFIED:',length(checks),'checks;',length(pngs),'figures;',nrow(config),'experiments.\n')
}
tryCatch(main(),error=function(e){write.csv(bind_rows(checks),file.path(OUT,'tables/output_verification.csv'),row.names=FALSE);stop(e)})
