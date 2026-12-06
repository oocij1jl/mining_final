#!/usr/bin/env Rscript
# R-only multiyear modeling. Run prepare_multiyear.R first.
args <- commandArgs(FALSE)
here <- normalizePath(dirname(sub('^--file=', '', args[grepl('^--file=', args)][1])))
root <- normalizePath(file.path(here, '../../..'))
old <- file.path(root, 'analysis/experiments/classification_improvement')
.libPaths(c(file.path(old, '.Rlibrary'), file.path(root, 'analysis/.Rlibrary'), .libPaths()))
need <- c('dplyr', 'ggplot2', 'ranger', 'xgboost', 'jsonlite', 'Matrix')
missing_packages <- need[!vapply(need, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing_packages)) stop('Required R packages missing: ', paste(missing_packages, collapse = ', '))
suppressPackageStartupMessages({library(dplyr); library(ggplot2); library(ranger)})
set.seed(20261206)
dir.create(file.path(here, 'figures'), showWarnings = FALSE)
check <- function(ok, msg) if (!isTRUE(ok)) stop(msg, call. = FALSE)
save_csv <- function(x, name) write.csv(x, file.path(here, name), row.names = FALSE,
                                         na = 'NA', fileEncoding = 'UTF-8')

# Original Q4 label definition and 2025 training-membership decision are replayed.
recipes <- jsonlite::fromJSON(file.path(old, 'recipes.json'))
thresholds <- jsonlite::fromJSON(file.path(old, 'selected_thresholds.json'))
p25 <- read.csv(file.path(root, 'data/processed/exit_on_subway_ready_v2.csv'),
                fileEncoding = 'UTF-8-BOM')
membership <- read.csv(file.path(root, 'analysis/tables/row_membership.csv'))
hist <- readRDS(file.path(here, 'intermediate/historical_hourly.rds'))
p25$station_line <- paste(p25$line, p25$station_name, sep = ' | ')
p25$row_id <- paste(p25$date, p25$hour, p25$line, p25$station_code, sep = '|')
p25 <- left_join(p25, select(membership, row_id, exclusion_reason), by = 'row_id')
check(nrow(p25) == 26280 && !anyDuplicated(p25$row_id) &&
        all(table(p25$date) == 72), '2025 데이터 행이 변경됨')
check(all(hist$station_line %in% unique(p25$station_line)), '과거 역 매핑 오류')
check(all(hist$hour %in% 6:23), '과거 시간대 오류')

cols <- c('date','hour','line','station_code','station_name','station_line',
          'boarding_count','year','month','day_of_week','is_weekend','is_holiday')
d <- bind_rows(hist[, cols], p25[, cols])
d <- arrange(d, date, hour, line, station_code)
d$row_id <- paste(d$date, d$hour, d$line, d$station_code, sep = '|')
check(!anyDuplicated(d$row_id), '연도 결합 후 중복 행')

# The baseline 2025 feature series starts in 2025, exactly as in the existing
# experiment. Historical series start in their own year. Every lag is prior-day.
lag_key <- function(date, line, code, hour, year)
  paste(date, line, code, hour, year, sep = '|')
keys <- with(d, lag_key(date, line, station_code, hour, year))
lagmat <- matrix(NA_real_, nrow(d), 28)
for (k in 1:28) {
  prior <- lag_key(as.character(as.Date(d$date) - k), d$line, d$station_code,
                   d$hour, d$year)
  lagmat[, k] <- d$boarding_count[match(prior, keys)]
}
for (k in c(1, 7)) d[[paste0('lag', k)]] <- lagmat[, k]
for (w in c(7, 28)) {
  x <- lagmat[, 1:w, drop = FALSE]
  full <- rowSums(!is.na(x)) == w
  d[[paste0('mean', w)]] <- ifelse(full, rowMeans(x, na.rm = TRUE), NA_real_)
  d[[paste0('sd', w)]] <- ifelse(full, apply(x, 1, sd, na.rm = TRUE), NA_real_)
}

