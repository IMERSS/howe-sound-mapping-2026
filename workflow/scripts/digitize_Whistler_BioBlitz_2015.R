# Read the vascular plants of the Squamish part of Bob Brett's records for the Whistler BioBlitz of 2015.
#
# Input:  ../records/raw/Brett_2015_Whistler_BioBlitz_Squamish_part.xlsx
# Output: ../records/digitized/Whistler_BioBlitz_2015_vascular_plants.csv
# Run from this script's directory.

source("source_file_functions.R")

brett.file <- file.path(raw.dir, "Brett_2015_Whistler_BioBlitz_Squamish_part.xlsx")
sheets <- lapply(excel_sheets(brett.file), function(s) as.data.frame(suppressMessages(read_excel(brett.file, s, col_types = "text", col_names = FALSE))))
at <- lapply(sheets, function(x) which(apply(x, 1, function(r) any(str_detect(blank(r), "^Phyll?um")))))
s <- which(lengths(at) > 0)[1]
brett <- sheets[[s]]
names(brett) <- make.unique(blank(unlist(brett[at[[s]][1], ])))
brett <- brett[-seq_len(at[[s]][1]), ]
brett[] <- lapply(brett, blank)
brett.count <- sum(rowSums(brett != "") > 0)
brett <- brett[apply(brett, 1, function(r) "Plant - Vascular" %in% r), names(brett) != "" & !str_detect(names(brett), "^\\.\\d+$")]
write_source(brett, file.path(dig.dir, "Whistler_BioBlitz_2015_vascular_plants.csv"))
