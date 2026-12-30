# Runs after Hugo has built the site into docs, when it is built by blogdown, e.g. with RStudio's "Build Website" -
# see R/build.R. Renders the story page's components into its published markup, as `npm run hydrate` does at the end
# of `npm run build`.
source("R/npm.R")

# blogdown also runs this without running Hugo, each time it starts serving the site or an R Markdown file is saved, as
# its server holds its pages in memory rather than writing them to docs. The page there is then the one already rendered
# by the last build, and rendering it again would add a second copy of everything rendered into it, so it is left alone
story_page <- "docs/story/index.html"
rendered <- file.exists(story_page) &&
  any(grepl("data-fluid-hydrated", readLines(story_page, warn = FALSE), fixed = TRUE))

if (rendered) {
  cat("Hugo has not rebuilt", story_page, "since it was last rendered - leaving it as it is\n")
} else {
  run_npm("run", "hydrate")
}