train25_ids <- p25$row_id[p25$date <= '2025-09-30' &
                              p25$exclusion_reason == 'included']
qtrain <- filter(d, row_id %in% train25_ids)
check(nrow(qtrain) == 18864, '2025 기존 학습 대상 행 수 불일치')
q <- qtrain %>% group_by(station_line, day_of_week, hour) %>%
  summarise(q80 = quantile(boarding_count, .8, type = 7),
            n_qtrain = n(), .groups = 'drop')
check(nrow(q) == 504 && min(q$n_qtrain) >= 20, 'q80 기준 층 오류')
d <- left_join(d, q, by = c('station_line','day_of_week','hour'))
check(!anyNA(d$q80), '과거 연도에 q80 기준을 적용할 수 없음')
d$y <- as.integer(d$boarding_count > d$q80)
d$ratio1 <- d$lag1 / pmax(1, d$q80)
d$ratio7 <- d$lag7 / pmax(1, d$q80)
d$change <- (d$lag1 - d$lag7) / pmax(1, d$lag7)
for (f in c('lag1','lag7','mean7','mean28','sd7','sd28','ratio1','ratio7'))
  d[[paste0('log_', f)]] <- log1p(d[[f]])
d$change_signed_log <- sign(d$change) * log1p(abs(d$change))
d$month_sin <- sin(2 * pi * d$month / 12)
d$month_cos <- cos(2 * pi * d$month / 12)
for (f in c('station_line','day_of_week','hour'))
  d[[f]] <- factor(as.character(d[[f]]), levels = sort(unique(as.character(qtrain[[f]]))))
check(!anyNA(d$station_line) && !anyNA(d$hour) && !anyNA(d$day_of_week),
      '과거 연도 범주 수준 불일치')
eval <- filter(d, date >= '2025-10-01', date <= '2025-12-28')
check(nrow(eval) == 6408 && n_distinct(eval$date) == 89 &&
        all(complete.cases(eval[, c('lag1','lag7','mean7','mean28','sd7','sd28')])),
      '89일 동일 평가 코호트 오류')
original <- read.csv(file.path(old, 'tables/fold_labels.csv')) %>%
  filter(stage == 'q4', role == 'evaluation')
replay <- inner_join(eval, select(original, row_id, old_y = y, old_q80 = q80),
                     by = 'row_id')
check(nrow(replay) == 4752 && all(replay$y == replay$old_y) &&
        max(abs(replay$q80 - replay$old_q80)) < 1e-9,
      '기존 q80 라벨 재현 실패')
save_csv(q, 'fixed_2025_q80_thresholds.csv')

train25 <- filter(d, row_id %in% train25_ids)
train24 <- filter(d, year == 2024)
train23 <- filter(d, year == 2023)
train_sets <- list(A_2025 = train25,
                   B_2024_2025 = bind_rows(train24, train25),
                   C_2023_2024_2025 = bind_rows(train23, train24, train25))

# Characterize label shift and ridership distributions before fitting.
dist_rows <- bind_rows(
  mutate(filter(d,year < 2025),cohort=as.character(year)),
  mutate(filter(d,year == 2025),cohort='2025_full_descriptive'),
  mutate(filter(d,row_id %in% train25_ids),cohort='2025_train_included'))
dist <- dist_rows %>%
  group_by(cohort, year, station_line, month) %>%
  summarise(n = n(), days = n_distinct(date), mean_boarding = mean(boarding_count),
            median_boarding = median(boarding_count),
            variance_boarding = var(boarding_count),
            q90_boarding = unname(quantile(boarding_count, .9)),
            positive_rate_fixed_2025_q80 = mean(y), .groups = 'drop')
save_csv(dist, 'yearly_distribution_comparison.csv')
dist_summary <- dist_rows %>% group_by(cohort,year) %>%
  summarise(n=n(),days=n_distinct(date),mean_boarding=mean(boarding_count),
            median_boarding=median(boarding_count),variance_boarding=var(boarding_count),
            positive_rate_fixed_2025_q80=mean(y),.groups='drop')
