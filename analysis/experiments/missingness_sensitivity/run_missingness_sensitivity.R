#!/usr/bin/env Rscript
# Exploratory, previously seen Q4 evaluation. Reuses saved models and thresholds.
args <- commandArgs(FALSE)
script <- sub('^--file=', '', args[grepl('^--file=', args)][1])
OUT <- normalizePath(dirname(script))
ROOT <- normalizePath(file.path(OUT, '../../..'))
OLD <- file.path(ROOT, 'analysis/experiments/classification_improvement')
.libPaths(c(file.path(OLD, '.Rlibrary'), file.path(ROOT, 'analysis/.Rlibrary'), .libPaths()))
need <- c('dplyr', 'ggplot2', 'jsonlite', 'ranger', 'xgboost')
missing <- need[!vapply(need, requireNamespace, logical(1), quietly=TRUE)]
if (length(missing)) stop('Required installed R packages missing: ', paste(missing, collapse=', '))
suppressPackageStartupMessages({library(dplyr); library(ggplot2); library(xgboost); library(ranger)})
options(stringsAsFactors=FALSE)
dir.create(file.path(OUT, 'figures'), showWarnings=FALSE)
write_table <- function(x, name) {
  x <- as.data.frame(x)
  for (k in names(x)) if (is.double(x[[k]])) x[[k]] <- ifelse(is.na(x[[k]]), NA_character_, sprintf('%.17g', x[[k]]))
  write.csv(x, file.path(OUT, paste0(name, '.csv')), row.names=FALSE, na='NA', fileEncoding='UTF-8')
}
assert <- function(ok, msg) if (!isTRUE(ok)) stop(msg)

raw <- read.csv(file.path(ROOT, 'data/processed/exit_on_subway_ready_v2.csv'), fileEncoding='UTF-8-BOM')
source_subway <- read.csv(file.path(ROOT, 'data/processed/subway_hourly.csv'), fileEncoding='UTF-8-BOM')
mem <- read.csv(file.path(ROOT, 'analysis/tables/row_membership.csv'))
concert <- read.csv(file.path(ROOT, 'data/processed/concerts_daily_enhanced.csv'), fileEncoding='UTF-8-BOM')
previous <- read.csv(file.path(OLD, 'tables/predictions.csv'))
thresholds <- jsonlite::fromJSON(file.path(OLD, 'selected_thresholds.json'))
assert(!anyDuplicated(raw[c('date','hour','line','station_code')]), 'Duplicate processed observation keys')
assert(!anyDuplicated(mem$row_id), 'Duplicate membership keys')
raw <- raw %>% mutate(row_id=paste(date,hour,line,station_code,sep='|'),
                       station_line=paste(line,station_name,sep=' | ')) %>%
  arrange(date,hour,line,station_code)
assert(nrow(raw)==26280 && all(table(raw$date)==72), 'Unexpected processed daily subway coverage')

# Reproduce exact 1--28 day features from ALL daily observations, including excluded days.
key <- function(date,line,station,hour) paste(date,line,station,hour,sep='|')
keys <- with(raw,key(date,line,station_code,hour))
mat <- matrix(NA_real_,nrow(raw),28)
for (k in 1:28) {
  ix <- match(key(as.Date(raw$date)-k,raw$line,raw$station_code,raw$hour),keys)
  mat[,k] <- raw$boarding_count[ix]
}
raw$lag1 <- mat[,1]; raw$lag7 <- mat[,7]
for (w in c(7,28)) {
  z <- mat[,1:w,drop=FALSE]
  complete <- rowSums(!is.na(z))==w
  raw[[paste0('mean',w)]] <- ifelse(complete,rowMeans(z),NA_real_)
  raw[[paste0('sd',w)]] <- ifelse(complete,apply(z,1,sd),NA_real_)
}
ix <- match(key(as.Date(raw$date)-1,raw$line,raw$station_code,raw$hour),keys)
raw$temp_lag1 <- raw$sdot_temp_c_median_1km[ix]
raw$humidity_lag1 <- raw$sdot_humidity_pct_median_1km[ix]
raw <- raw %>% left_join(select(mem,row_id,exclusion_reason),by='row_id')
assert(!anyNA(raw$exclusion_reason), 'Unmatched membership')

