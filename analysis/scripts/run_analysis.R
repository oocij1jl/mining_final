#!/usr/bin/env Rscript
# EXIT ON: all final audit summaries, EDA, models and evaluation run in R.
args <- commandArgs(trailingOnly = FALSE)
script <- sub('^--file=', '', args[grepl('^--file=', args)][1])
ROOT <- normalizePath(file.path(dirname(script), '../..'))
OUT <- file.path(ROOT, 'analysis')
.libPaths(c(file.path(OUT, '.Rlibrary'), .libPaths()))
suppressPackageStartupMessages({library(dplyr); library(tidyr); library(ggplot2); library(ranger); library(rpart); library(jsonlite); library(digest)})
options(stringsAsFactors = FALSE, contrasts = c('contr.treatment', 'contr.poly'))
SEED <- 20261206L
set.seed(SEED)
P <- file.path(ROOT, 'data/processed')
for (x in c('tables','figures','models')) dir.create(file.path(OUT,x),recursive=TRUE,showWarnings=FALSE)
checks <- list(); inputs <- list(); model_warnings <- list()
key <- c('date','hour','line','station_code')
base_features <- c('station_line','month_sin','month_cos','day_of_week','hour','is_weekend','is_holiday')
weather <- c('sdot_temp_c_median_1km','sdot_humidity_pct_median_1km')
event <- c('is_concert_day_enhanced','concert_count_enhanced')
rain <- 'precipitation_mm_675'
groups <- list(A=base_features,B=c(base_features,weather),C=c(base_features,weather,event),
               B_rain=c(base_features,weather,rain),C_rain=c(base_features,weather,rain,event))
station_levels <- c('5 | 올림픽공원','8 | 몽촌토성','9 | 한성백제','9 | 올림픽공원')
station_colors <- setNames(c('#276749','#B7791F','#6B46C1','#2B6CB0'),station_levels)
event_colors <- c('비공연일'='#718096','공연일'='#C05621')
track <- function(path,role='analysis_input') {
  path <- normalizePath(path,mustWork=TRUE)
  if (is.null(inputs[[path]])) inputs[[path]] <<- list(path=path,relative_path=substring(path,nchar(ROOT)+2),role=role,
    bytes=unname(file.info(path)$size),mtime=as.character(file.info(path)$mtime),sha256=digest(file=path,algo='sha256'))
  path
}
read_input <- function(name) read.csv(track(file.path(P,name)),fileEncoding='UTF-8-BOM',check.names=FALSE,na.strings=c('','NA'))
write_table <- function(d,name) write.csv(d,file.path(OUT,'tables',paste0(name,'.csv')),row.names=FALSE,na='',fileEncoding='UTF-8')
write_json_file <- function(x,name) write_json(x,file.path(OUT,name),pretty=TRUE,auto_unbox=TRUE,na='null',digits=16)
check <- function(name,ok,detail='') {
  checks[[length(checks)+1]] <<- data.frame(check=name,passed=isTRUE(ok),detail=as.character(detail))
  if (!isTRUE(ok)) stop(paste(name,detail))
}
same <- function(a,b) isTRUE(all.equal(a,b,check.attributes=FALSE,tolerance=1e-10))
sort_keys <- function(d,k=key) d[do.call(order,d[k]),,drop=FALSE]
join_verify <- function(d,s,by,cols,prefix) {
  check(paste0(prefix,'_source_keys'),!anyDuplicated(s[by]))
  z <- left_join(d[c(by,cols)],s[c(by,cols)],by=by,suffix=c('_a','_b'),relationship='many-to-one')
  check(paste0(prefix,'_row_count'),nrow(z)==nrow(d))
  for (col in cols) check(paste0(prefix,'_',col),same(z[[paste0(col,'_a')]],z[[paste0(col,'_b')]]))
}
scope_all <- '2025-01-01~12-31 | 06:00~24:00 KST | 4개 호선·역'
scope_test <- 'Test: 2025-10-01~12-31 | 66일 × 72행 = 4,752행'
theme_set(theme_minimal(base_size=11,base_family='AppleGothic')+
  theme(panel.grid.minor=element_blank(),plot.title=element_text(face='bold',size=16),
        plot.subtitle=element_text(size=10),plot.caption=element_text(hjust=0,size=9),
        legend.position='bottom',strip.text=element_text(face='bold'),plot.margin=margin(12,16,12,12)))
plot_save <- function(g,name,w=11,h=6) {
  ggsave(file.path(OUT,'figures',paste0(name,'.png')),plot=g,width=w,height=h,dpi=180,bg='white')
}