save_csv(dist_summary, 'yearly_distribution_summary.csv')
labelshift <- bind_rows(train23, train24, train25) %>%
  group_by(year) %>% summarise(n = n(), days = n_distinct(date),
       mean_boarding = mean(boarding_count), median_boarding = median(boarding_count),
       variance_boarding = var(boarding_count), positive_rate = mean(y), .groups='drop')
save_csv(labelshift, 'yearly_label_shift.csv')

base <- c('station_line','day_of_week','hour','is_weekend','is_holiday')
history <- c(paste0('log_', c('lag1','lag7','mean7','mean28','sd7','sd28',
                              'ratio1','ratio7')), 'change_signed_log')
features <- c(base, history)
check(!any(features %in% c('boarding_count','y','date')), '당일 목표변수 유입')
prep_fit <- function(x, f) {
  n <- f[vapply(x[f], is.numeric, logical(1))]
  data.frame(variable = n,
             median = vapply(x[n], median, numeric(1), na.rm = TRUE),
             center = vapply(x[n], function(z) {z[is.na(z)] <- median(z, na.rm=TRUE);mean(z)}, numeric(1)),
             scale = vapply(x[n], function(z) {z[is.na(z)] <- median(z, na.rm=TRUE);
                       s <- sd(z);if(is.finite(s) && s > 0)s else 1}, numeric(1)))
}
prep_apply <- function(x, pp) {
  for (i in seq_len(nrow(pp))) {
    a <- pp[i, ]; v <- a$variable
    x[[v]][is.na(x[[v]])] <- a$median
    x[[v]] <- (x[[v]] - a$center) / a$scale
  }
  x
}

fit_predict <- function(tr, ev, algo, task = 'classification', f = features,
                        weight = NULL) {
  check(!anyNA(tr$y) && max(tr$date) < min(ev$date), '학습-평가 시간 분리 오류')
  if (is.null(weight)) weight <- rep(1, nrow(tr))
  pp <- prep_fit(tr, f)
  tr <- prep_apply(tr, pp); ev <- prep_apply(ev, pp)
  if (algo == 'ranger') {
    cfg <- recipes$ranger_A$cfg
    tr$target <- if (task == 'classification') factor(tr$y, levels=c(0,1))
                 else log1p(tr$boarding_count)
    model <- ranger(reformulate(f, response='target'), tr, num.trees=200,
                    max.depth=16, min.node.size=cfg$minnode,
                    mtry=if(cfg$mtry == 'sqrt') floor(sqrt(length(f))) else
                         max(1, floor(length(f)/2)),
                    probability=task == 'classification', case.weights=weight,
                    class.weights=if(task == 'classification') c(1,cfg$weight) else NULL,
                    respect.unordered.factors='order', num.threads=2, seed=20261206)
    p <- predict(model, ev, num.threads=2)$predictions
    if (task == 'classification') as.numeric(p[, '1']) else pmax(0, expm1(as.numeric(p)))
  } else {
    cfg <- recipes$xgboost_A$cfg
    mf <- reformulate(f)
    mx <- model.matrix(mf, tr)
    keep <- colnames(mx) != '(Intercept)'
    cn <- colnames(mx)[keep]
    mx <- mx[, keep, drop=FALSE]
    me <- model.matrix(mf, ev)[, cn, drop=FALSE]
    target <- if(task == 'classification') tr$y else log1p(tr$boarding_count)
    fit <- xgboost::xgb.train(params=list(
        objective=if(task == 'classification') 'binary:logistic' else 'reg:squarederror',
        eval_metric=if(task == 'classification') 'logloss' else 'rmse',
        tree_method='hist', max_depth=cfg$depth, eta=cfg$eta,
        min_child_weight=cfg$child, subsample=cfg$subsample,
        colsample_bytree=cfg$colsample, alpha=cfg$alpha, lambda=cfg$lambda,
        scale_pos_weight=if(task == 'classification') cfg$weight else 1,
        nthread=2, seed=20261206),
        data=xgboost::xgb.DMatrix(Matrix::Matrix(mx, sparse=TRUE),
                                  label=target, weight=weight),
        nrounds=cfg$rounds, verbose=0)
    p <- as.numeric(predict(fit, xgboost::xgb.DMatrix(Matrix::Matrix(me,sparse=TRUE))))
    if (task == 'classification') p else pmax(0, expm1(p))
  }
}

