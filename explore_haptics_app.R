## Interactive exploration of haptics CSV data (Shiny)
## - Loads CSVs from ./data
## - Uses `trialTime` for x-axis
## - Channels: Fx_R, Fy_R, Fx_L, Fy_L
## - References: ref_RA, ref_RI, ref_LI, ref_LA
#install.packages(c("shiny","data.table","plotly","dplyr","DT"))
suppressPackageStartupMessages({
  requireNamespace("shiny", quietly = TRUE)
  requireNamespace("data.table", quietly = TRUE)
  requireNamespace("plotly", quietly = TRUE)
  requireNamespace("dplyr", quietly = TRUE)
  requireNamespace("DT", quietly = TRUE)
})

library(shiny)
library(data.table)
library(plotly)
library(dplyr)
library(DT)

DATA_DIR <- "data"
HAPTIC_CHANNELS <- c("Fx_R","Fy_R","Fx_L","Fy_L")
REFERENCE_CHANNELS <- c("ref_RA","ref_RI","ref_LI","ref_LA")

# Display mapping to match Unity axes (Simulink Fx -> Unity Fz, Simulink Fy -> Unity Fx)
HAPTIC_LABELS <- c(
  Fx_R = "Fz_R",
  Fy_R = "Fx_R",
  Fx_L = "Fz_L",
  Fy_L = "Fx_L"
)
label_haptic <- function(ch) {
  if (!is.null(HAPTIC_LABELS[[ch]])) return(HAPTIC_LABELS[[ch]])
  ch
}
HAPTIC_CHOICES <- setNames(HAPTIC_CHANNELS, sapply(HAPTIC_CHANNELS, label_haptic))

# Local fallback for the infix default operator used below
`%||%` <- function(x, y) if (is.null(x)) y else x

ui <- fluidPage(
  titlePanel("Haptics Data Explorer"),
  sidebarLayout(
    sidebarPanel(
      width = 3,
      h4("Data source"),
      helpText(sprintf("Folder: ./%s", DATA_DIR)),
      actionButton("refresh_files", "Refresh file list"),
      selectInput("file", "CSV file", choices = character(0), width = "100%"),
      tags$hr(),
      checkboxGroupInput(
        "haptic_sel", "Haptic channels", choices = HAPTIC_CHOICES,
        selected = HAPTIC_CHANNELS
      ),
      checkboxGroupInput(
        "ref_sel", "Reference channels", choices = REFERENCE_CHANNELS,
        selected = REFERENCE_CHANNELS
      )
    ),
    mainPanel(
      tabsetPanel(
        tabPanel(
          "Overlay",
          br(),
          plotlyOutput("overlay_plot", height = 500)
        ),
        tabPanel(
          "Stats",
          br(),
          fluidRow(
            column(6, DTOutput("summary_table")),
            column(6, plotlyOutput("corr_heatmap", height = 400))
          )
        )
      )
    )
  )
)

