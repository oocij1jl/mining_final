#!/usr/bin/env Rscript
# Official 2023/2024 subway files -> audited 06:00–23:59 target-station rows.
# Read-only access to existing project data; every output stays beside this script.
args <- commandArgs(FALSE)
here <- normalizePath(dirname(sub('^--file=', '', args[grepl('^--file=', args)][1])))
root <- normalizePath(file.path(here, '../../..'))
dir.create(file.path(here, 'intermediate'), showWarnings = FALSE)
stopifnot(requireNamespace('dplyr', quietly = TRUE))
suppressPackageStartupMessages(library(dplyr))

check <- function(ok, msg) if (!isTRUE(ok)) stop(msg, call. = FALSE)
save_csv <- function(x, name) write.csv(x, file.path(here, name), row.names = FALSE,
                                        na = 'NA', fileEncoding = 'UTF-8')
targets <- data.frame(line = c(5L, 8L, 9L, 9L),
                      station_code = c(2556L, 2814L, 4136L, 4135L),
                      station_name = c('올림픽공원', '몽촌토성', '올림픽공원', '한성백제'))
files <- data.frame(year = rep(2023:2024, each = 2),
                    source = rep(c('1to8', '9'), 2),
                    path = file.path(here, 'inputs', c('official_2023_1to8.csv',
                        'official_2023_9.csv', 'official_2024_1to8.csv',
                        'official_2024_9.csv')))
check(all(file.exists(files$path)), '공식 원본 파일 4개가 필요합니다.')

normalize <- function(path, source, year) {
  x <- read.csv(path, fileEncoding = 'CP949', check.names = FALSE,
                stringsAsFactors = FALSE)
  date_col <- if ('수송일자' %in% names(x)) '수송일자' else '날짜'
  count_col <- if ('승하차구분' %in% names(x)) '승하차구분' else '구분'
  name_col <- if ('역명' %in% names(x)) '역명' else '역사명'
  expected_count <- if (source == '9') '순승차' else '승차'
  expected_line <- if (source == '9') 9L else c(5L, 8L)
  check(all(c(date_col, count_col, name_col, '호선', '역번호') %in% names(x)),
        paste('스키마 오류:', basename(path)))
  hour_cols <- if (source == '9') names(x)[13:30] else names(x)[8:25]
  check(length(hour_cols) == 18 &&
          all(mapply(function(h, s) grepl(sprintf('%02d', h), s, fixed = TRUE),
                     6:23, hour_cols)),
        paste('06~23시 열 오류:', basename(path)))
  line <- as.integer(gsub('[^0-9]', '', x[['호선']]))
  code <- as.integer(x[['역번호']])
  keep <- line %in% expected_line & code %in% targets$station_code
  target_raw <- x[keep, , drop = FALSE]
  target_line <- line[keep]
  target_code <- code[keep]
  map <- match(paste(target_line, target_code), paste(targets$line, targets$station_code))
  check(!anyNA(map), paste('역번호·호선 불일치:', basename(path)))
  check(all(target_raw[[count_col]] %in% c(expected_count,
           if (source == '9') '순하차' else '하차')),
        paste('승하차 정의 불명확:', basename(path)))
  board <- target_raw[target_raw[[count_col]] == expected_count, , drop = FALSE]
  bline <- target_line[target_raw[[count_col]] == expected_count]
  bcode <- target_code[target_raw[[count_col]] == expected_count]
  bnames <- board[[name_col]]
  dates <- as.Date(board[[date_col]])
  check(all(!is.na(dates)) && all(format(dates, '%Y') == as.character(year)),
        paste('날짜 범위 오류:', basename(path)))
  counts <- as.matrix(board[, hour_cols, drop = FALSE])
  # The 2024 9-line file uses quoted thousands separators for large counts.
  counts <- matrix(as.numeric(gsub(',', '', counts, fixed = TRUE)),
                   nrow = nrow(counts), dimnames = dimnames(counts))
  check(all(is.finite(counts)) && all(counts >= 0) &&
          all(counts == floor(counts)), paste('음수·결측·비정수 승차량:', basename(path)))
  n <- nrow(board)
  out <- data.frame(date = rep(as.character(dates), each = 18),
                    hour = rep(6:23, times = n),
                    line = rep(bline, each = 18),
                    station_code = rep(bcode, each = 18),
                    source_station_name = rep(bnames, each = 18),
                    boarding_count = as.vector(t(counts)), year = year,
                    source = source, stringsAsFactors = FALSE)
  key <- paste(out$date, out$hour, out$line, out$station_code)
  check(!anyDuplicated(key), paste('날짜·역·시간 중복:', basename(path)))
  expected_dates <- seq(as.Date(sprintf('%d-01-01', year)),
                        as.Date(sprintf('%d-12-31', year)), by = 'day')
  source_codes <- if (source == '9') c(4135L, 4136L) else c(2556L, 2814L)
  station_rows <- lapply(source_codes, function(id) {
    d <- unique(out$date[out$station_code == id])
    v <- out$boarding_count[out$station_code == id]
    data.frame(year = year, source = source, station_code = id,
               station_name = targets$station_name[match(id, targets$station_code)],
               source_station_name = paste(unique(out$source_station_name[out$station_code == id]),
                                           collapse = ';'),
               expected_days = length(expected_dates), observed_days = length(d),
               missing_days = length(setdiff(as.character(expected_dates), d)),
               missing_dates = paste(setdiff(as.character(expected_dates), d), collapse = ';'),
               hourly_rows = sum(out$station_code == id),
               duplicate_hours = 0L, missing_or_non_numeric_counts = 0L,
               negative_counts = 0L,
               mean_boarding = mean(v), median_boarding = median(v),
               variance_boarding = var(v), max_boarding = max(v),
               p999_boarding = unname(quantile(v,.999)),
               extreme_gt_10x_median = sum(v > 10*median(v)))
  })
  list(data = out, quality = bind_rows(station_rows),
       schema = data.frame(year = year, source = source,
          file_name = basename(path), bytes = file.info(path)$size,
          md5 = unname(tools::md5sum(path)), raw_rows = nrow(x),
          date_column = date_col, station_column = name_col,
          direction_column = count_col, boarding_value = expected_count,
          hour_columns = paste(hour_cols, collapse = ';')))
}