train <- raw %>% filter(date<='2025-09-30',exclusion_reason=='included')
q <- train %>% group_by(station_line,day_of_week,hour) %>%
  summarise(q80=quantile(boarding_count,.8,type=7),.groups='drop')
ev <- raw %>% filter(date>='2025-10-01',date<='2025-12-28') %>%
  left_join(q,by=c('station_line','day_of_week','hour')) %>%
  mutate(actual=as.integer(boarding_count>q80),
         ratio1=lag1/pmax(1,q80),ratio7=lag7/pmax(1,q80),
         change=(lag1-lag7)/pmax(1,lag7),
         cohort=ifelse(exclusion_reason=='included','original_66','excluded_23'),
         month=as.integer(month))
for (f in c('lag1','lag7','mean7','mean28','sd7','sd28','ratio1','ratio7'))
  ev[[paste0('log_',f)]] <- log1p(ev[[f]])
ev$change_signed_log <- sign(ev$change)*log1p(abs(ev$change))
for (f in c('station_line','day_of_week','hour'))
  ev[[f]] <- factor(as.character(ev[[f]]),levels=sort(unique(as.character(train[[f]]))))
assert(nrow(ev)==89*72 && n_distinct(ev$date)==89 && !anyNA(ev$actual), 'Incomplete Q4 labels')
assert(sum(ev$cohort=='original_66')==66*72 && sum(ev$cohort=='excluded_23')==23*72,
       'Unexpected 66/23 split')
assert(all(complete.cases(ev[c('lag1','lag7','mean7','mean28','sd7','sd28')])),
       'Missing historical demand features in Q4')

apply_prep <- function(x,pp) {
  for (i in seq_len(nrow(pp))) {
    a <- pp[i,]
    x[[a$variable]][is.na(x[[a$variable]])] <- a$median
    x[[a$variable]] <- (x[[a$variable]]-a$center)/a$scale
  }
  x
}
predict_saved <- function(id,x) {
  b <- readRDS(file.path(OLD,'models',paste0('q4__',id,'.rds')))
  x <- apply_prep(x,b$prep)
  if (b$config$algo=='xgboost') {
    mm <- model.matrix(b$matrix_formula,x)
    mm <- mm[,b$matrix_cols,drop=FALSE]
    as.numeric(predict(b$fit,xgboost::xgb.DMatrix(mm)))
  } else if (b$config$algo=='ranger') {
    as.numeric(predict(b$fit,x,num.threads=2)$predictions[,'1'])
  } else stop('Unexpected algorithm ',b$config$algo)
}

# A/B can score all 89 dates. C is limited to the original confirmed-event cohort.
ids <- c('xgboost_A','ranger_A','xgboost_B','ranger_B','xgboost_C','ranger_C')
pred <- lapply(ids,function(id) {
  g <- substr(id,nchar(id),nchar(id))
  x <- if (g=='C') ev %>% filter(cohort=='original_66') else ev
  x$probability <- predict_saved(id,x)
  x$experiment <- id
  x$threshold <- thresholds[[id]]$threshold
  x %>% select(row_id,date,month,experiment,threshold,actual,probability,
               cohort,exclusion_reason,temp_lag1,humidity_lag1,
               sdot_temp_c_median_1km,sdot_humidity_pct_median_1km,
               concert_count_is_lower_bound,api675_observed)
}) %>% bind_rows()
assert(all(is.finite(pred$probability) & pred$probability>=0 & pred$probability<=1),
       'Invalid saved-model probabilities')
replay <- pred %>% filter(cohort=='original_66') %>%
  inner_join(previous %>% filter(stage=='q4',experiment %in% ids) %>%
               select(row_id,experiment,old_actual=actual,old_probability=probability),
             by=c('row_id','experiment'))
assert(nrow(replay)==6*4752 && all(replay$actual==replay$old_actual) &&
         max(abs(replay$probability-replay$old_probability))<1e-10,
       'Saved models did not exactly replay the original Q4 evaluation')

