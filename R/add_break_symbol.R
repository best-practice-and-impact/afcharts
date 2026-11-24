# helper functions from ggbreak package
#' Extract the i-th geom from a ggplot object:
#' @param p a ggplot or gg object
#' @param i the index of the layer to extract
#' @export
ith_geom <- function(p, i) {
  geom <- class(p$layers[[i]]$geom)[1]
  gsub("geom", "", tolower(geom))
}

#' Check if argument has been waived:
#' @param x an object to check
#' @export
is_waive <- function(x) inherits(x, "waiver")

#' Check value falls within a defined range:
#' @param x a numeric value to check
#' @param left the lower bound of the range
#' @param right the upper bound of the range
#' @export
between <- function(x, left, right) {
  x >= left & x <= right
}

# Create an object containing all settings required
# to add a break symbol to a ggplot
#
# The returned object does not modify the plot itself
# Instead, it is intercepted by ggplot through the
# ggplot_add.af_break_symbol() method when added using
# + add_break_symbol(...).

add_break_symbol <- function(
    break_at,
    y_breaks = waiver(),
    y_labels = waiver(),
    y_limits = NULL,
    y_origin_override = NULL,
    break_style = list(
      height = 1,
      width = 1,
      linewidth = 0.5,
      colour = "#3D3D3D"
    )
) {

  structure(
    list(
      break_at = break_at,
      y_breaks = y_breaks,
      y_labels = y_labels,
      y_limits = y_limits,
      y_origin_override = y_origin_override,
      break_style = break_style
    ),
    class = "af_break_symbol"
  )

}

# Extract user-supplied options from the
# af_break_symbol object

# Determine the geom types used in the chart
# The break symbol is currently only supported for line charts