metrics <- function(y, s, z) {
  check(length(y)==length(s) && length(s)==length(z) && all(is.finite(s)),
        '예측값 오류')
  tp <- sum(z == 1 & y == 1); fp <- sum(z == 1 & y == 0)
  fn <- sum(z == 0 & y == 1); tn <- sum(z == 0 & y == 0)
  auc <- (sum(rank(s)[y == 1]) - sum(y)*(sum(y)+1)/2)/(sum(y)*sum(1-y))
  a <- data.frame(s=s,y=y) %>% group_by(s) %>%
       summarise(pos=sum(y), n=n(), .groups='drop') %>% arrange(desc(s))
  ap <- sum(cumsum(a$pos)/cumsum(a$n)*a$pos/sum(y))
  data.frame(Accuracy=(tp+tn)/length(y),
      Precision=if(tp+fp>0) tp/(tp+fp) else NA_real_,
      Recall=tp/(tp+fn), F1=if(2*tp+fp+fn>0) 2*tp/(2*tp+fp+fn) else NA_real_,
      BalancedAccuracy=(tp/(tp+fn)+tn/(tn+fp))/2,
      ROC_AUC=auc, AveragePrecision=ap,
      TP=tp, FP=fp, FN=fn, TN=tn,
      positive_rate=mean(y), predicted_positive_rate=mean(z), n=length(y))
}
scores <- list(); predictions <- list(); fitlog <- list()
run <- function(set_id, algo, task='classification', variant='base') {
  tr <- train_sets[[set_id]]
  f <- features
  if (variant == 'season') f <- c(f, 'month_sin','month_cos')
  if (variant == 'year') f <- c(f, 'year')
  weight <- if (variant == 'recent_weighted')
    c('2023'=.25,'2024'=.5,'2025'=1)[as.character(tr$year)] else rep(1,nrow(tr))
  t0 <- proc.time()[3]
  p <- fit_predict(tr, eval, algo, task, f, weight)
  duration <- proc.time()[3] - t0
  threshold <- if (task == 'classification')
    thresholds[[paste0(if(algo=='ranger')'ranger' else 'xgboost','_A')]]$threshold else NA_real_
  z <- if(task == 'classification') as.integer(p >= threshold)
       else as.integer(p > eval$q80)
  ranking_score <- if(task == 'classification') p else p / pmax(1, eval$q80)
  m <- metrics(eval$y, ranking_score, z)
  id <- paste(set_id, algo, task, variant, sep='__')
  scores[[length(scores)+1]] <<- cbind(data.frame(model=id, training=set_id,
      algorithm=algo, task=task, variant=variant, n_train=nrow(tr),
      n_train_days=n_distinct(tr$date), train_years=paste(sort(unique(tr$year)),collapse=';'),
      threshold=threshold, rule=if(task=='classification')'fixed_2025_July_probability' else 'predicted_count_gt_fixed_q80'), m,
      MAE=if(task=='regression')mean(abs(p-eval$boarding_count))else NA_real_,
      RMSE=if(task=='regression')sqrt(mean((p-eval$boarding_count)^2))else NA_real_)
  predictions[[length(predictions)+1]] <<- data.frame(model=id,row_id=eval$row_id,
      date=eval$date,actual=eval$y,probability_or_ratio=ranking_score,
      predicted_label=z,actual_count=eval$boarding_count,q80=eval$q80,
      predicted_count=if(task=='regression')p else NA_real_)
  fitlog[[length(fitlog)+1]] <<- data.frame(model=id, features=paste(f,collapse=';'),
      weight_rule=if(variant=='recent_weighted')'2023:.25;2024:.5;2025:1'else'unit',
      seed=20261206, fit_seconds=duration, R_version=R.version.string)
  cat(id, 'Accuracy', round(m$Accuracy,4), 'Recall',round(m$Recall,4),
      'Precision',round(m$Precision,4), 'F1',round(m$F1,4),
      'seconds',round(duration,1),'\n');flush.console()
}

