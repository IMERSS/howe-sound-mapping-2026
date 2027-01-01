# Look names up in the iNaturalist taxonomy with Antranig Basman's taxonomy.assignr, https://github.com/IMERSS/taxonomy.assignr
# It comes after the taxon key and the summary, whose decisions it does not know, and changes no name: it gives the taxon of a
# name which they do not have, and lists the names of which it says something else.
#
# It is only used offline, against its database on this machine. That is built once, with taxonomy.assignr::open_dumps(), and
# only changes with taxonomy.assignr::update_dumps(). Here it is neither built nor checked for newer releases.
#
# This script is shared between the projects by copyFrameworkOut.sh

library(taxonomy.assignr)

taxonomy.file <- file.path(dumps_dir(), "taxonomy-dumps.sqlite3")
if (!file.exists(taxonomy.file)) stop("No taxonomy database at ", taxonomy.file, ": build it once with taxonomy.assignr::open_dumps()")
taxonomy <- open_dumps(taxonomy.file, check_days = Inf, quiet = TRUE)
message("iNaturalist taxonomy of ", taxonomy$meta$inatRelease, ", Catalogue of Life of ", taxonomy$meta$colRelease)

# Those looked up already, each once
looked.up <- NULL

# The iNaturalist taxon of each name of a vascular plant, by its rank where taxa share the name
inaturalist_taxa <- function(name, rank) {
  key <- paste(name, rep_len(rank, length(name)), sep = "\r")
  each <- !duplicated(key) & !key %in% looked.up$key
  if (any(each)) {
    found <- resolve_names(taxonomy, sanitize_species_name(name[each]), "Tracheophyta", rep_len(rank, length(name))[each])
    looked.up <<- rbind(looked.up, data.frame(key = key[each], id = found$id, name = found$iNaturalistTaxonName, method = found$method,
                                              exact = found$method == "inat-exact" & !is.na(found$id)))
  }
  found <- looked.up[match(key, looked.up$key), -1]
  rownames(found) <- NULL
  found
}

# The class, order and family of each taxon
inaturalist_groups <- function(id) {
  groups <- c("class", "order", "family")
  each <- lapply(unique(id), function(i) {
    line <- lineage(taxonomy, i)
    ranks <- sapply(line, `[[`, "rank")
    sapply(groups, function(g) if (g %in% ranks) line[[match(g, ranks)]]$name else "")
  })
  as.data.frame(do.call(rbind, each))[match(id, unique(id)), , drop = FALSE]
}

how <- c("inat-exact" = "the same name", "inat-ambiguous" = "several taxa of the name", "col-synonymy" = "a synonym, by the Catalogue of Life",
  "col-accepted-pref" = "a synonym, by the Catalogue of Life", "col-ancestor-collapse" = "a synonym, by the Catalogue of Life",
  "col-ambiguous" = "a synonym of several taxa", "unresolved" = "not found")

# The name by which one identification is compared with another: iNaturalist's for each, so that every synonym of a plant is the same, and without an
# autonym, e.g. Leucanthemum vulgare for L. vulgare ssp. vulgare. One which iNaturalist does not have is compared as it is. The spellings of a name are the same
# too: its hyphens, the sign of a hybrid, the mark of its rank, and the endings of its epithets, e.g. Lysichiton americanum or americanus, wormskjoldii or
# wormskioldii. What is returned is only for comparing, and is no name to show. No record is renamed by this.
# rank_of is the function which gives the rank of each name
same_plant <- function(name, rank_of) {
  asked <- unique(name)
  each <- asked[str_detect(asked, " ")]
  spelling <- function(name) {
    name <- str_replace_all(name, c("-" = "", " (ssp|subsp|var|f)\\. " = " ", "× ?| x(?=[a-z]{3})" = " ", "kj" = "ki"))
    str_squish(str_replace_all(str_squish(name), "(?<= )([a-z]{3,}?)(us|a|um|is|e|i|ii|er|ra|rum|os|on)(?= |$)", "\\1"))
  }
  if (length(each) == 0) return(name)
  taxa <- inaturalist_taxa(each, rank_of(each))
  found <- ifelse(how[taxa$method] %in% c("the same name", "a synonym, by the Catalogue of Life") & !is.na(taxa$name), taxa$name, each)
  coalesce(str_replace(spelling(found), "^(\\S+ (\\S+)) \\2$", "\\1")[match(name, each)], name)
}
