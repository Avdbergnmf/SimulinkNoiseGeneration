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

# Display labels for friendlier names
HAPTIC_LABELS <- c(
  Fx_R = "Fx Right",
  Fy_R = "Fy Right",
  Fx_L = "Fx Left",
  Fy_L = "Fy Left"
)
label_haptic <- function(ch) {
  if (!is.null(HAPTIC_LABELS[[ch]])) return(HAPTIC_LABELS[[ch]])
  ch
}
HAPTIC_CHOICES <- setNames(HAPTIC_CHANNELS, sapply(HAPTIC_CHANNELS, label_haptic))
REFERENCE_LABELS <- c(
  ref_RI = "Right Inner",
  ref_RA = "Right Outer",
  ref_LI = "Left Inner",
  ref_LA = "Left Outer"
)
label_ref <- function(ch) {
  if (!is.null(REFERENCE_LABELS[[ch]])) return(REFERENCE_LABELS[[ch]])
  ch
}
REFERENCE_CHOICES <- setNames(REFERENCE_CHANNELS, sapply(REFERENCE_CHANNELS, label_ref))
RELATION_TYPES <- c(
  "Linear (y ~ x)" = "linear",
  "Quadratic (y ~ x + x^2)" = "quadratic",
  "Cubic (y ~ x + x^2 + x^3)" = "cubic"
)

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
        "ref_sel", "Reference channels", choices = REFERENCE_CHOICES,
        selected = REFERENCE_CHANNELS
      ),
      tags$hr(),
      h4("Stats filtering"),
      actionButton("apply_stats_filter", "Apply current time selection to Stats"),
      br(),
      textOutput("stats_last_updated")
    ),
    mainPanel(
      tabsetPanel(
        tabPanel(
          "Overlay",
          br(),
          plotlyOutput("overlay_plot", height = 500)
        ),
        tabPanel(
          "Relation",
          br(),
          fluidRow(
            column(4,
                   uiOutput("rel_controls")
            ),
            column(8,
                   plotlyOutput("rel_plot", height = 480),
                   br(),
                   verbatimTextOutput("rel_summary")
            )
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

  # Extract time bounds from plotly relayout events (range slider/zoom)
  extract_bounds <- function(ed) {
    if (is.null(ed)) return(NULL)
    if (!is.null(ed[["xaxis.autorange"]]) && isTRUE(ed[["xaxis.autorange"]])) return(NULL)
    if (!is.null(ed[["xaxis.range[0]"]]) && !is.null(ed[["xaxis.range[1]"]])) {
      return(c(ed[["xaxis.range[0]"]], ed[["xaxis.range[1]"]]))
    }
    if (!is.null(ed[["xaxis.range"]]) && length(ed[["xaxis.range"]]) == 2) {
      return(as.numeric(ed[["xaxis.range"]]))
    }
    if (!is.null(ed[["x.range[0]"]]) && !is.null(ed[["x.range[1]"]])) {
      return(c(ed[["x.range[0]"]], ed[["x.range[1]"]]))
    }
    NULL
  }

  stats_bounds <- reactiveVal(NULL)

  observeEvent(input$apply_stats_filter, {
    ed <- plotly::event_data("plotly_relayout", source = "overlay")
    stats_bounds(extract_bounds(ed))
  }, ignoreInit = TRUE)

  data_filtered <- reactive({
    dt <- read_selected()
    rng <- stats_bounds()
    if (!is.null(rng) && is.finite(rng[1]) && is.finite(rng[2])) {
      lo <- min(rng)
      hi <- max(rng)
      dt <- dt[trialTime >= lo & trialTime <= hi]
    }
    dt
  })

  output$stats_last_updated <- renderText({
    rng <- stats_bounds()
    if (is.null(rng)) return("Last applied: none")
    paste0("Last applied: ", format(Sys.time(), "%H:%M:%S"))
  })

  # ----- Relation tab controls and logic -----
  output$rel_controls <- renderUI({
    dt <- read_selected()
    cols <- names(dt)
    # Build choices with mapped labels for haptics and units
    make_label <- function(cn) {
      if (cn %in% HAPTIC_CHANNELS) paste0(label_haptic(cn), " (-)") else if (cn %in% REFERENCE_CHANNELS) paste0(label_ref(cn), " (N)") else cn
    }
    present_h <- intersect(HAPTIC_CHANNELS, cols)
    present_r <- intersect(REFERENCE_CHANNELS, cols)
    present <- c(present_h, present_r)
    choices <- setNames(present, sapply(present, make_label))
    default_x <- dplyr::first(present_h %||% present)
    default_y <- dplyr::first(present_r %||% rev(present))
    tagList(
      selectInput("rel_x", "X variable", choices = choices, selected = default_x, width = "100%"),
      selectInput("rel_y", "Y variable", choices = choices, selected = default_y, width = "100%"),
      selectInput("rel_type", "Model type", choices = RELATION_TYPES, selected = "linear", width = "100%")
    )
  })

  fit_result <- reactive({
    dt <- data_filtered()
    req(nrow(dt) > 2, input$rel_x, input$rel_y, input$rel_type)
    x <- dt[[input$rel_x]]
    y <- dt[[input$rel_y]]
    ok <- is.finite(x) & is.finite(y)
    x <- x[ok]; y <- y[ok]
    validate(need(length(x) > 2, "Not enough finite points to fit."))

    df <- data.frame(x = x, y = y)
    if (input$rel_type == "linear") {
      mdl <- lm(y ~ x, data = df)
      xgrid <- seq(min(x), max(x), length.out = 200)
      pred <- predict(mdl, newdata = data.frame(x = xgrid))
      formula_txt <- sprintf("y = %.4g + %.4g x", coef(mdl)[1], coef(mdl)[2])
    } else if (input$rel_type == "quadratic") {
      mdl <- lm(y ~ x + I(x^2), data = df)
      xgrid <- seq(min(x), max(x), length.out = 200)
      pred <- predict(mdl, newdata = data.frame(x = xgrid))
      b <- coef(mdl)
      formula_txt <- sprintf("y = %.4g + %.4g x + %.4g x^2", b[1], b[2], b[3])
    } else {
      mdl <- lm(y ~ x + I(x^2) + I(x^3), data = df)
      xgrid <- seq(min(x), max(x), length.out = 200)
      pred <- predict(mdl, newdata = data.frame(x = xgrid))
      b <- coef(mdl)
      formula_txt <- sprintf("y = %.4g + %.4g x + %.4g x^2 + %.4g x^3", b[1], b[2], b[3], b[4])
    }
    list(
      x = x, y = y, xgrid = xgrid, ygrid = pred, model = mdl, formula = formula_txt
    )
  })

  output$rel_plot <- renderPlotly({
    fr <- fit_result()
    req(fr)
    xlab <- if (input$rel_x %in% HAPTIC_CHANNELS) paste0("X axis: ", label_haptic(input$rel_x), " (-)") else paste0("X axis: ", label_ref(input$rel_x), " (N)")
    ylab <- if (input$rel_y %in% HAPTIC_CHANNELS) paste0("X axis: ", label_haptic(input$rel_y), " (-)") else paste0("X axis: ", label_ref(input$rel_y), " (N)")
    plt <- plot_ly()
    plt <- add_markers(plt, x = fr$x, y = fr$y, name = "data", marker = list(size = 6), hoverinfo = "text",
                       text = paste0("x=", signif(fr$x, 6), ", y=", signif(fr$y, 6)))
    plt <- add_lines(plt, x = fr$xgrid, y = fr$ygrid, name = paste0("fit (", input$rel_type, ")"))
    layout(plt,
           xaxis = list(title = xlab, automargin = TRUE),
           yaxis = list(title = ylab, automargin = TRUE),
           margin = list(l = 90, r = 40, t = 20, b = 60))
  })

  output$rel_summary <- renderText({
    fr <- fit_result()
    req(fr)
    s <- summary(fr$model)
    paste0(
      fr$formula, "\n",
      "R^2 = ", signif(s$r.squared, 6), ", adj R^2 = ", signif(s$adj.r.squared, 6), "\n",
      "n = ", length(fr$x)
    )
  })

  output$overlay_plot <- renderPlotly({
    # Use the full dataset for visualization; filtering applies only to Stats/Relation
    dt <- read_selected()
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
      plt <- add_lines(plt, x = dt$trialTime, y = yv, name = paste0(label_ref(ch), " (N)"), hoverinfo = "text",
                       line = list(dash = "dot"), yaxis = "y2",
                       text = paste0("t=", signif(dt$trialTime, 6), " s<br>", label_ref(ch), "=", signif(yv, 6), " N"))
    }
    plt <- layout(
      plt,
      xaxis = list(title = "Z axis (time, s)", rangeslider = list(visible = TRUE), automargin = TRUE, fixedrange = FALSE),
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
      disp <- if (is_haptic) label_haptic(cn) else label_ref(cn)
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
    plot_ly(x = sapply(colnames(corr), label_ref), y = rownames(corr), z = corr, type = "heatmap",
            colorscale = "RdBu", reversescale = TRUE) %>%
      layout(xaxis = list(title = "References (N)"), yaxis = list(title = "Haptics (mapped: Fx→Fz, Fy→Fx)"))
  })
}

shinyApp(ui, server)