metric <- function(d) {
  y <- d$actual; p <- d$probability; z <- p>=d$threshold
  tp <- sum(z & y==1); fp <- sum(z & y==0)
  fn <- sum(!z & y==1); tn <- sum(!z & y==0)
  auc <- if (length(unique(y))==2) (sum(rank(p)[y==1])-sum(y)*(sum(y)+1)/2)/(sum(y)*sum(1-y)) else NA_real_
  ap <- NA_real_
  if (sum(y)>0) {
    a <- data.frame(p=p,y=y) %>% group_by(p) %>% summarise(pos=sum(y),n=n(),.groups='drop') %>% arrange(desc(p))
    ap <- sum(cumsum(a$pos)/cumsum(a$n)*a$pos/sum(y))
  }
  data.frame(days=n_distinct(d$date),n=nrow(d),positives=sum(y),prevalence=mean(y),
             predicted_positives=tp+fp,TP=tp,FP=fp,FN=fn,TN=tn,
             Accuracy=(tp+tn)/length(y),
             Precision=if (tp+fp>0) tp/(tp+fp) else NA_real_,
             Recall=if (tp+fn>0) tp/(tp+fn) else NA_real_,
             F1=if (2*tp+fp+fn>0) 2*tp/(2*tp+fp+fn) else NA_real_,
             ROC_AUC=auc,AveragePrecision=ap)
}
score_by <- function(d,vars) d %>% group_by(across(all_of(vars))) %>% group_modify(~metric(.x)) %>% ungroup()

# Exact date inventory and monthly source-observation denominators.
days <- ev %>% group_by(date,month,cohort,exclusion_reason) %>%
  summarise(subway_rows=n(),boarding_nonmissing=sum(!is.na(boarding_count)),
            historical_demand_complete=sum(complete.cases(pick(lag1,lag7,mean7,mean28,sd7,sd28))),
            api675_temp_missing=sum(is.na(temperature_c_675)),
            api675_humidity_missing=sum(is.na(humidity_pct_675)),
            same_day_sdot_temp_missing=sum(is.na(sdot_temp_c_median_1km)),
            same_day_sdot_humidity_missing=sum(is.na(sdot_humidity_pct_median_1km)),
            prior_day_sdot_temp_missing=sum(is.na(temp_lag1)),
            prior_day_sdot_humidity_missing=sum(is.na(humidity_lag1)),
            api675_model_hours_observed=n_distinct(hour[api675_observed==1]),.groups='drop') %>%
  left_join(concert %>% select(date,concert_status_enhanced,hours_observed_675,
                               official_schedule_conflict,concert_count_is_lower_bound),by='date') %>%
  mutate(reason_category=case_when(exclusion_reason=='included'~'included',
                                   exclusion_reason=='concert_unknown'~'concert_information_missing',
                                   exclusion_reason=='official_schedule_conflict'~'data_conflict',
                                   TRUE~'other'))
assert(nrow(days)==89 && all(days$subway_rows==72) && all(days$boarding_nonmissing==72),
       'Unexpected Q4 source observation count')
assert(sum(days$reason_category=='concert_information_missing')==21 &&
         sum(days$reason_category=='data_conflict')==2, 'Unexpected exclusion reasons')
source_q4 <- source_subway %>% filter(date>='2025-10-01',date<='2025-12-28')
source_q4$key <- paste(source_q4$date,source_q4$hour,source_q4$line,source_q4$station_code,sep='|')
source_q4 <- source_q4 %>% filter(key %in% ev$row_id)
assert(nrow(source_q4)==89*72 && !anyNA(source_q4$boarding_count) &&
         setequal(source_q4$key,ev$row_id) &&
         all(source_q4$boarding_count[match(ev$row_id,source_q4$key)]==ev$boarding_count),
       'Original subway extract does not match Q4 processed rows')
write_table(days %>% filter(cohort=='excluded_23') %>%
              select(date,month,reason_category,exclusion_reason,concert_status_enhanced,
                     official_schedule_conflict,hours_observed_675,api675_model_hours_observed,
                     subway_rows,boarding_nonmissing,historical_demand_complete,
                     same_day_sdot_temp_missing,same_day_sdot_humidity_missing,
                     prior_day_sdot_temp_missing,prior_day_sdot_humidity_missing), 'excluded_dates')
