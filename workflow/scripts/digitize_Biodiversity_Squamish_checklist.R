# Take from the Biodiversity Squamish checklist of 2021, curated by Judith Holm, the reports of sources which are not to hand.
#
# Input:  ../../big_data/Biodiversity_Squamish_checklist_2021.xlsx, which gives its curator's telephone, so is not checked in
# Output: ../records/digitized/Biodiversity_Squamish_checklist_2021_reports.csv
#
# Everything else in the checklist is from herbaria, iNaturalist, the list of the UNESCO nomination and Page's survey of 2004, which are
# sources themselves. Its other two versions, of 2019 and 2020, serve only to look up names. Run from this script's directory.

source("source_file_functions.R")

squamish.file <- file.path(big.dir, "Biodiversity_Squamish_checklist_2021.xlsx")
if (file.exists(squamish.file)) {
  x <- as.data.frame(suppressMessages(read_excel(squamish.file, "Plantae & Chromista", col_types = "text", col_names = FALSE)))
  names(x) <- make.unique(blank(unlist(x[1, ])))
  names(x)[names(x) == ""] <- "unnamed"
  x <- x[-1, ] %>% mutate(across(everything(), blank)) %>% filter(Phylum == "Tracheophyta")
  names(x)[1] <- "Taxon"; names(x)[names(x) == "Last Collected/Reported (y-m-d)"] <- "Date"
  serial <- suppressWarnings(as.integer(x$Date))
  x$Date <- ifelse(!is.na(serial) & serial > 3000, format(as.Date(serial, origin = "1899-12-30")), ifelse(x$Date == "0000-00-00", "", x$Date))
  x <- x %>% filter(str_detect(`Collection/List`, "Bioblitz|^report$|Baynes")) %>%
    select(Taxon, Author, `Common Name`, Family, Origin, Date, `Collector/Source`, `Collection/List`, Notes) %>% distinct()
  write_source(x, file.path(dig.dir, "Biodiversity_Squamish_checklist_2021_reports.csv"))
} else message("The Biodiversity Squamish checklist is not in big_data: its digitized file is left as it is")