audit <- function() {
  docs <- c(file.path(ROOT,'data_source.md'),list.files(file.path(ROOT,'reports'),pattern='\\.md$',full.names=TRUE),
            file.path(ROOT,'scripts',c('preprocess_data.py','improve_data.py','build_weather_enhanced.py')))
  invisible(lapply(docs,track,role='documentation_or_lineage'))
  d <- read_input('exit_on_subway_ready_v2.csv')
  check('ready_shape',identical(dim(d),c(26280L,43L)))
  check('key_unique',!anyDuplicated(d[key]))
  check('72_rows_each_day',all(table(d$date)==72))
  check('365_days_per_station',all(table(d$line,d$station_code)[table(d$line,d$station_code)>0]==6570))
  check('hours_6_to_23',setequal(d$hour,6:23))
  check('target_complete_nonnegative_integer',all(is.finite(d$boarding_count)&d$boarding_count>=0&d$boarding_count==floor(d$boarding_count)))
  dates <- as.Date(d$date)
  check('dates_2025',all(format(dates,'%Y')=='2025'))
  check('calendar_month',all(as.integer(format(dates,'%m'))==d$month))
  check('calendar_weekday',all((as.POSIXlt(dates)$wday+6)%%7==d$day_of_week))
  check('weekend_consistency',all(d$is_weekend==as.integer(d$day_of_week>=5)))
  v1 <- read_input('exit_on_subway_ready.csv')
  join_verify(d,v1,key,setdiff(names(v1),c(key,'weather_source')),'v1_preserved')
  common <- read_input('subway_common_hours.csv')
  join_verify(d,common,key,c('boarding_count','alighting_count'),'common_join')
  original <- read_input('subway_hourly.csv')
  join_verify(d,filter(original,hour>=6,hour<=23),key,c('boarding_count','alighting_count'),'hourly_values')
  calendar <- read_input('calendar_2025.csv')
  join_verify(d,calendar,'date',c('month','day_of_week','is_weekend','is_holiday'),'calendar_join')
  concerts <- read_input('concerts_daily_enhanced.csv')
  join_verify(d,concerts,'date',c(event,'concert_count_is_lower_bound'),'concert_join')
  known <- filter(concerts,!is.na(is_concert_day_enhanced))
  check('event_count_consistency',all(known$is_concert_day_enhanced==as.integer(known$concert_count_enhanced>0)))
  w <- read_input('weather_hourly_enhanced.csv')
  check('weather_complete_keys',nrow(w)==8760&&!anyDuplicated(w[c('date','hour')]))
  join_verify(d,w,c('date','hour'),c(weather,rain,'temperature_c_675','humidity_pct_675'),'weather_join')
  check('humidity_range',all(w$sdot_humidity_pct_median_1km>=0&w$sdot_humidity_pct_median_1km<=100,na.rm=TRUE))
  check('recorded_precipitation_nonnegative',all(w$precipitation_mm_675>=0,na.rm=TRUE))
  s <- read_input('sdot_nearby_hourly.csv')
  check('sdot_unique',!anyDuplicated(s[c('datetime','serial')]))
  check('sdot_radius_six_sensors',all(s$distance_km<=1)&&n_distinct(s$serial)==6)
  med <- s %>% group_by(date,hour) %>% summarise(sdot_temp_c_median_1km=median(temp_avg_c,na.rm=TRUE),
    sdot_humidity_pct_median_1km=median(hum_avg_pct,na.rm=TRUE),.groups='drop')
  join_verify(w,med,c('date','hour'),weather,'sdot_median_recomputed')
  cov <- read_input('park_observation_coverage.csv')
  check('675_missing_957',sum(cov$api675_observed==0)==957)
  park <- read_input('park_vehicle_weather_hourly.csv')
  check('675_clean_7803_unique',nrow(park)==7803&&!anyDuplicated(park$datetime))
  check('675_contiguous_ids',identical(sort(as.integer(park$local_id_675)),1:7803))
  wp <- park %>% select(date,hour,temperature_c,humidity_pct,precipitation_mm) %>%
    rename(temperature_c_675=temperature_c,humidity_pct_675=humidity_pct,precipitation_mm_675=precipitation_mm)
  join_verify(w,wp,c('date','hour'),c('temperature_c_675','humidity_pct_675',rain),'675_weather_preserved')
  xmlfiles <- list.files(file.path(ROOT,'data/raw/api/675_xml'),pattern='\\.xml$',full.names=TRUE)
  ids <- character(); issued <- character(); counts <- integer()
  for (f in xmlfiles) {
    txt <- paste(readLines(track(f,'raw_reparsed_in_R'),warn=FALSE,encoding='UTF-8'),collapse='\n')
    extract <- function(tag) {pat<-paste0('<',tag,'>[^<]*</',tag,'>');v<-regmatches(txt,gregexpr(pat,txt))[[1]];gsub(paste0('</?',tag,'>'),'',v)}
    v <- extract('LOCAL_ID');ids<-c(ids,v);issued<-c(issued,extract('ISSUED_DATE'));counts<-c(counts,length(v))
  }
  check('raw_675_8_pages_7803',length(xmlfiles)==8&&length(ids)==7803,paste(counts,collapse=','))
  check('raw_675_contiguous_ids',identical(sort(as.integer(ids)),1:7803))
  check('raw_675_timestamps_unique',length(issued)==7803&&!anyDuplicated(issued))
  raw_times<-format(as.POSIXct(issued,tz='Asia/Seoul'),'%Y-%m-%d %H:%M:%S')
  clean_times<-format(as.POSIXct(park$datetime,tz='Asia/Seoul'),'%Y-%m-%d %H:%M:%S')
  check('raw_675_matches_clean_timestamps',setequal(raw_times,clean_times))
  sessions <- read_input('concerts_enhanced.csv'); quarantine <- read_input('_quarantine_subway9_duplicates.csv')
  read_input('subway9_duplicate_verification.csv')
  # Resolve source names from original provenance (macOS Unicode filenames).
  rawfiles <- list.files(file.path(ROOT,'data/raw'),full.names=TRUE)
  for (f in rawfiles) if (grepl('20251231.csv$',f)&&!dir.exists(f)) track(f,'raw_subway_lineage_not_reprocessed')
  for (folder in c('kspo_event_schedule','sdot')) {
    fs<-list.files(file.path(ROOT,'data/raw',folder),pattern='\\.(json|xlsx|zip)$',full.names=TRUE)
    invisible(lapply(fs,track,role='raw_lineage_not_reprocessed'))
  }
  d <- d %>% left_join(select(concerts,date,official_schedule_conflict),by='date',relationship='many-to-one') %>%
    mutate(station_line=factor(paste(line,station_name,sep=' | '),levels=station_levels),
      row_id=paste(date,hour,line,station_code,sep='|'),
      exclusion_reason=case_when(is.na(is_concert_day_enhanced)~'concert_unknown',official_schedule_conflict==1~'official_schedule_conflict',TRUE~'included'),
      split=case_when(date<='2025-07-31'~'train',date<='2025-09-30'~'validation',TRUE~'test'))
  write_table(select(d,row_id,all_of(key),station_name,split,exclusion_reason),'row_membership')
  write_table(d %>% group_by(exclusion_reason)%>%summarise(rows=n(),days=n_distinct(date),.groups='drop'),'exclusions')
  write_table(concerts%>%mutate(concert_state=ifelse(is.na(is_concert_day_enhanced),'unknown',ifelse(is_concert_day_enhanced==1,'concert','nonconcert')))%>%count(month,concert_state,name='days'),'concert_coverage_by_month')
  miss <- data.frame(variable=names(d),missing_rows=vapply(d,function(x)sum(is.na(x)),integer(1)),total_rows=nrow(d))
  miss$missing_pct<-100*miss$missing_rows/nrow(d);write_table(miss,'missingness')
  info<-list(rows=nrow(d),columns_input=43,period=c(min(d$date),max(d$date)),concert_days=sum(concerts$is_concert_day_enhanced==1,na.rm=TRUE),
    nonconcert_days=sum(concerts$is_concert_day_enhanced==0,na.rm=TRUE),unknown_days=sum(is.na(concerts$is_concert_day_enhanced)),
    conflict_dates=concerts$date[concerts$official_schedule_conflict==1],api675_missing_hours=957,raw675_records=length(ids),
    alighting_missing=sum(is.na(d$alighting_count)),quarantined_rows=nrow(quarantine),official_start_known=sum(!is.na(sessions$official_start_time)),
    sessions=nrow(sessions),common_hours_excluded=nrow(original)-nrow(d),lower_bound_days=sum(concerts$concert_count_is_lower_bound==1,na.rm=TRUE))
  list(data=d,info=info)
}