monthly_obs <- days %>% group_by(month) %>% summarise(
  calendar_days=n(),source_subway_observed_days=sum(subway_rows==72 & boarding_nonmissing==72),
  source_subway_observed_rows=sum(boarding_nonmissing),source_subway_expected_rows=n()*72,
  source_subway_observation_rate=source_subway_observed_rows/source_subway_expected_rows,
  api675_temp_missing_rows=sum(api675_temp_missing),
  api675_temp_missing_rate=api675_temp_missing_rows/source_subway_expected_rows,
  api675_humidity_missing_rows=sum(api675_humidity_missing),
  api675_humidity_missing_rate=api675_humidity_missing_rows/source_subway_expected_rows,
  same_day_sdot_temp_missing_rows=sum(same_day_sdot_temp_missing),
  same_day_sdot_temp_missing_rate=same_day_sdot_temp_missing_rows/source_subway_expected_rows,
  same_day_sdot_humidity_missing_rows=sum(same_day_sdot_humidity_missing),
  same_day_sdot_humidity_missing_rate=same_day_sdot_humidity_missing_rows/source_subway_expected_rows,
  prior_day_sdot_temp_missing_rows=sum(prior_day_sdot_temp_missing),
  prior_day_sdot_temp_missing_rate=prior_day_sdot_temp_missing_rows/source_subway_expected_rows,
  prior_day_sdot_humidity_missing_rows=sum(prior_day_sdot_humidity_missing),
  prior_day_sdot_humidity_missing_rate=prior_day_sdot_humidity_missing_rows/source_subway_expected_rows,
  api675_observed_hours=sum(hours_observed_675,na.rm=TRUE),
  api675_expected_hours=n()*24,api675_observation_rate=api675_observed_hours/api675_expected_hours,
  concert_unknown_days=sum(reason_category=='concert_information_missing'),
  schedule_conflict_days=sum(reason_category=='data_conflict'),
  excluded_days=sum(cohort=='excluded_23'),evaluation_days=sum(cohort=='original_66'),.groups='drop')
write_table(monthly_obs,'monthly_observation')
dec_full <- raw %>% filter(date>='2025-12-01',date<='2025-12-31')
dec_api <- concert %>% filter(date>='2025-12-01',date<='2025-12-31')
assert(n_distinct(dec_full$date)==31 && nrow(dec_full)==31*72, 'Incomplete full December source scope')
full_december <- data.frame(month=12,calendar_days=31,source_subway_observed_rows=sum(!is.na(dec_full$boarding_count)),
  source_subway_expected_rows=31*72,
  sdot_temp_missing_rows=sum(is.na(dec_full$sdot_temp_c_median_1km)),
  sdot_humidity_missing_rows=sum(is.na(dec_full$sdot_humidity_pct_median_1km)),
  api675_observed_hours=sum(dec_api$hours_observed_675),api675_expected_hours=31*24,
  concert_unknown_days=sum(dec_api$concert_status_enhanced=='unknown_partial_coverage'),
  outside_evaluation_window_days=3)
write_table(full_december,'full_december_source_context')

# The required monthly performance for each A model, on original, excluded, and expanded cohorts.
a <- pred %>% filter(experiment %in% c('xgboost_A','ranger_A'))
monthly_a <- bind_rows(
  score_by(a,c('experiment','month','cohort')),
  score_by(a %>% mutate(cohort='expanded_89'),c('experiment','month','cohort')))
write_table(monthly_a,'monthly_performance')
pooled_a <- bind_rows(score_by(a,c('experiment','cohort')),
                      score_by(a %>% mutate(cohort='expanded_89'),c('experiment','cohort')))
write_table(pooled_a,'cohort_performance')

# A/B/C same-row comparison uses exactly the 66-day original cohort for each recipe.
abc <- pred %>% filter(cohort=='original_66')
abc_comparison <- bind_rows(score_by(abc,c('experiment','month')) %>% mutate(period='monthly'),
                            score_by(abc,c('experiment')) %>% mutate(month=NA_integer_,period='pooled')) %>%
  mutate(group=substr(experiment,nchar(experiment),nchar(experiment)),
         algorithm=ifelse(startsWith(experiment,'xgboost'),'XGBoost','Random Forest')) %>%
  select(period,month,algorithm,group,everything())
