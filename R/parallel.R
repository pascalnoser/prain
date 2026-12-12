# Parallel backend selection and dispatch.
#
# rain(num.cores > 1) can run on one of two backends:
#   * "fork"  - parallel::mclapply(); fastest, but only safe when the R
#               session may be forked (not on Windows, not inside RStudio,
#               and Positron refuses it outright).
#   * "psock" - a socket cluster of fresh R processes (parallel::makeCluster);
#               works everywhere, at the cost of starting the workers.
#
# The backend is chosen once per umbrellaCirc() call, and at most one cluster
# is started per call; it is shared by the Harding precomputation and the
# per-series evaluation loop.

# package-level cache for the fork test (the answer can't change within a
# session)
.prain_state <- new.env(parent = emptyenv())

# TRUE if forking actually works in this session. Positron (and possibly other
# front ends) raises an error when R tries to fork, so we try a tiny
# mclapply() once and remember the result.
fork_works <- function() {
    if (is.null(.prain_state$fork_works)) {
        res <- tryCatch(
            suppressWarnings(
                parallel::mclapply(1:2, function(i) i, mc.cores = 2L)
            ),
            error = function(e) NULL
        )
        .prain_state$fork_works <- identical(res, list(1L, 2L))
    }
    .prain_state$fork_works
}

# Choose "sequential", "fork" or "psock" for the given number of cores.
# Users can force a backend with options(prain.parallel = "fork" / "psock").
parallel_backend <- function(num.cores) {
    if (num.cores <= 1L) {
        return("sequential")
    }
    windows <- .Platform$OS.type == "windows"
    opt <- getOption("prain.parallel")
    if (!is.null(opt)) {
        opt <- match.arg(opt, c("fork", "psock"))
        if (opt == "fork" && windows) {
            warning(
                "options(prain.parallel = \"fork\") is not supported on ",
                "Windows; using a socket cluster instead"
            )
            return("psock")
        }
        return(opt)
    }
    if (windows) {
        return("psock")
    }
    # RStudio allows forking but it is unsafe there
    if (identical(.Platform$GUI, "RStudio")) {
        return("psock")
    }
    if (fork_works()) "fork" else "psock"
}

# A parallel context: the chosen backend plus a socket cluster that is only
# started the first time it is needed. Stop it with par_stop().
par_context <- function(num.cores) {
    ctx <- new.env(parent = emptyenv())
    ctx$num.cores <- as.integer(num.cores)
    ctx$backend <- parallel_backend(ctx$num.cores)
    ctx$cl <- NULL
    ctx
}

par_stop <- function(ctx) {
    if (!is.null(ctx$cl)) {
        parallel::stopCluster(ctx$cl)
        ctx$cl <- NULL
    }
    invisible(NULL)
}

# lapply() over the context's backend. FUN should be a function whose
# environment holds only what it needs (it is copied to each PSOCK worker).
par_lapply <- function(ctx, X, FUN) {
    switch(
        ctx$backend,
        sequential = lapply(X, FUN),
        fork = parallel::mclapply(X, FUN, mc.cores = ctx$num.cores),
        psock = {
            if (is.null(ctx$cl)) {
                ctx$cl <- parallel::makeCluster(ctx$num.cores)
                # workers need the installed prain for internal functions
                # such as harding()
                parallel::clusterCall(ctx$cl, loadNamespace, "prain")
            }
            parallel::parLapply(ctx$cl, X, FUN)
        }
    )
}

# Worker for the Harding precomputation: args is the argument list for
# harding(). Defined at top level so only args travel to PSOCK workers.
harding_pval <- function(args) {
    do.call(harding, args)$pval
}

# Build the per-series evaluator. The returned function's environment holds
# only these arguments (plus the prain namespace), so it is cheap to send to
# PSOCK workers.
make_series_evaluator <- function(
    compmat,
    hardings,
    distris,
    test.cases,
    adjp.method,
    col.adjp.method,
    peakpos,
    relpeak,
    periodlist
) {
    # force the promises so the closure doesn't drag the caller's frame along
    force(compmat)
    force(hardings)
    force(distris)
    force(test.cases)
    force(adjp.method)
    force(col.adjp.method)
    force(peakpos)
    force(relpeak)
    force(periodlist)

    function(col) {
        # pairwise sign-comparison matrix for this series
        testcomp <- sign(sapply(col, function(x) {
            col - x
        }))
        testcomp[is.na(testcomp)] <- 0

        # score against each precomputed comparison matrix
        scores <- vapply(
            seq_len(test.cases),
            function(i) {
                resmat <- compmat[[i]] * testcomp
                sum(resmat[resmat > 0]) / 2
            },
            numeric(1)
        )

        # look up p-values from precomputed Harding distributions
        pvals <- vapply(
            seq_len(test.cases),
            function(i) {
                p <- hardings[[distris[i]]][scores[i]]
                if (length(p) == 0L) 1 else p
            },
            numeric(1)
        )
        pvals[scores == 0] <- 1

        if (min(pvals) == max(pvals)) {
            return(list(
                pVal = 1,
                phase = peakpos[1],
                peak = relpeak[1],
                period = periodlist[1]
            ))
        }
        adjusted <- suppressWarnings(mt.rawp2adjp(
            pvals,
            proc = adjp.method
        ))
        best <- adjusted$index[1]
        pv <- adjusted$adjp[1, col.adjp.method]
        if (is.na(pv)) {
            pv <- 1
        }
        list(
            pVal = pv,
            phase = peakpos[best],
            peak = relpeak[best],
            period = periodlist[best]
        )
    }
}
