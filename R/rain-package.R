#' pRAIN: Parallel Rhythmicity Analysis Incorporating Non-parametric Methods
#'
#' A parallel-enabled fork of the RAIN package (Thaben & Westermark, 2014).
#' Detects rhythms in time series using non-parametric umbrella-alternatives
#' methods. Adds a \code{num.cores} parameter to \code{\link{rain}} that
#' parallelises the Harding exact null-distribution precomputation and the
#' per-series evaluation loop, producing results identical to the original in
#' substantially less time on multi-core machines.
#'
#' @section Main function:
#' See \code{\link{rain}}.
#'
#' @section Changes from the original RAIN package:
#' \describe{
#'   \item{num.cores}{New parameter on \code{rain()}: integer number of CPU
#'     cores to use. Default \code{1L} gives identical sequential behaviour.
#'     Values > 1 use fork-based parallelism (\code{mclapply}) where forking
#'     is safe, and a socket cluster (\code{parLapply}) otherwise: on
#'     Windows, inside RStudio, and in front ends such as Positron.}
#' }
#'
#' @section Credits:
#' All statistical methodology and the core algorithm are the work of the
#' original RAIN authors: Paul F. Thaben and Pål O. Westermark. Please cite
#' their paper if you use this package in published work:
#'
#' Thaben, P. F. & Westermark, P. O. (2014). Detecting Rhythms in Time Series
#' with RAIN. \emph{Journal of Biological Rhythms}, \bold{29}(6), 391--400.
#' doi:10.1177/0748730414553029
#'
#' @name prain-package
#' @aliases prain
#' @docType package
NULL
