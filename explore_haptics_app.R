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
        "haptic_sel", "Haptic channels", choices = HAPTIC_CHANNELS,
        selected = HAPTIC_CHANNELS
      ),
      checkboxGroupInput(
        "ref_sel", "Reference channels", choices = REFERENCE_CHANNELS,
        selected = REFERENCE_CHANNELS
      ),
      checkboxInput("separate_panels", "Show 4-panel subplot", value = TRUE),
      tags$hr(),
      h4("Scaling"),
      fluidRow(
        column(6, numericInput("h_scale", "Haptic scale factor (-)", value = 1.0, min = 0, step = 0.1, width = "100%")),
        column(6, numericInput("r_scale", "Ref scale factor (N)", value = 1.0, min = 0, step = 0.1, width = "100%"))
      ),
      helpText("Scales are applied to the displayed values only (left: -, right: N)."),
      tags$hr(),
      uiOutput("time_range_ui"),
      helpText("Use the plot's range slider and the controls here to zoom and filter by time.")
    ),
    mainPanel(
      tabsetPanel(
        tabPanel(
          "Overlay",
          br(),
          plotlyOutput("overlay_plot", height = 500)
        ),
        tabPanel(
          "4-panel",
          br(),
          conditionalPanel(
            condition = "input.separate_panels == true",
            plotlyOutput("four_panel_plot", height = 800)
          ),
          conditionalPanel(
            condition = "input.separate_panels == false",
            div(style = "color:#888;", "Enable 'Show 4-panel subplot' in the sidebar to display.")
          )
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

  observeEvent(read_selected(), {
    dt <- read_selected()
    req(nrow(dt) > 1)
    tmin <- suppressWarnings(min(dt$trialTime, na.rm = TRUE))
    tmax <- suppressWarnings(max(dt$trialTime, na.rm = TRUE))
    # Estimate a reasonable step from median delta
    med_dt <- suppressWarnings(stats::median(diff(dt$trialTime), na.rm = TRUE))
    nice_step <- function(x) {
      if (!is.finite(x) || x <= 0) return(NULL)
      base <- 10 ^ floor(log10(x))
      candidates <- base * c(1, 2, 5)
      s <- candidates[which.min(abs(candidates - x))]
      # round to 3 significant digits to avoid FP artifacts in labels
      as.numeric(format(signif(s, 3), scientific = FALSE))
    }
    step <- nice_step(med_dt)
    if (is.null(step)) step <- nice_step((tmax - tmin) / 100)
    if (is.null(step)) step <- 1

    # Round bounds to clean multiples of step to improve label readability
    digits <- max(0, -floor(log10(step)))
    digits <- min(digits, 4)
    tmin_r <- round(floor(tmin / step) * step, digits = digits)
    tmax_r <- round(ceiling(tmax / step) * step, digits = digits)
    output$time_range_ui <- renderUI({
      sliderInput("time_range", "Time range (s)", min = tmin_r, max = tmax_r,
                  value = c(tmin_r, tmax_r), step = step, width = "100%",
                  ticks = TRUE)
    })
  }, ignoreInit = TRUE)

  data_filtered <- reactive({
    dt <- read_selected()
    if (!isTruthy(input$time_range) || length(input$time_range) != 2) return(dt)
    rng <- input$time_range
    dt[trialTime >= rng[1] & trialTime <= rng[2]]
  })

  output$overlay_plot <- renderPlotly({
    dt <- data_filtered()
    validate(need(nrow(dt) > 1, "Not enough data to plot."))

    h_sel <- intersect(input$haptic_sel %||% character(0), names(dt))
    r_sel <- intersect(input$ref_sel %||% character(0), names(dt))
    validate(need(length(h_sel) + length(r_sel) > 0, "Select at least one channel to plot."))

    h_scale <- input$h_scale %||% 1
    r_scale <- input$r_scale %||% 1

    plt <- plot_ly(source = "overlay")
    # Haptic channels (- inputs)
    for (ch in h_sel) {
      yv <- dt[[ch]] * h_scale
      plt <- add_lines(plt, x = dt$trialTime, y = yv, name = paste0(ch, " (-)"), hoverinfo = "text",
                       text = paste0("t=", signif(dt$trialTime, 6), " s<br>", ch, "=", signif(yv, 6), " (-)"))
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

  output$four_panel_plot <- renderPlotly({
    req(input$separate_panels)
    dt <- data_filtered()
    validate(need(nrow(dt) > 1, "Not enough data to plot."))
    r_sel <- intersect(input$ref_sel %||% character(0), names(dt))
    chans <- intersect(HAPTIC_CHANNELS, names(dt))
    validate(need(length(chans) > 0, "No haptic channels found in data."))

    h_scale <- input$h_scale %||% 1
    r_scale <- input$r_scale %||% 1

    make_panel <- function(signal_name) {
      p <- plot_ly()
      if (signal_name %in% names(dt)) {
        yv <- dt[[signal_name]] * h_scale
        p <- add_lines(p, x = dt$trialTime, y = yv, name = paste0(signal_name, " (-)"))
      }
      for (ch in r_sel) {
        yv <- dt[[ch]] * r_scale
        p <- add_lines(p, x = dt$trialTime, y = yv, name = paste0(ch, " (N)"), line = list(dash = "dot"), yaxis = "y2")
      }
      layout(
        p,
        xaxis = list(title = "Z axis (time, s)", automargin = TRUE),
        yaxis = list(title = list(text = paste0("X axis: ", signal_name, " (- × ", h_scale, ")"), standoff = 10), automargin = TRUE),
        yaxis2 = list(overlaying = "y", side = "right", title = list(text = paste0("X axis: refs (N × ", r_scale, ")"), standoff = 10), automargin = TRUE)
      )
    }

    panels <- lapply(chans, make_panel)
    subplot(panels, nrows = 2, shareX = TRUE, shareY = FALSE, titleX = TRUE, titleY = TRUE) %>%
      layout(margin = list(l = 90, r = 130, t = 20, b = 60))
  })

  output$summary_table <- renderDT({
    dt <- data_filtered()
    cols <- intersect(c(HAPTIC_CHANNELS, REFERENCE_CHANNELS), names(dt))
    validate(need(length(cols) > 0, "No relevant channels found in data."))
    sum_dt <- lapply(cols, function(cn) {
      x <- dt[[cn]]
      c(
        channel = cn,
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
    corr <- matrix(NA_real_, nrow = length(chans), ncol = length(refs), dimnames = list(chans, refs))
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
      layout(xaxis = list(title = "References"), yaxis = list(title = "Haptics"))
  })
}

shinyApp(ui, server)