eda <- function(d) {
  valid <- d %>% filter(exclusion_reason=='included') %>% mutate(event_label=factor(ifelse(is_concert_day_enhanced==1,'공연일','비공연일'),levels=c('비공연일','공연일')))
  stats<-d%>%group_by(station_line)%>%summarise(rows=n(),mean=mean(boarding_count),median=median(boarding_count),sd=sd(boarding_count),
    p90=quantile(boarding_count,.9),p95=quantile(boarding_count,.95),p99=quantile(boarding_count,.99),max=max(boarding_count),.groups='drop')
  write_table(stats,'eda_station_distribution')
  plot_save(ggplot(d,aes(station_line,boarding_count,fill=station_line))+geom_boxplot(outlier.size=.5,outlier.alpha=.2)+scale_y_log10()+
    scale_fill_manual(values=station_colors,name='호선 | 역')+labs(title='역·호선별 시간당 승차 인원 분포',subtitle=scope_all,x='호선 | 역',y='승차 인원 (명/시간, 로그 눈금)',caption='상자: IQR, 선: 중앙값, 점: 1.5 IQR 밖 관측. 9호선은 원본의 순승차 정의 유지.'),'01_station_distribution')
  hourly<-d%>%group_by(station_line,hour)%>%summarise(mean_boarding=mean(boarding_count),.groups='drop');write_table(hourly,'eda_hourly_mean')
  plot_save(ggplot(hourly,aes(hour,mean_boarding,color=station_line))+geom_line(linewidth=.9)+geom_point(size=1.4)+scale_color_manual(values=station_colors,name='호선 | 역')+
    scale_x_continuous(breaks=seq(6,23,2))+labs(title='시간대별 평균 승차 인원',subtitle=scope_all,x='시간 구간 시작 (시, KST)',y='평균 승차 인원 (명/시간)'),'02_hourly_mean')
  heat<-d%>%group_by(station_line,day_of_week,hour)%>%summarise(mean_boarding=mean(boarding_count),.groups='drop')%>%mutate(weekday=factor(day_of_week,levels=6:0,labels=rev(c('월','화','수','목','금','토','일'))))
  write_table(heat,'eda_weekday_hour')
  plot_save(ggplot(heat,aes(hour,weekday,fill=mean_boarding))+geom_tile()+facet_wrap(~station_line,ncol=2)+scale_fill_gradient(low='#F7FAFC',high='#145A7A',name='평균 인원\n(명/시간)')+
    scale_x_continuous(breaks=seq(6,23,2))+labs(title='요일과 시간대별 평균 승차 인원',subtitle=scope_all,x='시간 구간 시작 (시, KST)',y='요일'),'03_weekday_hour_heatmap',12,8)
  cs<-valid%>%group_by(station_line,event_label)%>%summarise(rows=n(),days=n_distinct(date),mean=mean(boarding_count),median=median(boarding_count),sd=sd(boarding_count),.groups='drop')
  write_table(cs,'eda_concert_distribution')
  plot_save(ggplot(valid,aes(event_label,boarding_count,fill=event_label))+geom_boxplot(outlier.shape=NA)+facet_wrap(~station_line,nrow=1,scales='free_y')+
    scale_fill_manual(values=event_colors,name='공연 상태')+labs(title='공연일과 비공연일 승차량 분포',subtitle=scope_all,x='공연 상태',y='승차 인원 (명/시간)',caption='미확정·충돌 37일 제외. 1.5 IQR 밖 점은 표시만 생략. 패널별 세로축 다름. 관측 차이는 인과 효과가 아님.'),'04_concert_distribution',13,5)
  ch<-valid%>%group_by(station_line,event_label,hour)%>%summarise(mean_boarding=mean(boarding_count),.groups='drop');write_table(ch,'eda_concert_hourly')
  plot_save(ggplot(ch,aes(hour,mean_boarding,color=event_label))+geom_line(linewidth=.9)+geom_point(size=1)+facet_wrap(~station_line,ncol=2)+scale_color_manual(values=event_colors,name='공연 상태')+
    labs(title='공연일·비공연일의 시간대별 승차량',subtitle=scope_all,x='시간 구간 시작 (시, KST)',y='평균 승차 인원 (명/시간)',caption='미확정·충돌 37일 제외. 공연일과 비공연일의 요일·월 구성이 달라 직접 효과 추정 불가.'),'05_concert_hourly',12,8)
  for (col in c('month','day_of_week','station_line')) {
    comp<-valid%>%count(event_label,.data[[col]],name='rows')%>%group_by(event_label)%>%mutate(within_event_pct=100*rows/sum(rows))%>%ungroup()
    write_table(comp,paste0('eda_event_composition_',col))
  }
  long<-d%>%select(station_line,boarding_count,all_of(c(weather[1],rain)))%>%pivot_longer(all_of(c(weather[1],rain)),names_to='variable',values_to='value')%>%filter(!is.na(value))%>%
    mutate(variable=factor(variable,levels=c(weather[1],rain),labels=c('S-DoT 기온 (℃)','675 기록 강수값 (단위 미확인)')))
  cr<-long%>%group_by(station_line,variable)%>%summarise(rows=n(),pearson_r=cor(value,boarding_count),.groups='drop');write_table(cr,'eda_weather_correlations')
  plot_save(ggplot(long,aes(value,boarding_count,color=station_line))+geom_point(alpha=.16,size=.55)+facet_wrap(vars(variable,station_line),scales='free_x',ncol=4)+
    scale_color_manual(values=station_colors,name='호선 | 역')+labs(title='기온·기록 강수값과 승차 인원의 관계',subtitle=scope_all,x='기상 관측값 (단위는 패널에 표시)',y='승차 인원 (명/시간)',caption='기상 관측값이 있는 행만 사용. 강수 빈칸은 무강수로 간주하지 않음. 교란 미조정.'),'06_weather_relationship',16,8)
  cols<-c('boarding_count',event,weather,rain,'temperature_c_675','humidity_pct_675','alighting_count')
  miss<-data.frame(variable=cols,missing_pct=vapply(d[cols],function(x)mean(is.na(x))*100,numeric(1)))
  plot_save(ggplot(miss,aes(missing_pct,reorder(variable,missing_pct),fill='결측 비율'))+geom_col()+geom_text(aes(label=sprintf('%.2f%%',missing_pct)),hjust=-.1,size=3.2)+
    scale_fill_manual(values='#336B87',name='범례')+scale_x_continuous(limits=c(0,100))+labs(title='핵심 변수의 결측 현황',subtitle=scope_all,x='전체 26,280행 중 결측 (%)',y='변수'),'07_missingness',12,6)
  write_table(d%>%group_by(month)%>%summarise(across(all_of(c(weather,rain,event)),~100*mean(is.na(.x))),.groups='drop'),'missingness_by_month')
}