write_table(abc_comparison,'abc_same_rows_performance')
ab_expanded <- score_by(pred %>% filter(experiment %in% c('xgboost_A','ranger_A','xgboost_B','ranger_B')),
                        c('experiment'))
write_table(ab_expanded,'ab_same_89_days_performance')

# Stratify B by exact predictor availability; C by event provenance and API coverage.
strat <- pred %>% mutate(
  weather_status=ifelse(!is.na(temp_lag1)&!is.na(humidity_lag1),
                        'prior_day_weather_complete','prior_day_weather_missing'),
  event_status=ifelse(concert_count_is_lower_bound==1,'concert_count_lower_bound','concert_count_confirmed')) %>%
  left_join(days %>% select(date,hours_observed_675),by='date') %>%
  mutate(api_status=ifelse(hours_observed_675==24,'API675_full_24h','API675_partial'))
strat_results <- bind_rows(
  score_by(strat %>% filter(grepl('_B$',experiment)) %>% mutate(stratum_type='weather',stratum=weather_status),c('experiment','cohort','stratum_type','stratum')),
  score_by(strat %>% filter(grepl('_B$',experiment)) %>% mutate(cohort='expanded_89',stratum_type='weather',stratum=weather_status),c('experiment','cohort','stratum_type','stratum')),
  score_by(strat %>% filter(grepl('_C$',experiment)) %>% mutate(stratum_type='concert_provenance',stratum=event_status),c('experiment','cohort','stratum_type','stratum')))
write_table(strat_results,'bc_observation_strata')

# Exact additive decomposition of pooled accuracy and prevalence changes by month.
decomp <- lapply(c('xgboost_A','ranger_A'),function(id) {
  mi <- monthly_a %>% filter(experiment==id,cohort=='original_66') %>% arrange(month)
  ma <- monthly_a %>% filter(experiment==id,cohort=='expanded_89') %>% arrange(month)
  wi <- mi$n/sum(mi$n); wa <- ma$n/sum(ma$n)
  data.frame(experiment=id,metric=c('Accuracy','prevalence'),
    original_66=c(sum(wi*mi$Accuracy),sum(wi*mi$prevalence)),
    expanded_89=c(sum(wa*ma$Accuracy),sum(wa*ma$prevalence)),
    total_change=c(sum(wa*ma$Accuracy)-sum(wi*mi$Accuracy),
                   sum(wa*ma$prevalence)-sum(wi*mi$prevalence)),
    month_composition_effect=c(sum((wa-wi)*mi$Accuracy),sum((wa-wi)*mi$prevalence)),
    within_month_selection_effect=c(sum(wa*(ma$Accuracy-mi$Accuracy)),
                                    sum(wa*(ma$prevalence-mi$prevalence))))
}) %>% bind_rows()
assert(max(abs(decomp$total_change-decomp$month_composition_effect-decomp$within_month_selection_effect))<1e-12,
       'Decomposition does not sum')
write_table(decomp,'composition_decomposition')

fig <- monthly_a %>% filter(cohort %in% c('original_66','expanded_89')) %>%
  mutate(model=ifelse(experiment=='xgboost_A','XGBoost A','Random Forest A'),
         cohort=factor(cohort,levels=c('original_66','expanded_89'),
                       labels=c('Original 66 days','Expanded 89 days')))
p <- ggplot(fig,aes(x=factor(month,levels=10:12,labels=c('Oct','Nov','Dec')),y=F1,
                    colour=cohort,group=cohort))+
  geom_line(linewidth=.8)+geom_point(size=2.5)+
  facet_wrap(~model)+scale_y_continuous(limits=c(0,1),breaks=seq(0,1,.2))+
  labs(x='2025 month',y='F1 at fixed threshold',colour='Evaluation cohort',
       title='Q4 evaluation changes when valid subway days are restored',
       subtitle='Saved models, original q80 labels and thresholds; exploratory previously seen period')+
  theme_minimal(base_size=12)+theme(legend.position='bottom')
