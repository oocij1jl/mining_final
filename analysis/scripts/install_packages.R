#!/usr/bin/env Rscript
# Optional setup; run from project root. Does not change the system library.
lib <- file.path('analysis','.Rlibrary')
dir.create(lib,recursive=TRUE,showWarnings=FALSE)
.libPaths(c(normalizePath(lib),.libPaths()))
required <- c('dplyr','tidyr','ggplot2','ranger','rpart','jsonlite','digest','gridExtra')
missing <- required[!vapply(required,requireNamespace,logical(1),quietly=TRUE)]
if(length(missing)) install.packages(missing,lib=lib,repos='https://cloud.r-project.org')
stopifnot(all(vapply(required,requireNamespace,logical(1),quietly=TRUE)))
print(data.frame(package=required,version=vapply(required,function(p)as.character(packageVersion(p)),character(1))))