prepare <- function(d) {
  dat<-d%>%filter(exclusion_reason=='included')%>%arrange(date,hour,line,station_code)%>%
    mutate(month_sin=sin(2*pi*month/12),month_cos=cos(2*pi*month/12))
  train<-filter(dat,split=='train')
  keys<-c('station_line','day_of_week','hour')
  # All 504 strata have >=20 samples. Stop rather than silently invent thresholds if this changes.
  thresholds<-train%>%group_by(across(all_of(keys)))%>%summarise(n=n(),threshold=quantile(boarding_count,.8,type=7),baseline_mean=mean(boarding_count),.groups='drop')
  check('threshold_minimum_20',min(thresholds$n)>=20,paste('min',min(thresholds$n),'max',max(thresholds$n)))
  write_table(thresholds,'training_thresholds_and_baseline')
  dat<-dat%>%left_join(thresholds,by=keys,relationship='many-to-one')%>%rename(training_stratum_n=n)%>%mutate(high_demand=as.integer(boarding_count>threshold))
  check('threshold_complete',all(is.finite(dat$threshold)))
  check('date_split_disjoint',all((dat%>%group_by(date)%>%summarise(n=n_distinct(split)))$n==1))
  check('chronology',max(dat$date[dat$split=='train'])<min(dat$date[dat$split=='validation'])&&max(dat$date[dat$split=='validation'])<min(dat$date[dat$split=='test']))
  for (col in c('station_line','day_of_week','hour')) {
    levels_train<-sort(unique(as.character(dat[[col]][dat$split=='train'])))
    dat[[col]]<-factor(dat[[col]],levels=levels_train)
    check(paste0('unseen_factor_',col),!anyNA(dat[[col]]))
  }
  splitinfo<-dat%>%group_by(split)%>%summarise(start=min(date),end=max(date),rows=n(),days=n_distinct(date),
    concert_days=n_distinct(date[is_concert_day_enhanced==1]),nonconcert_days=n_distinct(date[is_concert_day_enhanced==0]),
    positive=sum(high_demand),negative=sum(1-high_demand),positive_rate=mean(high_demand),.groups='drop')
  write_table(splitinfo,'split_summary')
  write_table(select(dat,row_id,split,boarding_count,threshold,training_stratum_n,high_demand),'classification_labels')
  write_table(dat%>%select(split,all_of(c(weather,rain)))%>%pivot_longer(-split)%>%group_by(split,name)%>%summarise(rows=n(),missing_rows=sum(is.na(value)),missing_pct=100*mean(is.na(value)),.groups='drop'),'model_missingness_by_split')
  dat
}

