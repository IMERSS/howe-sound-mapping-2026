# Check deduplicate_records.R on made-up records, each a case with a known answer. Run from this script's directory; it writes nothing.

source("source_file_functions.R")
script <- parse("write_one_DwC_file_per_source.R", keep.source = FALSE)
for (e in script) if (is.call(e) && length(e) == 3 && as.character(e[[1]]) == "<-" && as.character(e[[2]])[1] %in% c("tidy_name", "without_author")) eval(e)
source("deduplicate_records.R")

precedence <- read.csv(text = "source,dataset,rank,matching,numbers
export,,1,own,
gbif,,2,own,
gbif,copies,3,own,
consortium,,4,republishes,herbarium
survey,,5,list,", colClasses = "character")

records <- read.csv(text = "case,expect,source,datasetName,institutionCode,basisOfRecord,occurrenceID,catalogNumber,recordNumber,recordedBy,eventDate,verbatimIdentification
observation,keep,export,x,iNaturalist,HumanObservation,https://www.inaturalist.org/observations/1,1,,A Bee,2020-05-01,Acer glabrum
the same on GBIF under another name,1,gbif,copies,iNaturalist,HumanObservation,https://inaturalist.ca/observations/1,1,,A Bee,2020-05-01,Acer circinatum
an observation only GBIF has,keep,gbif,copies,iNaturalist,HumanObservation,https://www.inaturalist.org/observations/2,2,,A Bee,2020-05-01,Acer glabrum
specimen,keep,gbif,ubc,UBC,PreservedSpecimen,u1,V012345,77,J.W. Eastham,1941-07-02,Carex aquatilis Wahlenb.
its number in the consortium,u1,consortium,,,PreservedSpecimen,c1,V12345,,J. W. Eastham,1941-07-02,Carex sitchensis
the same number of another herbarium,keep,consortium,,,PreservedSpecimen,c2,V012345,,K. Beamish,1960-06-01,Poa annua
the same collector and day but another number,keep,consortium,,,PreservedSpecimen,c3,V99999,,J.W. Eastham,1941-07-02,Carex aquatilis
no number but the same gathering,r1,consortium,,,PreservedSpecimen,,CPNWH:5,,J.W. Eastham,1941-07-02,Carex aquatilis
the same gathering in another herbarium,keep,gbif,rbcm,RBCM,PreservedSpecimen,r1,V555,77,J.W. Eastham,1941-07-02,Carex aquatilis
a survey's entry like a specimen,keep,survey,,UBC,HumanObservation,,S1,,J.W. Eastham,1941-07-02,Carex aquatilis
two undated without collector,keep,gbif,a,F,PreservedSpecimen,f1,,,,,Poa annua
two undated without collector,keep,gbif,b,F,PreservedSpecimen,f2,,,,,Poa annua
decided to be different,keep,consortium,,,PreservedSpecimen,c6,V555,,J.W. Eastham,1941-07-02,Carex aquatilis
a year which only the copy has,u9,consortium,,,PreservedSpecimen,c9,V900,,T. Taylor,1965,Poa annua
the specimen without its date,keep,gbif,ubc,UBC,PreservedSpecimen,u9,V900,,T. Taylor,,Poa annua
decided to be the same,f1,gbif,b,MO,PreservedSpecimen,m1,8,,,,Poa pratensis", colClasses = "character", na.strings = NULL)
records$locality <- ""; records$decimalLatitude <- "49.5"; records$decimalLongitude <- "-123.2"
decisions <- read.csv(text = "source,recordID,duplicateOf,decision,reason,decidedBy,date
consortium,c6,,different,test,test,2026-01-01
gbif,m1,f1,same,test,test,2026-01-01", colClasses = "character")

check <- function(records, decisions) {
  out <- deduplicate(records, precedence, decisions)
  got <- rep("keep", nrow(records)); got[out$rows] <- out$redundant$keptRecordID
  wrong <- got != records$expect
  stopifnot(nrow(out$completed) == 1, out$completed$value == "1965", records$occurrenceID[out$completed$row] == "u9")
  if (any(wrong)) { print(data.frame(records[c("case", "expect")], got)[wrong, ]); stop("deduplicate_records.R fails its checks") }
}
check(records, decisions)
check(records[rev(seq_len(nrow(records))), ], decisions)   # whatever the order of the records
# The curator may keep the copy in place of the record which has precedence
swapped <- records; swapped$expect[4:5] <- c("c1", "keep"); stopifnot(swapped$expect[8] == "r1")
check(swapped, rbind(decisions, data.frame(source = "gbif", recordID = "u1", duplicateOf = "c1", decision = "same", reason = "t", decidedBy = "t", date = "2026-01-01")))
# A source without a place in the table of precedence stops the run
unknown <- records; unknown$source[1] <- "new source"
stopifnot(inherits(try(deduplicate(unknown, precedence, decisions), silent = TRUE), "try-error"))
message("deduplicate_records.R passes its checks")
