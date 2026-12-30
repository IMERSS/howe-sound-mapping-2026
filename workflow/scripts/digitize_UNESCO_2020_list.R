# Read the vascular plants of the species list of the nomination of the region as a UNESCO Biosphere Region, compiled by LGL Limited.
#
# Input:  ../records/raw/UNESCO_2020_nomination_Appendix_B_plants_lichens_fungi.docx
# Output: ../records/digitized/UNESCO_2020_nomination_vascular_plants.csv, every vascular plant in the list
#
# The list was compiled from herbaria, iNaturalist, E-Flora BC and the ranges of species in the province: it is not of sightings, and
# no entry of it has a date or a place. 'Period of Record' says how old the records behind an entry were: Present for less than 50
# years, Historic for more, Unknown if undated. Only those whose distribution is 'Confident; reported and confirmed' are entries of the
# flora: LGL left it blank for species which are not well known or documented. Introduced plants were not listed.
# Run from this script's directory.

source("source_file_functions.R")

# The table is cut into its rows and cells as text, which takes a second rather than minutes
connection <- unz(file.path(raw.dir, "UNESCO_2020_nomination_Appendix_B_plants_lichens_fungi.docx"), "word/document.xml", encoding = "UTF-8")
document <- paste(readLines(connection, warn = FALSE), collapse = " "); close(connection)
Encoding(document) <- "UTF-8"
table.text <- str_extract(document, "(?s)<w:tbl>.*?</w:tbl>")
rows <- str_split_1(table.text, "<w:tr(?=[ >])")[-1]
plain <- function(x) {
  x <- vapply(str_match_all(x, "<w:t(?: [^>]*)?>([^<]*)</w:t>"), function(m) paste(m[, 2], collapse = ""), "")
  blank(str_replace_all(x, c("&lt;" = "<", "&gt;" = ">", "&quot;" = "\"", "&apos;" = "'", "&amp;" = "&")))
}
cells <- lapply(str_split(rows, "<w:tc(?=[ >])"), function(row) plain(row[-1]))
# A row of one cell is the heading of a group
cells <- cells[lengths(cells) > 1]
stopifnot(all(lengths(cells) == length(cells[[1]])))
unesco <- as.data.frame(do.call(rbind, cells[-1]))
names(unesco) <- str_remove(cells[[1]], "\\d$")
unesco <- unesco %>% filter(`Species Group` == "Vascular Plants") %>%
  mutate(leftOut = ifelse(str_detect(`Distribution Confidence`, "^Confident"), "", "its distribution is not well known or documented, by the list itself"))
write_source(unesco, file.path(dig.dir, "UNESCO_2020_nomination_vascular_plants.csv"))
