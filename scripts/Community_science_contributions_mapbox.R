# The map of the Atlas pane, of the records of each reporting status gridded over the pale base map which the panes share, sourced by
# content/story/Status.Rmd. The page itself lays the grid and its colours over it, so this gives only where the map opens: the view of
# project$atlas in scripts/project.R, or else that of the Protected Areas pane. To see it alone, source it from the project's root.
# This script is shared between the projects by copyFrameworkOut.sh

source("scripts/project.R")
source("scripts/mapbox_map_common.R")

view.feature <- c(list(type = "view"), project$atlas$view %||% project$protected$view)

reportingStatusMap <- plot_mapbox_map("Status", list(), list(view.feature, list(type = "choropleth")))