z <- lapply(seq_len(nrow(files)), function(i)
  normalize(files$path[i], files$source[i], files$year[i]))
hist <- bind_rows(lapply(z, `[[`, 'data'))
quality <- bind_rows(lapply(z, `[[`, 'quality'))
schema <- bind_rows(lapply(z, `[[`, 'schema'))

# Compare with the existing processed 2025 rows and 2025 official source files.
p25 <- read.csv(file.path(root, 'data/processed/exit_on_subway_ready_v2.csv'),
                fileEncoding = 'UTF-8-BOM')
check(nrow(p25) == 26280 && !anyNA(p25$boarding_count), '2025 기준 데이터 변경 또는 결측')
check(all(sort(unique(p25$station_code)) == sort(targets$station_code)),
      '2025 역번호가 과거 파일과 일치하지 않음')
raw25_files <- list.files(file.path(root, 'data/raw'), full.names = TRUE)
raw25_files <- raw25_files[endsWith(raw25_files, '20251231.csv')]
raw25_9 <- raw25_files[grepl('9', basename(raw25_files), fixed = TRUE)]
raw25_18 <- raw25_files[!grepl('9', basename(raw25_files), fixed = TRUE)]
# macOS stores these Korean filenames in decomposed Unicode; use the existing
# source whose official filename is shorter, then verify every target count.
raw25_18 <- raw25_18[which.min(nchar(basename(raw25_18)))]
check(length(raw25_9) == 1 && length(raw25_18) == 1, '2025 공식 원본 경로 불명확')
v25 <- bind_rows(normalize(raw25_18, '1to8', 2025)$data,
                 normalize(raw25_9, '9', 2025)$data)
k <- function(x) paste(x$date, x$hour, x$line, x$station_code, sep = '|')
ix <- match(k(p25), k(v25))
check(!anyNA(ix) && all(p25$boarding_count == v25$boarding_count[ix]),
      '2025 원본과 정제 승차량이 정확히 일치하지 않음')
check(nrow(v25) == nrow(p25), '2025 공식 원본과 정제 행 수 불일치')
schema_2025 <- data.frame(year = 2025, source = 'both', file_name = 'existing raw files',
   bytes = NA_real_, md5 = NA_character_, raw_rows = NA_integer_,
   date_column = '수송일자/날짜', station_column = '역명/역사명',
   direction_column = '승하차구분/구분', boarding_value = '승차/순승차',
   hour_columns = '06~23시 공식 원본과 정제 데이터 전 행 일치')