server <- function(input, output, session) {
  list_csv_files <- reactiveVal(character(0))

  refreshFileList <- function() {
    files <- tryCatch({
      list.files(DATA_DIR, pattern = "\\.csv$", ignore.case = TRUE, full.names = FALSE)
    }, error = function(e) character(0))
    list_csv_files(sort(files))
    updateSelectInput(session, "file", choices = list_csv_files(), selected = if (length(files) > 0) files[[1]] else NULL)
  }

  observeEvent(TRUE, { refreshFileList() }, once = TRUE)
  observeEvent(input$refresh_files, { refreshFileList() })

  read_selected <- reactive({
    req(input$file)
    file_path <- file.path(DATA_DIR, input$file)
    dt <- data.table::fread(file_path)

    if (!("trialTime" %in% names(dt))) {
      stop("Column 'trialTime' not found in the selected CSV.")
    }

    # Ensure numeric time in seconds
    if (!is.numeric(dt$trialTime)) {
      suppressWarnings(dt[, trialTime := as.numeric(trialTime)])
    }

    # Sort by time and drop NA times
    dt <- dt[!is.na(trialTime)][order(trialTime)]

    # Keep only known columns if they exist
    keep <- unique(c("trialTime", HAPTIC_CHANNELS, REFERENCE_CHANNELS))
    cols_present <- intersect(keep, names(dt))
    dt <- dt[, ..cols_present]

    # Coerce selected numeric columns to numeric
    for (cn in setdiff(cols_present, "trialTime")) {
      if (!is.numeric(dt[[cn]])) {
        suppressWarnings(dt[[cn]] <- as.numeric(dt[[cn]]))
      }
    }
    dt
  })

  data_filtered <- reactive({ read_selected() })

  output$overlay_plot <- renderPlotly({
    dt <- data_filtered()
    validate(need(nrow(dt) > 1, "Not enough data to plot."))

    h_sel <- intersect(input$haptic_sel %||% character(0), names(dt))
    r_sel <- intersect(input$ref_sel %||% character(0), names(dt))
    validate(need(length(h_sel) + length(r_sel) > 0, "Select at least one channel to plot."))

    # With native plot controls, keep scales at 1 and rely on zooming/panning
    h_scale <- 1
    r_scale <- 1

    plt <- plot_ly(source = "overlay")
    # Haptic channels (- inputs)
    for (ch in h_sel) {
      yv <- dt[[ch]] * h_scale
      disp <- label_haptic(ch)
      plt <- add_lines(plt, x = dt$trialTime, y = yv, name = paste0(disp, " (-)"), hoverinfo = "text",
                       text = paste0("t=", signif(dt$trialTime, 6), " s<br>", disp, "=", signif(yv, 6), " (-)"))
    }
    # Reference channels (motor force outputs in N)
    for (ch in r_sel) {
      yv <- dt[[ch]] * r_scale
      plt <- add_lines(plt, x = dt$trialTime, y = yv, name = paste0(ch, " (N)"), hoverinfo = "text",
                       line = list(dash = "dot"), yaxis = "y2",
                       text = paste0("t=", signif(dt$trialTime, 6), " s<br>", ch, "=", signif(yv, 6), " N"))
    }
    plt <- layout(
      plt,
      xaxis = list(title = "Z axis (time, s)", rangeslider = list(visible = TRUE), automargin = TRUE),
      yaxis = list(title = list(text = paste0("X axis: Force signal input (-) × ", h_scale), standoff = 10), automargin = TRUE),
      yaxis2 = list(overlaying = "y", side = "right", title = list(text = paste0("X axis: Motor force output (N) × ", r_scale), standoff = 10), automargin = TRUE),
      legend = list(orientation = "h", x = 0, y = 1.1),
      margin = list(l = 90, r = 130, t = 20, b = 60)
    )
    plt
  })

  # 4-panel view removed per user request

  output$summary_table <- renderDT({
    dt <- data_filtered()
    cols <- intersect(c(HAPTIC_CHANNELS, REFERENCE_CHANNELS), names(dt))
    validate(need(length(cols) > 0, "No relevant channels found in data."))
    sum_dt <- lapply(cols, function(cn) {
      x <- dt[[cn]]
      is_haptic <- cn %in% HAPTIC_CHANNELS
      disp <- if (is_haptic) label_haptic(cn) else cn
      label <- paste0(disp, if (is_haptic) " (-)" else " (N)")
      c(
        channel = label,
        n = sum(is.finite(x)),
        mean = mean(x, na.rm = TRUE),
        sd = stats::sd(x, na.rm = TRUE),
        min = min(x, na.rm = TRUE),
        max = max(x, na.rm = TRUE)
      )
    })
    sum_dt <- data.frame(do.call(rbind, sum_dt), row.names = NULL, check.names = FALSE)
    datatable(sum_dt, options = list(pageLength = 8, scrollX = TRUE), rownames = FALSE)
  })

  output$corr_heatmap <- renderPlotly({
    dt <- data_filtered()
    chans <- intersect(HAPTIC_CHANNELS, names(dt))
    refs <- intersect(REFERENCE_CHANNELS, names(dt))
    validate(need(length(chans) > 0 && length(refs) > 0, "Need both haptic and reference channels for correlation."))

    # Compute Pearson correlation matrix between haptics and refs
    chans_disp <- sapply(chans, label_haptic)
    corr <- matrix(NA_real_, nrow = length(chans), ncol = length(refs), dimnames = list(chans_disp, refs))
    for (i in seq_along(chans)) {
      for (j in seq_along(refs)) {
        x <- dt[[chans[i]]]
        y <- dt[[refs[j]]]
        if (all(is.na(x)) || all(is.na(y))) {
          corr[i, j] <- NA_real_
        } else {
          corr[i, j] <- suppressWarnings(stats::cor(x, y, use = "pairwise.complete.obs"))
        }
      }
    }
    plot_ly(x = colnames(corr), y = rownames(corr), z = corr, type = "heatmap",
            colorscale = "RdBu", reversescale = TRUE) %>%
      layout(xaxis = list(title = "References (N)"), yaxis = list(title = "Haptics (mapped: Fx→Fz, Fy→Fx)"))
  })
}

shinyApp(ui, server)