reg_metrics<-function(y,p) c(MAE=mean(abs(y-p)),RMSE=sqrt(mean((y-p)^2)),R2=1-sum((y-p)^2)/sum((y-mean(y))^2))
cls_metrics<-function(y,p) {
  tn<-sum(y==0&p==0);fp<-sum(y==0&p==1);fn<-sum(y==1&p==0);tp<-sum(y==1&p==1)
  c(Accuracy=mean(y==p),Precision=if(tp+fp>0)tp/(tp+fp)else 0,Recall=if(tp+fn>0)tp/(tp+fn)else 0,
    F1=if(2*tp+fp+fn>0)2*tp/(2*tp+fp+fn)else 0,TN=tn,FP=fp,FN=fn,TP=tp)
}
fit_preprocess<-function(train,features) {
  numeric<-features[vapply(train[features],is.numeric,logical(1))]
  data.frame(variable=numeric,median=vapply(train[numeric],median,numeric(1),na.rm=TRUE),
    center=vapply(train[numeric],function(x){x[is.na(x)]<-median(x,na.rm=TRUE);mean(x)},numeric(1)),
    scale=vapply(train[numeric],function(x){x[is.na(x)]<-median(x,na.rm=TRUE);v<-sd(x);if(is.finite(v)&&v>0)v else 1},numeric(1)))
}
apply_preprocess<-function(d,prep) {
  for(i in seq_len(nrow(prep))) {col<-prep$variable[i];d[[col]][is.na(d[[col]])]<-prep$median[i];d[[col]]<-(d[[col]]-prep$center[i])/prep$scale[i]}
  d
}
experiments<-function(dat) {
  train<-filter(dat,split=='train');fits<-list();configs<-list();preps<-list();results<-list();predictions<-list();coefficients<-list()
  algs<-list(regression=c('lm','ranger','rpart'),classification=c('glm_binomial','ranger','rpart'))
  for(task in names(algs)) for(model in algs[[task]]) for(group in names(groups)) {
    eid<-paste(task,model,group,sep='_');cat('FIT',eid,'\n');flush.console()
    features<-groups[[group]];target<-if(task=='regression')'boarding_count'else'high_demand'
    prep<-fit_preprocess(train,features);tr<-apply_preprocess(train,prep)
    # Weekend is exactly determined by weekday dummies. lm/glm omit the redundant term explicitly.
    # It remains in the group definition and in tree inputs; weekday encodes the same information.
    formula_features<-if(model %in% c('lm','glm_binomial'))setdiff(features,'is_weekend')else features
    form<-reformulate(formula_features,response=target)
    if(task=='classification'&&model!='glm_binomial')tr$high_demand<-factor(tr$high_demand,levels=c(0,1))
    start<-proc.time()[3]
    fit<-withCallingHandlers({
      if(model=='lm') lm(form,data=tr) else if(model=='glm_binomial') glm(form,data=tr,family=binomial(),control=glm.control(maxit=100)) else
      if(model=='ranger') ranger(form,data=tr,num.trees=200,max.depth=16,min.node.size=5,
        mtry=if(task=='regression')length(features)else max(1,floor(sqrt(length(features)))),
        probability=task=='classification',respect.unordered.factors='order',num.threads=2,seed=SEED,importance='none') else
      rpart(form,data=tr,method=if(task=='regression')'anova'else'class',control=rpart.control(cp=.005,maxdepth=12,minsplit=20,minbucket=5,xval=0))
    },warning=function(w){model_warnings[[length(model_warnings)+1]]<<-data.frame(experiment_id=eid,message=conditionMessage(w));invokeRestart('muffleWarning')})
    if(model=='glm_binomial')check(paste0(eid,'_converged'),isTRUE(fit$converged))
    if(model %in% c('lm','glm_binomial')) {
      check(paste0(eid,'_full_rank'),fit$rank==length(coef(fit)))
      coefficients[[length(coefficients)+1]]<-data.frame(experiment_id=eid,term=names(coef(fit)),estimate=unname(coef(fit)))
    }
    fits[[eid]]<-list(task=task,model=model,group=group,fit=fit,preprocess=prep,features=features,formula=deparse(form))
    saveRDS(fits[[eid]],file.path(OUT,'models',paste0(eid,'.rds')))
    preps[[eid]]<-mutate(prep,experiment_id=eid,.before=1)
    params<-if(model=='ranger')list(num.trees=200,max.depth=16,min.node.size=5,mtry=if(task=='regression')length(features)else floor(sqrt(length(features))),num.threads=2,seed=SEED)else
      if(model=='rpart')list(cp=.005,maxdepth=12,minsplit=20,minbucket=5,xval=0)else list(family=if(model=='lm')'gaussian_OLS'else'binomial_logit',weights='none',maxit=if(model=='glm_binomial')100 else NA)
    configs[[eid]]<-data.frame(experiment_id=eid,task=task,model=model,feature_group=group,role=if(group %in% c('A','B','C'))'primary'else'rain_sensitivity',
      features=paste(features,collapse=';'),formula=paste(deparse(form),collapse=' '),parameters=as.character(toJSON(params,auto_unbox=TRUE)),fit_rows=nrow(train),
      train_period='2025-01-01~07-31',validation_period='2025-08-01~09-30',test_period='2025-10-01~12-31',
      fit_seconds=proc.time()[3]-start,probability_cutoff=.5,imputation='training_median',negative_prediction='clip_zero')
  }
  for(task in names(algs)) for(model in if(task=='regression')c('GlobalMean','StationWeekdayHourMean')else'MajorityClass') {
    eid<-paste(task,model,'baseline',sep='_');fits[[eid]]<-list(task=task,model=model,group='baseline',fit=NULL)
    configs[[eid]]<-data.frame(experiment_id=eid,task=task,model=model,feature_group='baseline',role='baseline',features='training_target_statistics',formula='',parameters='{}',fit_rows=nrow(train),train_period='2025-01-01~07-31',validation_period='2025-08-01~09-30',test_period='2025-10-01~12-31')
  }
  write_table(bind_rows(configs),'experiment_config');write_table(bind_rows(preps),'training_preprocessing');write_table(bind_rows(coefficients),'linear_coefficients')
  selected<-list()
  for(split_name in c('validation','test')) {
    sub<-filter(dat,split==split_name)
    for(eid in names(fits)) {
      obj<-fits[[eid]];task<-obj$task;model<-obj$model;prob<-rep(NA_real_,nrow(sub))
      target<-if(task=='regression')'boarding_count'else'high_demand'
      if(!is.null(obj$fit)) {
        x<-apply_preprocess(sub,obj$preprocess)
        if(model=='lm') pred<-as.numeric(predict(obj$fit,newdata=x)) else
        if(model=='glm_binomial') prob<-as.numeric(predict(obj$fit,newdata=x,type='response')) else
        if(model=='ranger') {pr<-predict(obj$fit,data=x,num.threads=2)$predictions;if(task=='classification')prob<-pr[,'1']else pred<-as.numeric(pr)} else
        if(task=='classification')prob<-predict(obj$fit,newdata=x,type='prob')[,'1']else pred<-as.numeric(predict(obj$fit,newdata=x))
        if(task=='classification') pred<-as.integer(prob>=.5) else pred<-pmax(0,pred)
      } else if(model=='GlobalMean') pred<-rep(mean(train$boarding_count),nrow(sub)) else
      if(model=='StationWeekdayHourMean')pred<-sub$baseline_mean else {
        pred<-rep(as.integer(mean(train$high_demand)>=.5),nrow(sub));prob<-rep(mean(train$high_demand),nrow(sub))
      }
      check(paste0(eid,'_',split_name,'_finite'),all(is.finite(pred)))
      met<-if(task=='regression')reg_metrics(sub[[target]],pred)else cls_metrics(sub[[target]],pred)
      results[[length(results)+1]]<-cbind(data.frame(experiment_id=eid,task=task,model=model,feature_group=obj$group,split=split_name,n_rows=nrow(sub),n_days=n_distinct(sub$date)),as.data.frame(as.list(met)))
      predictions[[length(predictions)+1]]<-sub%>%select(row_id,date,hour,station_line,is_concert_day_enhanced,concert_count_is_lower_bound)%>%
        mutate(experiment_id=eid,task=task,model=model,feature_group=obj$group,split=split_name,actual=sub[[target]],prediction=pred,probability=prob)
    }
    if(split_name=='validation') {
      v<-bind_rows(results)%>%filter(feature_group %in% c('A','B','C'))
      selected$regression<-(v%>%filter(task=='regression')%>%arrange(MAE))$experiment_id[1]
      selected$classification<-(v%>%filter(task=='classification')%>%arrange(desc(F1)))$experiment_id[1]
      write_json_file(list(selection_basis='validation_only',selected=selected),'selected_models.json')
      cat('VALIDATION SELECTION',unlist(selected),'\n');flush.console()
    }
  }
  r<-bind_rows(results);p<-bind_rows(predictions)
  write_table(r%>%filter(task=='regression')%>%select(experiment_id,model,feature_group,split,n_rows,n_days,MAE,RMSE,R2),'regression_metrics')
  write_table(r%>%filter(task=='classification')%>%select(experiment_id,model,feature_group,split,n_rows,n_days,Accuracy,Precision,Recall,F1,TN,FP,FN,TP),'classification_metrics')
  write_table(p,'predictions')
  list(metrics=r,predictions=p,selected=selected)
}

