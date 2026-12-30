# Look names up in the iNaturalist taxonomy with Antranig Basman's taxonomy.assignr, https://github.com/IMERSS/taxonomy.assignr
# It comes after the taxon key and the summary, whose decisions it does not know, and changes no name: it gives the taxon of a
# name which they do not have, and lists the names of which it says something else.
#
# It is only used offline, against its database on this machine. That is built once, with taxonomy.assignr::open_dumps(), and
# only changes with taxonomy.assignr::update_dumps(). Here it is neither built nor checked for newer releases.

library(taxonomy.assignr)

taxonomy.file <- file.path(dumps_dir(), "taxonomy-dumps.sqlite3")
if (!file.exists(taxonomy.file)) stop("No taxonomy database at ", taxonomy.file, ": build it once with taxonomy.assignr::open_dumps()")
taxonomy <- open_dumps(taxonomy.file, check_days = Inf, quiet = TRUE)
message("iNaturalist taxonomy of ", taxonomy$meta$inatRelease, ", Catalogue of Life of ", taxonomy$meta$colRelease)

# The iNaturalist taxon of each name of a vascular plant, by its rank where taxa share the name
inaturalist_taxa <- function(name, rank) {
  found <- resolve_names(taxonomy, sanitize_species_name(name), "Tracheophyta", rank)
  data.frame(id = found$id, name = found$iNaturalistTaxonName, method = found$method, exact = found$method == "inat-exact" & !is.na(found$id))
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