# Main 3x4 comparison changes only the training period; thresholds stay fixed.
for (s in names(train_sets)) for (algo in c('xgboost','ranger'))
  for (task in c('classification','regression')) run(s,algo,task)
# Predeclared sensitivity checks. Their Q4 scores are descriptive, not tuning.
for (s in names(train_sets)[-1]) for (algo in c('xgboost','ranger'))
  for (variant in c('season','year','recent_weighted'))
    run(s,algo,'classification',variant)

comparison <- bind_rows(scores)
check(nrow(comparison)==24 && all(comparison$n==6408) &&
        all(comparison$positive_rate==comparison$positive_rate[1]),
      '모델별 평가 표본 불일치')
save_csv(comparison, 'multiyear_model_comparison.csv')
save_csv(bind_rows(predictions), 'multiyear_predictions.csv')
save_csv(bind_rows(fitlog), 'model_fit_audit.csv')

# A paired-score effect table avoids mixing the best Accuracy and best F1 model.
main <- filter(comparison, variant=='base')
base_scores <- select(filter(main,training=='A_2025'), algorithm,task,
                      A_Accuracy=Accuracy,A_Precision=Precision,A_Recall=Recall,
                      A_F1=F1,A_ROC_AUC=ROC_AUC,A_AP=AveragePrecision)
deltas <- left_join(filter(main,training!='A_2025'),base_scores,
                    by=c('algorithm','task')) %>%
  mutate(delta_Accuracy=Accuracy-A_Accuracy,delta_Precision=Precision-A_Precision,
         delta_Recall=Recall-A_Recall,delta_F1=F1-A_F1,
         delta_ROC_AUC=ROC_AUC-A_ROC_AUC,delta_AP=AveragePrecision-A_AP)
save_csv(deltas, 'paired_training_effects.csv')

plot <- ggplot(main, aes(training, F1, color=algorithm,
                         group=interaction(algorithm,task),linetype=task))+
  geom_line(linewidth=.7)+geom_point(size=2.5)+
  scale_y_continuous(limits=c(0,1))+theme_minimal(base_size=12)+
  labs(x='Training years',y='F1 on identical 2025 Q4 rows',
       title='Historical training and high-demand detection')+
  theme(axis.text.x=element_text(angle=20,hjust=1))
ggsave(file.path(here,'figures','multiyear_f1.png'),plot,width=9,height=5,dpi=150)
plot2 <- ggplot(main,aes(Recall,Precision,color=training,shape=algorithm))+
  geom_point(size=3)+facet_wrap(~task)+theme_minimal(base_size=12)+
  geom_vline(xintercept=.7,linetype='dashed',color='grey60')+
  geom_hline(yintercept=.8,linetype='dashed',color='grey60')+
  labs(title='Precision and recall on 6,408 identical observations')
ggsave(file.path(here,'figures','precision_recall.png'),plot2,width=9,height=5,dpi=150)
plot3 <- ggplot(dist,aes(month,mean_boarding,color=cohort,group=cohort))+
  geom_line()+geom_point(size=1.2)+facet_wrap(~station_line,scales='free_y')+
  theme_minimal(base_size=11)+scale_x_continuous(breaks=1:12)+
  labs(x='Month',y='Mean hourly boardings',title='Observed annual demand distribution')
ggsave(file.path(here,'figures','yearly_monthly_demand.png'),plot3,width=10,height=6,dpi=150)
cat('Completed:',nrow(comparison),'models on',nrow(eval),'shared Q4 rows.\n')