comparisons<-function(res) {
  r<-res$metrics;p<-res$predictions;selected<-res$selected;deltas<-list();boot<-list()
  for(task in c('regression','classification')) for(model in unique(r$model[r$task==task&r$feature_group=='A'])) for(sp in c('validation','test')) {
    z<-r%>%filter(.data$task==.env$task,.data$model==.env$model,split==sp)
    for(pair in list(c('A','B'),c('B','C'),c('A','C'),c('B_rain','C_rain'),c('B','B_rain'),c('C','C_rain'))) {
      a<-z[z$feature_group==pair[1],];b<-z[z$feature_group==pair[2],]
      ms<-if(task=='regression')c('MAE','RMSE','R2')else c('Accuracy','Precision','Recall','F1')
      out<-data.frame(task=task,model=model,split=sp,before=pair[1],after=pair[2])
      for(m in ms)out[[paste0(m,'_after_minus_before')]]<-b[[m]]-a[[m]]
      if(task=='regression')out$MAE_reduction_pct<-100*(a$MAE-b$MAE)/a$MAE
      deltas[[length(deltas)+1]]<-out
    }
  }
  write_table(bind_rows(deltas),'feature_group_deltas')
  set.seed(SEED)
  for(m in c('lm','ranger','rpart')) {
    daily<-p%>%filter(task=='regression',split=='test',model==m)%>%mutate(ae=abs(actual-prediction))%>%group_by(date,feature_group)%>%summarise(ae=mean(ae),.groups='drop')%>%pivot_wider(names_from=feature_group,values_from=ae)
    for(pair in list(c('A','B'),c('B','C'),c('A','C'))) {
      v<-daily[[pair[1]]]-daily[[pair[2]]];bs<-replicate(2000,mean(sample(v,length(v),replace=TRUE)));ci<-quantile(bs,c(.025,.975),names=FALSE)
      boot[[length(boot)+1]]<-data.frame(model=m,before=pair[1],after=pair[2],MAE_reduction=mean(v),ci_low=ci[1],ci_high=ci[2],days=length(v),replicates=2000)
    }
  }
  write_table(bind_rows(boot),'paired_date_bootstrap')
  slices<-list();test<-filter(p,split=='test')
  for(eid in unique(test$experiment_id)) {
    z<-filter(test,experiment_id==eid);task<-z$task[1]
    for(col in c('station_line','is_concert_day_enhanced','concert_count_is_lower_bound')) for(val in unique(z[[col]])) {
      g<-z[z[[col]]==val,];met<-if(task=='regression')reg_metrics(g$actual,g$prediction)else cls_metrics(g$actual,g$prediction)
      slices[[length(slices)+1]]<-cbind(data.frame(experiment_id=eid,task=task,slice_variable=col,slice_value=as.character(val),n_rows=nrow(g)),as.data.frame(as.list(met)))
    }
  }
  write_table(bind_rows(slices),'test_subgroup_metrics')
  for(task in c('regression','classification')) {
    metric<-if(task=='regression')'MAE'else'F1'
    z<-r%>%filter(.data$task==.env$task,split=='test',feature_group %in% c('A','B','C'))
    g<-ggplot(z,aes(model,.data[[metric]],fill=feature_group))+geom_col(position=position_dodge(.8),width=.7)+
      geom_text(aes(label=if(.env$task=='regression')sprintf('%.2f',.data[[metric]])else sprintf('%.3f',.data[[metric]])),position=position_dodge(.8),vjust=-.4,size=3.4)+
      scale_fill_manual(values=c(A='#718096',B='#336B87',C='#C05621'),name='입력 그룹')+
      labs(title=if(task=='regression')'회귀모델 테스트 MAE'else'분류모델 테스트 F1',subtitle=scope_test,x='알고리즘',y=if(task=='regression')'MAE (명/시간)'else'F1 (고수요=양성, 0~1)',caption='A: 기본 / B: S-DoT 기온·습도 추가 / C: 공연 여부·건수 추가. 평가 행 동일.')
    if(task=='classification')g<-g+ylim(0,1)
    plot_save(g,paste0('08_',task,'_comparison'))
  }
  cm<-r%>%filter(task=='classification',split=='test',feature_group %in% c('A','B','C'))%>%select(model,feature_group,TN,FP,FN,TP)%>%
    pivot_longer(c(TN,FP,FN,TP),names_to='cell',values_to='count')%>%mutate(actual=ifelse(cell %in% c('FN','TP'),'고수요(1)','일반(0)'),pred=ifelse(cell %in% c('FP','TP'),'고수요(1)','일반(0)'))
  write_table(cm,'confusion_matrices')
  plot_save(ggplot(cm,aes(pred,actual,fill=count))+geom_tile()+geom_text(aes(label=count),size=4)+facet_grid(model~feature_group)+
    scale_fill_gradient(low='#F7FAFC',high='#83B3D3',name='관측 수 (행)')+labs(title='테스트 혼동행렬',subtitle=scope_test,x='예측 클래스',y='실제 클래스',caption='훈련 역·요일·시간별 80백분위수 초과를 고수요로 정의. 분류 확률 기준 0.5.'),'09_confusion_matrices',11,10)
  pp<-test%>%filter(experiment_id==selected$regression)
  plot_save(ggplot(pp,aes(actual,prediction,color=station_line))+geom_point(alpha=.3,size=.7)+geom_abline(slope=1,intercept=0,linetype=2,color='#718096')+
    facet_wrap(~station_line,ncol=2)+scale_color_manual(values=station_colors,name='호선 | 역')+
    labs(title='검증 MAE로 선택한 회귀모델: 실제값과 예측값',subtitle=paste(scope_test,selected$regression,sep='\n'),x='실제 승차 인원 (명/시간)',y='예측 승차 인원 (명/시간)',caption='회색 점선: 실제=예측. 모델 선택에 테스트 성능을 사용하지 않음.'),'10_actual_vs_predicted',11,9)
  daily<-pp%>%mutate(date=as.Date(date))%>%group_by(date,station_line)%>%summarise(actual=sum(actual),prediction=sum(prediction),.groups='drop')%>%
    complete(date=seq(as.Date('2025-10-01'),as.Date('2025-12-31'),by='day'),station_line)%>%pivot_longer(c(actual,prediction),names_to='series',values_to='count')
  write_table(daily,'daily_actual_predicted')
  plot_save(ggplot(daily,aes(date,count,color=series))+geom_line(linewidth=.7,na.rm=FALSE)+facet_wrap(~station_line,ncol=1,scales='free_y')+
    scale_color_manual(values=c(actual='#233B50',prediction='#C05621'),labels=c(actual='실제',prediction='예측'),name='값')+
    labs(title='검증 선택 회귀모델의 일별 실제·예측 비교',subtitle=paste(scope_test,selected$regression,sep='\n'),x='날짜 (KST)',y='06~23시 합 (명/일)',caption='미확정·충돌 제외일은 선을 끊어 표시. 패널별 세로축 다름. 호선 간 수요를 합산하지 않음.'),'11_daily_actual_predicted',13,11)
}