save_csv(bind_rows(schema, schema_2025), 'source_schema_audit.csv')

# Public-holiday dates are fixed, auditable calendar features, not target-derived.
# 2025 keeps the pre-existing calendar flag. Weekend is a separate predictor.
holidays <- as.Date(c(
  '2023-01-01','2023-01-21','2023-01-22','2023-01-23','2023-01-24',
  '2023-03-01','2023-05-05','2023-05-27','2023-05-29','2023-06-06',
  '2023-08-15','2023-09-28','2023-09-29','2023-09-30','2023-10-02',
  '2023-10-03','2023-10-09','2023-12-25',
  '2024-01-01','2024-02-09','2024-02-10','2024-02-11','2024-02-12',
  '2024-03-01','2024-04-10','2024-05-05','2024-05-06','2024-05-15',
  '2024-06-06','2024-08-15','2024-09-16','2024-09-17','2024-09-18',
  '2024-10-01','2024-10-03','2024-10-09','2024-12-25'))
hist$month <- as.integer(format(as.Date(hist$date), '%m'))
hist$day_of_week <- as.integer(format(as.Date(hist$date), '%u')) - 1L  # Mon=0
hist$is_weekend <- as.integer(hist$day_of_week >= 5)
hist$is_holiday <- as.integer(as.Date(hist$date) %in% holidays)
hist$station_name <- targets$station_name[match(hist$station_code, targets$station_code)]
hist$station_line <- paste(hist$line, hist$station_name, sep = ' | ')
check(all(hist$day_of_week %in% 0:6), '요일 계산 오류')
# Match the actual 2025 coding rather than assume Monday=0.
w <- unique(p25[c('date', 'day_of_week')]); w$computed <- as.integer(format(as.Date(w$date), '%u')) - 1L
offset <- unique((w$day_of_week - w$computed) %% 7L)
check(length(offset) == 1, '2025 요일 인코딩 불일치')
hist$day_of_week <- (hist$day_of_week + offset) %% 7L
save_csv(data.frame(date = as.character(holidays)), 'historical_holidays.csv')

# Explicit daily completeness: four stations x 18 hours for every calendar day.
all_dates <- unlist(lapply(2023:2024, function(y)
  as.character(seq(as.Date(sprintf('%d-01-01', y)),
                   as.Date(sprintf('%d-12-31', y)), by = 'day'))))
expected <- expand.grid(date = all_dates, station_code = targets$station_code,
                        hour = 6:23, KEEP.OUT.ATTRS = FALSE)
missing <- expected[!paste(expected$date, expected$station_code, expected$hour) %in%
                     paste(hist$date, hist$station_code, hist$hour), ]
save_csv(missing, 'missing_historical_hours.csv')
quality25 <- lapply(targets$station_code, function(id) {
  v <- p25[p25$station_code == id, ]
  data.frame(year=2025, source=if(id %in% c(2556,2814))'1to8'else'9',
     station_code=id,station_name=targets$station_name[match(id,targets$station_code)],
     source_station_name=NA_character_,expected_days=365L,
     observed_days=length(unique(v$date)),missing_days=365L-length(unique(v$date)),
     missing_dates='',hourly_rows=nrow(v),duplicate_hours=sum(duplicated(k(v))),
     missing_or_non_numeric_counts=sum(!is.finite(v$boarding_count)),
     negative_counts=sum(v$boarding_count<0),mean_boarding=mean(v$boarding_count),
     median_boarding=median(v$boarding_count),variance_boarding=var(v$boarding_count),
     max_boarding=max(v$boarding_count),
     p999_boarding=unname(quantile(v$boarding_count,.999)),
     extreme_gt_10x_median=sum(v$boarding_count>10*median(v$boarding_count)))
})
save_csv(bind_rows(quality,quality25), 'yearly_data_quality.csv')
saveRDS(hist, file.path(here, 'intermediate/historical_hourly.rds'))
cat('Official historical rows:', nrow(hist), '; missing expected hours:', nrow(missing),
    '; 2025 raw/processed matches:', nrow(p25), '\n')
print(quality[, c('year','source','station_code','observed_days','missing_days','hourly_rows')])