ggsave(file.path(OUT,'figures/monthly_f1_comparison.png'),p,width=9,height=5,dpi=180)
p2data <- monthly_a %>% filter(experiment=='xgboost_A') %>%
  mutate(cohort=factor(cohort,levels=c('original_66','excluded_23','expanded_89'),
                       labels=c('Original 66 days','Excluded 23 days','Expanded 89 days')))
p2 <- ggplot(p2data,
             aes(x=factor(month,levels=10:12,labels=c('Oct','Nov','Dec')),y=prevalence,fill=cohort))+
  geom_col(position='dodge')+scale_y_continuous(labels=scales::percent_format(accuracy=1))+
  labs(x='2025 month',y='High-demand rate',fill='Evaluation cohort',
       title='Outcome mix differs between included and excluded dates',
       subtitle='October excluded cohort contains one date; December ends on 28 Dec')+
  theme_minimal(base_size=12)+theme(legend.position='bottom')
ggsave(file.path(OUT,'figures/monthly_prevalence_comparison.png'),p2,width=8,height=5,dpi=180)

fmt <- function(x,d=1) ifelse(is.na(x),'NA',sprintf(paste0('%.',d,'f'),100*x))
md_table <- function(x) {
  h <- paste0('| ',paste(names(x),collapse=' | '),' |')
  s <- paste0('| ',paste(rep('---',ncol(x)),collapse=' | '),' |')
  r <- apply(x,1,function(a)paste0('| ',paste(a,collapse=' | '),' |'))
  paste(c(h,s,r),collapse='\n')
}
obs_view <- monthly_obs %>% transmute(month,days=calendar_days,
  subway=paste0(source_subway_observed_rows,'/',source_subway_expected_rows),
  `S-DoT temp missing`=fmt(same_day_sdot_temp_missing_rate),
  `S-DoT humidity missing`=fmt(same_day_sdot_humidity_missing_rate),
  `API 675 observed hours`=paste0(api675_observed_hours,'/',api675_expected_hours),
  `Concert unknown days`=concert_unknown_days,`Conflict days`=schedule_conflict_days,
  `Excluded days`=excluded_days)
weather_view <- monthly_obs %>% transmute(month,
  `API 675 temp missing`=fmt(api675_temp_missing_rate),
  `API 675 humidity missing`=fmt(api675_humidity_missing_rate),
  `Same-day S-DoT temp missing`=fmt(same_day_sdot_temp_missing_rate),
  `Same-day S-DoT humidity missing`=fmt(same_day_sdot_humidity_missing_rate),
  `Prior-day S-DoT temp missing`=fmt(prior_day_sdot_temp_missing_rate),
  `Prior-day S-DoT humidity missing`=fmt(prior_day_sdot_humidity_missing_rate))
monthly_view <- monthly_a %>% filter(cohort %in% c('original_66','expanded_89')) %>%
  transmute(model=experiment,month,cohort,days,n,prevalence=fmt(prevalence),
            Accuracy=fmt(Accuracy),Precision=fmt(Precision),Recall=fmt(Recall),F1=fmt(F1),
            ROC_AUC=fmt(ROC_AUC),AveragePrecision=fmt(AveragePrecision))
pooled_view <- pooled_a %>% transmute(model=experiment,cohort,days,n,prevalence=fmt(prevalence),
            Accuracy=fmt(Accuracy),Precision=fmt(Precision),Recall=fmt(Recall),F1=fmt(F1),
            ROC_AUC=fmt(ROC_AUC),AveragePrecision=fmt(AveragePrecision))
abc_view <- abc_comparison %>% filter(period=='pooled') %>%
  transmute(model=experiment,n,Accuracy=fmt(Accuracy),Precision=fmt(Precision),Recall=fmt(Recall),
            F1=fmt(F1),ROC_AUC=fmt(ROC_AUC),AveragePrecision=fmt(AveragePrecision))
strat_view <- strat_results %>% transmute(model=experiment,cohort,stratum_type,stratum,days,n,
  prevalence=fmt(prevalence),Accuracy=fmt(Accuracy),F1=fmt(F1),
  ROC_AUC=fmt(ROC_AUC),AveragePrecision=fmt(AveragePrecision))
