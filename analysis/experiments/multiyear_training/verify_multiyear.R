#!/usr/bin/env Rscript
# Independent output checks; does not refit or alter any data/model.
args <- commandArgs(FALSE)
here <- normalizePath(dirname(sub('^--file=', '', args[grepl('^--file=', args)][1])))
scores <- read.csv(file.path(here,'multiyear_model_comparison.csv'))
pred <- read.csv(file.path(here,'multiyear_predictions.csv'))
quality <- read.csv(file.path(here,'yearly_data_quality.csv'))
schema <- read.csv(file.path(here,'source_schema_audit.csv'))
stopifnot(nrow(scores)==24,nrow(pred)==24*6408,
          length(unique(scores$model))==24,
          length(unique(pred$row_id))==6408,
          all(scores$n==6408),
          nrow(quality)==12,all(quality$missing_days==0),
          all(quality$duplicate_hours==0),all(quality$negative_counts==0))
for(i in seq_len(nrow(schema)-1)) {
  path <- file.path(here,'inputs',schema$file_name[i])
  stopifnot(file.exists(path),file.info(path)$size==schema$bytes[i],
            unname(tools::md5sum(path))==schema$md5[i])
}
reference <- pred[pred$model==scores$model[1],c('row_id','actual')]
for(i in seq_len(nrow(scores))) {
  s <- scores[i,]
  x <- pred[pred$model==s$model,]
  stopifnot(nrow(x)==6408, identical(x$row_id,reference$row_id),
            identical(x$actual,reference$actual),
            !anyNA(x$probability_or_ratio),!anyNA(x$predicted_label))
  y <- x$actual; z <- x$predicted_label
  tp <- sum(z==1&y==1);fp <- sum(z==1&y==0)
  fn <- sum(z==0&y==1);tn <- sum(z==0&y==0)
  stopifnot(tp==s$TP,fp==s$FP,fn==s$FN,tn==s$TN,
            abs(mean(y==z)-s$Accuracy)<1e-12,
            abs(tp/(tp+fn)-s$Recall)<1e-12,
            abs(tp/(tp+fp)-s$Precision)<1e-12,
            abs(2*tp/(2*tp+fp+fn)-s$F1)<1e-12)
  if(s$task=='regression')
    stopifnot(abs(mean(abs(x$predicted_count-x$actual_count))-s$MAE)<1e-10,
              abs(sqrt(mean((x$predicted_count-x$actual_count)^2))-s$RMSE)<1e-10)
}
stopifnot(file.exists(file.path(here,'results.md')),
          file.exists(file.path(here,'multiyear_handoff.md')),
          all(file.exists(file.path(here,'figures',c('multiyear_f1.png',
                                                    'precision_recall.png',
                                                    'yearly_monthly_demand.png')))))
cat('Verified 24 models, 153,792 predictions, four official file hashes,',
    '12 quality rows, metrics and figures.\n')