bus_analysis<-function() {
  b<-read_input('bus_monthly_ready.csv');old<-read_input('bus_hourly.csv');routes<-read_input('bus_route_hourly.csv')
  keys<-c('year_month','stop_id','hour');vals<-c('boarding_count','alighting_count')
  join_verify(b,old,keys,vals,'bus_original')
  rt<-routes%>%group_by(across(all_of(keys)))%>%summarise(across(all_of(vals),sum),.groups='drop')
  join_verify(b,rt,keys,vals,'bus_route_sum')
  check('bus_days_partition',all(b$concert_days_in_month_enhanced+b$concert_unknown_days_in_month_enhanced+b$no_concert_confirmed_days_in_month==b$days_in_month))
  monthly<-b%>%group_by(month)%>%summarise(across(all_of(vals),sum),.groups='drop');write_table(monthly,'bus_monthly_summary')
  write_table(b%>%group_by(month,hour)%>%summarise(across(all_of(vals),sum),.groups='drop'),'bus_month_hour_summary')
  plot_save(ggplot(pivot_longer(monthly,-month),aes(month,value,color=name))+geom_line(linewidth=.9)+geom_point()+scale_x_continuous(breaks=1:12)+
    scale_color_manual(values=c(boarding_count='#336B87',alighting_count='#C05621'),labels=c(boarding_count='승차',alighting_count='하차'),name='구분')+
    labs(title='주변 버스 정류장 월간 승하차 합계',subtitle=paste('2025-01~12 | 반경 1km 선정',n_distinct(b$stop_id),'개 정류장 | 00~23시'),x='월 (2025년)',y='선정 정류장 월 합계 (명/월)',caption='월 단위 자료. 일별로 분배하지 않았으며 지하철 모델에 결합하지 않음.'),'12_bus_monthly')
}