ggplot_add.af_break_symbol <- function(object, plot, object_name) {

  break_at <- object$break_at
  y_breaks <- object$y_breaks
  y_labels <- object$y_labels
  y_limits <- object$y_limits
  y_origin_override <- object$y_origin_override
  break_style <- object$break_style

  # Get number of layers
  n_layers <- length(plot$layers)

  # Extract chart type
  plot_type <- vapply(
    seq_len(n_layers),
    ith_geom,
    character(1),
    p = plot
  )

  # Check line chart to prevent accidental use on unsupported chart types
  if (!any(plot_type %in% "line")) {
    cli::cli_abort(
      c(
        "!" = "{.fn add_break_symbol} will {.strong not} add a break symbol to a {plot_type} chart.",
        "i" = "{.var plot} must be a line chart."
      )
    )
  }

  # Validate arguments
  # Ensure break_at is a single numeric value
  if (!is.numeric(break_at) || length(break_at) != 1) {
    cli::cli_abort(
      "{.var break_at} must be a numeric vector of length 1."
    )
  }

  # Ensure y_breaks is either waiver() or numeric
  if (!is_waive(y_breaks) && !is.numeric(y_breaks)) {
    cli::cli_abort(
      "{.var y_breaks} must be a numeric vector."
    )
  }

  # Ensure y_labels is either waiver() or a labelling function
  if (!is_waive(y_labels) && !is.function(y_labels)) {
    cli::cli_abort(c(
      x = "{.var y_labels} must be a labeller function from the {.pkg scales} package.",
      i = "For example: {.fn scales::label_comma} or {.fn scales::label_percent}."
    ))
  }

  # Ensure y_limits contains exactly two values
  if (!is.null(y_limits)) {
    if (!is.numeric(y_limits) || length(y_limits) != 2) {
      cli::cli_abort(
        "{.var y_limits} must be a numeric vector of length 2."
      )
    }
  }

  # Define default styling for the break symbol
  default_break_style <- list(
    height = 1,
    width = 1,
    linewidth = 0.5,
    colour = "#3D3D3D"
  )

  # Merge user-supplied styling options with defaults
  # User values override defaults where supplied
  break_style <- utils::modifyList(
    default_break_style,
    break_style
  )

  # Extract final styling values for easier use later
  height <- break_style$height
  width <- break_style$width
  linewidth <- break_style$linewidth
  colour <- break_style$colour

  # Build plot
  build <- ggplot2::ggplot_build(plot)

  # Extract panel information including x and y ranges
  panel_params <- build$layout$panel_params[[1]]

  x_p_range <- panel_params$x.range
  y_p_range <- panel_params$y.range

  x_p_min <- min(x_p_range, na.rm = TRUE)
  x_p_max <- max(x_p_range, na.rm = TRUE)

  y_p_min <- min(y_p_range, na.rm = TRUE)
  y_p_max <- max(y_p_range, na.rm = TRUE)

  y_d_range <- range(build$data[[1]]$y, na.rm = TRUE)

  y_d_min <- min(y_d_range)
  y_d_max <- max(y_d_range)

  # Prevent the break symbol from being placed within the data range as it would overlap the plotted series
  if (between(break_at, y_d_min, y_d_max)) {
    cli::cli_abort(
      "{.var break_at} must lie outside the range of the underlying chart data."
    )
  }

  # If the user has not supplied breaks or limits, generate sensible defaults based on the existing axis spacing and the requested break location
  if (is_waive(y_breaks) && is.null(y_limits)) {

    y_p_breaks <- panel_params$y$breaks

    y_break_diff <- diff(y_p_breaks)
    # Calculate the typical spacing between ticks
    y_break_spacing <- stats::median(
      y_break_diff,
      na.rm = TRUE
    )
    # Extend the y-axis from just below the break symbol to just above the maximum observed value
    start_break <-
      floor((break_at - y_break_spacing) /
              y_break_spacing) *
      y_break_spacing

    end_break <-
      ceiling(y_d_max / y_break_spacing) *
      y_break_spacing

    y_breaks <- seq(
      start_break,
      end_break,
      by = y_break_spacing
    )

    y_limits <- c(start_break, end_break)

  }

  # build final y axis labels
  if (is.function(y_labels) &&
      is.null(y_origin_override)) {

    y_labels_out <- y_labels

  } else if (is.function(y_labels) &&
             !is.null(y_origin_override)) {

    y_labels_fmt <- y_breaks
    y_labels_fmt[1] <- y_origin_override

    y_labels_out <- y_labels(y_labels_fmt)

  } else if (is_waive(y_labels) &&
             is.null(y_origin_override)) {

    y_labels_out <- y_breaks

  } else {

    y_labels_fmt <- y_breaks
    y_labels_fmt[1] <- y_origin_override

    y_labels_out <- y_labels_fmt

  }

  x_p_min <- floor(x_p_min)
  x_p_max <- floor(x_p_max)
  # Calculate where the custom y-axis should be drawn
  # A small offset is applied so the axis sits just outside the plotting region
  axis_offset <- (x_p_max - x_p_min) * 0.02
  axis_x <- x_p_min - axis_offset

  # Calculate the size of the break symbol
  # height controls the vertical size
  # width controls the horizontal size
  # The symbol consists of two diagonal parallel lines positioned around break_at
  ydiff <- ((y_d_max - break_at) * 0.02) * height

  ystart <- break_at + ydiff
  yend <- break_at - ydiff

  xdiff <- ((x_p_max - x_p_min) * 0.015) * width

  xstart <- axis_x - xdiff
  xend <- axis_x + xdiff

  # Increase the slash thickness slightly relative to the axis line to improve visibility
  break_linewidth <- linewidth * 1.0

  # Add the custom axis, break symbol and scales
  plot +
    # Move y-axis labels closer to the custom axis line
    theme(
      axis.text.y = element_text(
        margin = margin(r = -2)
      )
    ) +
    # Draw y-axis line above the break symbol
    annotate(
      "segment",
      x = axis_x,
      xend = axis_x,
      y = ystart,
      yend = y_limits[2],
      linewidth = linewidth,
      colour = colour
    ) +
    # Draw y-axis line below the break symbol
    annotate(
      "segment",
      x = axis_x,
      xend = axis_x,
      y = y_limits[1],
      yend = yend,
      linewidth = linewidth,
      colour = colour
    ) +
    # Draw lower diagonal slash of break symbol
    annotate(
      "segment",
      x = xstart,
      xend = xend,
      y = yend - ydiff,
      yend = yend + ydiff,
      linewidth = break_linewidth,
      colour = colour
    ) +
    # Draw upper diagonal slash of break symbol
    annotate(
      "segment",
      x = xstart,
      xend = xend,
      y = ystart - ydiff,
      yend = ystart + ydiff,
      linewidth = break_linewidth,
      colour = colour
    ) +
    # Replace the default y-axis scale with the requested breaks and labels
    scale_y_continuous(
      breaks = y_breaks,
      labels = y_labels_out,
      expand = expansion(mult = c(0, 0.02))
    ) +
    # Zoom the plot to the specified y-range without removing observations outside the limits
    coord_cartesian(
      ylim = y_limits
    )

}