ab_view <- ab_expanded %>% transmute(model=experiment,days,n,Accuracy=fmt(Accuracy),
  Precision=fmt(Precision),Recall=fmt(Recall),F1=fmt(F1),
  ROC_AUC=fmt(ROC_AUC),AveragePrecision=fmt(AveragePrecision))
dec_view <- decomp %>% transmute(model=experiment,metric,
  original_66=fmt(original_66,2),expanded_89=fmt(expanded_89,2),
  total_change_pp=fmt(total_change,2),month_composition_pp=fmt(month_composition_effect,2),
  within_month_selection_pp=fmt(within_month_selection_effect,2))
top <- pooled_a %>% filter(experiment=='xgboost_A',cohort %in% c('original_66','expanded_89')) %>% arrange(cohort)
delta <- top$Accuracy[top$cohort=='expanded_89']-top$Accuracy[top$cohort=='original_66']
delta_f1 <- top$F1[top$cohort=='expanded_89']-top$F1[top$cohort=='original_66']
unknown <- sum(days$reason_category=='concert_information_missing')
conflict <- sum(days$reason_category=='data_conflict')
lines <- c(
  '# EXIT ON Q4 결측·평가표본 민감도 분석',
  '',
  '**판정:** 2025년 10월 1일~12월 28일의 89일 중 기존 평가는 66일만 사용했다. 빠진 23일은 지하철 원본 승차량과 과거 수요 특징이 모두 존재하며, 제외 사유는 공연정보 미확정 21일과 공식 일정 충돌 2일이다. 따라서 평가표본 선택이 성능에 미친 영향은 저장된 A 모델의 89일 재평가로 정량 확인할 수 있다. 이 기간은 기존에 확인된 평가자료이므로 아래 수치는 모두 **탐색적 민감도 분석**이며 독립 검증 성능이 아니다.',
  '',
  paste0('XGBoost A의 66일→89일 Accuracy 변화는 ',fmt(delta,2),'%p, F1 변화는 ',fmt(delta_f1,2),'%p이다. 모델·고수요 기준·확률 임계값은 그대로 유지했다. 월 구성 변화와 월 내 표본 선택 기여는 아래 분해표에 제시했다.'),
  '',
  '## 자료 관측·제외 현황',
  '',
  '아래 표의 12월은 평가기간 종료일인 12월 28일까지다. 지하철 원본 관측률의 분모는 대상일×4개 역·노선×18시간이다. S-DoT 결측률은 같은 행 기준이며, API 675 관측률의 분모는 대상일×24시간이다. 이 지표는 서로 다른 자료원의 관측률이다.',
  '',md_table(obs_view),'',
  '기상변수 결측률(%, 각 월의 72행×일수 기준)은 다음과 같다. B/C의 실제 기상 입력은 전날 S-DoT 두 변수다. API 675 강수량의 빈칸은 관측 누락과 무강수 기록을 구분할 수 없어 이 표의 결측률에 섞지 않았다.',
  '',md_table(weather_view),'',
  paste0('참고로 12월 전체 31일 원본 자료는 지하철 ',full_december$source_subway_observed_rows,'/',full_december$source_subway_expected_rows,
         '행, S-DoT 기온 결측 ',full_december$sdot_temp_missing_rows,'행·습도 결측 ',full_december$sdot_humidity_missing_rows,
         '행, API 675 ',full_december$api675_observed_hours,'/',full_december$api675_expected_hours,
         '시간이다. 12월 29~31일은 평가기간 바깥의 공연정보 미확정 3일이며 위 23일에 포함하지 않았다.'),
  '',
  paste0('정확한 제외 날짜와 사유는 [excluded_dates.csv](excluded_dates.csv)에 23행으로 기록했다. 기타 제외 사유는 0일이다. 원본 지하철 관측은 89일 전부 72행/일이고, 이 23일의 28일 과거 수요 특징도 전 행 완전하다. 미확정일 ',unknown,'일은 공연 변수 C의 값이 확정되지 않았고, 충돌일 ',conflict,'일은 공식 일정과 원자료가 맞지 않는다. 결측 공연값을 0으로 치환하지 않았다.'),
  '',
  '## A 모델 월별·확장표본 성능',
  '',
  '수치는 %이며 ROC-AUC와 Average Precision도 읽기 편하도록 100배 표시했다. 임계값은 기존 XGBoost A 0.29, Random Forest A 0.26으로 고정했다. 모든 월별 성능과 혼동행렬 원수치는 [monthly_performance.csv](monthly_performance.csv)에 있다.',
  '',md_table(monthly_view),'',
  '### 합계',
  '',md_table(pooled_view),'',
  '## 동일한 66일·동일 관측치에서 A/B/C 비교',
  '',
  '6개 저장 모델의 기존 평가 확률을 다시 계산해 원 결과와 최대 오차 1e-10 미만으로 일치시켰다. 모두 동일한 4,752행을 사용한다. 이 표는 변수군 차이를 비교할 뿐, B/C를 미확정 23일까지 일반화하는 근거는 아니다.',
  '',md_table(abc_view),'',
  'A와 B는 동일한 89일 전부에 대해 평가할 수 있다. 아래는 동일 6,408행 비교이며 C는 미확정 공연정보 때문에 포함하지 않는다.',
  '',md_table(ab_view),'',
  '## B/C 변수 관측상태별 성능',
  '',
  'B는 전날 S-DoT 기온·습도 입력의 원래 결측 여부로 나눴다. 원 모델이 학습 시 정한 중앙값 대치를 그대로 재생했으며 0 대치는 하지 않았다. 한 날짜에 관측·결측 행이 섞일 수 있어 하위집단의 일수는 합산되지 않는다. C는 공연 수의 하한값 여부로 나눴다. 이 자료에서는 하한값 여부가 API 675의 24시간 관측 여부와 정확히 일치한다. 각 하위집단은 날짜·계절·고수요율이 달라 인과효과로 해석할 수 없다. C의 미확정·충돌 23일은 입력 자체가 검증되지 않아 성능을 계산하지 않았다.',
  '',md_table(strat_view),'',
  '## 기간 구성과 선택 효과 분리',
  '',
  'Accuracy와 고수요율은 월별 가중평균으로 정확히 분해된다. 월 구성 효과 = Σ(89일 월 비중−66일 월 비중)×66일 월 성능. 월 내 선택 효과 = Σ89일 월 비중×(89일 월 성능−66일 월 성능). 이 계산은 월 단위 구성·선택의 산술적 분해이며, 결측의 인과효과를 식별하지 않는다. F1·AUC·AP는 비선형 지표라 같은 방식으로 가산 분해하지 않았다.',
  '',md_table(dec_view),'',
  '특히 10월은 1일만 제외되지만 11월·12월에 22일이 집중된다. 월별 고수요 비율의 차이는 원래 기간별 수요 변화와 평가 제외의 영향을 모두 반영한다. 같은 달의 포함·제외 집단을 별도로 비교해 표본 선택과 월 구성의 영향을 구분했지만, 관측되지 않은 원인은 설명하지 못한다. 공연정보 미확정이 특정 수요일에 편중된 이유나 결측이 모델 오차를 직접 유발했다는 주장은 **정량 확인되지 않은 추측**이다.',
  '',
  '## 재현 방법',
  '',
  paste0('프로젝트 루트에서 `Rscript analysis/experiments/missingness_sensitivity/run_missingness_sensitivity.R`을 실행한다. 기존 `data/processed/` CSV, `analysis/tables/row_membership.csv`, 이전 실험의 RDS 모델·확률·임계값 JSON을 읽는다. 모든 출력은 이 폴더 안에 기록한다. 사용 패키지: dplyr, ggplot2, jsonlite, ranger, xgboost (그래프 축 서식용 scales는 ggplot2 의존 패키지). 실행 R 버전: ',R.version.string,'.'),
  '',
  '![월별 F1 비교](figures/monthly_f1_comparison.png)',
  '',
  '![월별 고수요율 비교](figures/monthly_prevalence_comparison.png)',
  ''
)
writeLines(lines,file.path(OUT,'missingness_impact.md'),useBytes=TRUE)
cat('Completed Q4 sensitivity analysis in ',OUT,'\n',sep='')