main<-function() {
  started<-as.character(Sys.time());write_json_file(list(status='running_R',started_at=started),'manifest.json')
  ad<-audit();cat('AUDIT COMPLETE\n');flush.console()
  dat<-prepare(ad$data)
  if('--finalize-only' %in% commandArgs(trailingOnly=TRUE)) {
    # Recovery for a figure/report writer failure: reuse the exact evaluated predictions.
    read_out<-function(n)read.csv(file.path(OUT,'tables',paste0(n,'.csv')),fileEncoding='UTF-8',check.names=FALSE)
    res<-list(metrics=bind_rows(mutate(read_out('regression_metrics'),task='regression'),mutate(read_out('classification_metrics'),task='classification')),
      predictions=read_out('predictions'),selected=fromJSON(file.path(OUT,'selected_models.json'),simplifyVector=FALSE)$selected)
    cat('REUSING SAVED EVALUATION; NO MODEL REFIT OR NEW TEST PREDICTION\n')
  } else {
    eda(ad$data);cat('EDA COMPLETE\n');flush.console()
    res<-experiments(dat)
  }
  comparisons(res);bus_analysis()
  for(inp in inputs)check(paste0('input_unchanged:',inp$relative_path),identical(digest(file=inp$path,algo='sha256'),inp$sha256))
  write_table(bind_rows(checks),'data_validation_checks')
  write_table(if(length(model_warnings))bind_rows(model_warnings)else data.frame(experiment_id=character(),message=character()),'model_warnings')
  packages<-c('dplyr','tidyr','ggplot2','ranger','rpart','jsonlite','digest','gridExtra')
  versions<-setNames(lapply(packages,function(x)as.character(packageVersion(x))),packages)
  capture.output(sessionInfo(),file=file.path(OUT,'sessionInfo.txt'))
  summary<-list(engine='R',R_version=R.version.string,packages=versions,audit=ad$info,selected_models=res$selected,
    started_at=started,ended_at=as.character(Sys.time()),inputs=unname(inputs),failed_experiments=list(),
    environment_notes=c('Initial package installation failed because sandbox could not access CRAN; succeeded after approved network access.',
      'Python reference script was written but not executed for EDA, modeling or evaluation. Final outputs are R-only.'))
  write_json_file(summary,'run_summary.json')
  source(file.path(OUT,'scripts/write_results.R'),local=TRUE)
  cat('R ANALYSIS AND REPORT COMPLETE\n');flush.console()
}
tryCatch(main(),error=function(e) {
  write_json_file(list(status='failed_R',error=conditionMessage(e),time=as.character(Sys.time())),'manifest.json')
  stop(e)
})
