#' TGL kmeans with 'tidy' output
#'
#' @param df a data frame or a matrix. Each row is a single observation and each column is a dimension.
#' the first column can contain id for each observation (if id_column is TRUE),
#' otherwise the rownames are used.
#' @param k number of clusters. Note that in some cases the algorithm might return fewer clusters than k.
#' @param metric distance metric for kmeans++ seeding. can be 'euclid', 'pearson' or 'spearman'
#' @param max_iter maximal number of iterations
#' @param min_delta minimal change in assignments (fraction out of all observations) to continue iterating
#' @param verbose display algorithm messages
#' @param keep_log keep algorithm messages in 'log' field
#' @param id_column \code{df}'s first column contains the observation id. If not set and the first
#' column is character or factor, it will be automatically used as the ID column (with a warning).
#' @param reorder_func function to reorder the clusters. operates on each center and orders by the result. e.g. \code{reorder_func = mean} would calculate the mean of each center and then would reorder the clusters accordingly. If \code{reorder_func = hclust} the centers would be ordered by hclust of the euclidean distance of the correlation matrix, i.e. \code{hclust(dist(cor(t(centers))))}
#' if NULL, no reordering would be done.
#' @param add_to_data return also the original data frame with an extra 'clust' column with the cluster ids ('id' is the first column)
#' @param hclust_intra_clusters run hierarchical clustering within each cluster and return an ordering of the observations.
#' @param seed seed for the c++ random number generator
#' @param use_cpp_random use c++ random number generator instead of R's. This should be used for only for
#' backwards compatibility, as from version 0.4.0 onwards the default random number generator was changed to R.
#'
#' @return list with the following components:
#' \describe{
#'   \item{cluster:}{tibble with `id` column with the observation id (`1:n` if no id column was supplied), and `clust` column with the observation assigned cluster.}
#'   \item{centers:}{tibble with `clust` column and the cluster centers.}
#'   \item{size:}{tibble with `clust` column and `n` column with the number of points in each cluster.}
#'   \item{data:}{tibble with `clust` column the original data frame.}
#'   \item{log:}{messages from the algorithm run (only if \code{keep_log = TRUE}).}
#'   \item{order:}{tibble with 'id' column, 'clust' column, 'order' column with a new ordering if the observations and 'intra_clust_order' column with the order within each cluster. (only if hclust_intra_clusters = TRUE)}
#' }
#'
#' @examples
#' \dontshow{
#' # this line is only for CRAN checks
#' tglkmeans.set_parallel(1)
#' }
#'
#' # create 5 clusters normally distributed around 1:5
#' d <- simulate_data(
#'     n = 100,
#'     sd = 0.3,
#'     nclust = 5,
#'     dims = 2,
#'     add_true_clust = FALSE,
#'     id_column = FALSE
#' )
#'
#' head(d)
#'
#' # cluster
#' km <- TGL_kmeans_tidy(d, k = 5, "euclid", verbose = TRUE)
#' km
#' @seealso \code{\link{TGL_kmeans}}
#'
#' @export
TGL_kmeans_tidy <- function(df,
                            k,
                            metric = "euclid",
                            max_iter = 40,
                            min_delta = 0.0001,
                            verbose = FALSE,
                            keep_log = FALSE,
                            id_column = FALSE,
                            reorder_func = "hclust",
                            add_to_data = FALSE,
                            hclust_intra_clusters = FALSE,
                            seed = NULL,
                            use_cpp_random = FALSE) {
    if (!is.null(seed)) {
        set.seed(seed)
    } else {
        seed <- -1
    }

    if (!(metric %in% c("euclid", "pearson", "spearman"))) {
        cli_abort("{.field metric} must be one of 'euclid', 'pearson' or 'spearman'")
    }

    if (max_iter < 1) {
        cli_abort("{.field max_iter} must be greater than 0")
    }

    if (min_delta < 0 || min_delta > 1) {
        cli_abort("{.field min_delta} must be between 0 and 1")
    }

    if (!is.matrix(df) && !is.data.frame(df)) {
        cli_abort("{.field df} must be a matrix or a data frame")
    }

    if (tibble::is_tibble(df)) {
        df <- as.data.frame(df)
    }

    # Auto-detect character/factor first column as ID
    first_col_is_id_like <- is.data.frame(df) &&
        ncol(df) > 1 &&
        (is.character(df[[1]]) || is.factor(df[[1]]))

    if (first_col_is_id_like && missing(id_column)) {
        cli_warn(c(
            "First column ({.field {colnames(df)[1]}}) is character/factor.",
            "i" = "Assuming it contains row IDs.",
            "i" = "Set {.field id_column=TRUE} to suppress this warning, or {.field id_column=FALSE} if this column should be treated as data."
        ))
        id_column <- TRUE
    }

    # Extract IDs if necessary
    ids <- as.character(seq_len(nrow(df)))
    id_column_name <- "id"
    if (!is.null(rownames(df))) {
        ids <- rownames(df)
    }

    if (id_column) {
        ids <- as.character(df[, 1])
        id_column_name <- colnames(df)[1]
        df <- df[, -1, drop = FALSE]
    }

    if (is.matrix(df) && is.null(colnames(df))) {
        colnames(df) <- paste0("V", seq_len(ncol(df)))
    }

    mat <- df

    # make sure that the input is numeric
    mat <- as.matrix(mat)
    if (!is.numeric(mat)) {
        cli_abort("{.field df} must be numeric.")
    }

    if (any(is.infinite(mat))) {
        cli_abort("{.field df} contains infinite values.")
    }

    if (k < 1) {
        cli_abort("k must be greater than 0")
    }

    if (nrow(mat) < k) {
        cli_abort("number of observations ({.val {nrow(mat)}} must be greater than k ({.val {k}})")
    }

    # Throw an error if there are rows that do not contain any value
    n_not_missing <- rowSums(!is.na(mat))
    if (any(n_not_missing == 0)) {
        all_nas <- which(n_not_missing == 0)
        cli_abort("The following rows contain only missing values: {.val {all_nas}}")
    }

    # The C++ engine only emits progress when verbose = TRUE. When the caller
    # wants the messages captured into the log (keep_log) but not printed, run it
    # with cpp verbose on and capture; otherwise run it silently with no capture.
    run_cpp <- function(cpp_verbose) {
        TGL_kmeans_cpp(
            ids = ids,
            mat = t(mat),
            k = k,
            metric = metric,
            max_iter = max_iter,
            min_delta = min_delta,
            use_cpp_random = use_cpp_random,
            seed = seed,
            verbose = cpp_verbose
        )
    }

    if (verbose) {
        km <- run_cpp(TRUE)
    } else if (keep_log) {
        log <- utils::capture.output(km <- run_cpp(TRUE))
    } else {
        km <- run_cpp(FALSE)
    }

    # Processing the output

    km$centers <- t(km$centers) %>%
        as_tibble(.name_repair = "minimal") %>%
        purrr::set_names(colnames(mat)) %>%
        mutate(clust = 1:n()) %>%
        select(clust, everything()) %>%
        as_tibble()

    km$cluster <- km$cluster %>%
        mutate(clust = clust + 1) %>%
        as_tibble()

    if (k > 1) {
        km <- reorder_clusters(km, func = reorder_func)
    }

    colnames(km$cluster)[1] <- id_column_name

    km$size <- km$cluster %>%
        count(clust) %>%
        ungroup()

    if (keep_log) {
        if (verbose) {
            cli_warn("cannot keep log when {.field verbose=TRUE}")
        } else {
            km$log <- log
        }
    }

    if (add_to_data) {
        km$data <- add_data_to_km_object(df, km$cluster, ids, id_column_name)
        # use the ids as rownames, unless they are not unique (e.g. a matrix with
        # duplicated rownames), in which case the id column is kept
        if (!id_column && !anyDuplicated(km$data$id)) {
            km$data <- as.data.frame(km$data)
            rownames(km$data) <- km$data$id
            km$data <- km$data %>% select(-id)
        }
    }

    if (hclust_intra_clusters) {
        cli_alert_info("running hclust within each cluster")
        # km$data may have moved the ids to rownames, so always rebuild it with an id column
        full_data <- add_data_to_km_object(df, km$cluster, ids, id_column_name)
        # hclust_every_cluster expects the id column to be named "id"; the user's
        # id column may carry any name (id_column = TRUE, or an auto-detected
        # character first column), so normalize it here.
        full_data <- full_data %>%
            select(clust, id = !!id_column_name, everything())
        km$order <- hclust_every_cluster(km, full_data)
    }

    km$metric <- metric
    class(km) <- c("tgl_kmeans", class(km))

    return(km)
}

add_data_to_km_object <- function(df, cluster, ids, id_column_name) {
    # cluster rows are in the input order, so attach them by position: joining by
    # id would duplicate rows when ids are not unique
    df %>%
        as.data.frame() %>%
        # add the ids at id_column_name
        mutate(!!id_column_name := as.character(ids), clust = cluster$clust) %>%
        select(clust, everything()) %>%
        as_tibble()
}


reorder_clusters <- function(km, func = "hclust") {
    # if there is an empty cluster, remove it and renumber the clusters
    empty_clusters <- km$centers %>%
        filter(!(clust %in% km$cluster$clust)) %>%
        pull(clust) %>%
        unique()

    if (length(empty_clusters) > 0) {
        clust_map <- km$centers %>%
            filter(!(clust %in% empty_clusters)) %>%
            mutate(new_clust = 1:n()) %>%
            select(clust, new_clust)

        km$centers <- km$centers %>%
            filter(!(clust %in% empty_clusters)) %>%
            left_join(clust_map, by = "clust") %>%
            mutate(clust = new_clust) %>%
            select(-new_clust)

        km$cluster <- km$cluster %>%
            filter(!(clust %in% empty_clusters)) %>%
            left_join(clust_map, by = "clust") %>%
            mutate(clust = new_clust) %>%
            select(-new_clust)
    }

    if (is.null(func)) {
        return(km)
    }

    if (identical(func, "hclust") ||
        identical(func, hclust)) {
        vars <- apply(km$centers[, -1], 1, var, na.rm = TRUE)
        if (!all(is.na(vars)) && min(vars, na.rm = TRUE) == 0) {
            cli_warn("standard deviation of kmeans center is 0")
            return(km)
        } else {
            cm <- km$centers[, -1] %>%
                t() %>%
                tgs_cor(pairwise.complete.obs = TRUE)

            # we set NA's to zero in order for hclust not to fail when NA's are present in the dist object
            cm[is.na(cm)] <- 0

            centers_hc <- cm %>%
                tgs_dist() %>%
                stats::hclust("ward.D2")

            new_order <- centers_hc$order
        }
    } else {
        new_order <- order(apply(km$centers[, -1], 1, func))
    }

    clust_map <- tibble(clust = km$centers$clust[new_order]) %>% mutate(new_clust = 1:n())

    km$centers <- km$centers %>%
        left_join(clust_map, by = "clust") %>%
        select(-clust) %>%
        select(clust = new_clust, everything()) %>%
        arrange(clust)

    km$cluster <- km$cluster %>%
        left_join(clust_map, by = "clust") %>%
        select(-clust) %>%
        select(id, clust = new_clust)

    return(km)
}

#' kmeans++ with return value similar to R kmeans
#'
#' @inheritParams TGL_kmeans_tidy
#' @return list with the following components:
#' \describe{
#'   \item{cluster:}{A vector of integers (from ‘1:k’) indicating the cluster to which each point is allocated.}
#'   \item{centers:}{A matrix of cluster centers.}
#'   \item{size:}{The number of points in each cluster.}
#'   \item{log:}{messages from the algorithm run (only if \code{keep_log = TRUE}).}
#'   \item{order:}{A vector of integers with the new ordering if the observations. (only if hclust_intra_clusters = TRUE)}
#' }
#'
#' @examples
#' \dontshow{
#' # this line is only for CRAN checks
#' tglkmeans.set_parallel(1)
#' }
#'
#' # create 5 clusters normally distributed around 1:5
#' d <- simulate_data(
#'     n = 100,
#'     sd = 0.3,
#'     nclust = 5,
#'     dims = 2,
#'     add_true_clust = FALSE,
#'     id_column = FALSE
#' )
#'
#' head(d)
#'
#' # cluster
#' km <- TGL_kmeans(d, k = 5, "euclid", verbose = TRUE)
#' names(km)
#' km$centers
#' head(km$cluster)
#' km$size
#' @seealso \code{\link{TGL_kmeans_tidy}}
#' @export
TGL_kmeans <- function(df,
                       k,
                       metric = "euclid",
                       max_iter = 40,
                       min_delta = 0.0001,
                       verbose = FALSE,
                       keep_log = FALSE,
                       id_column = FALSE,
                       reorder_func = "hclust",
                       hclust_intra_clusters = FALSE,
                       seed = NULL,
                       use_cpp_random = FALSE) {
    # Build args list, only including id_column if explicitly set
    args <- list(
        df = df,
        k = k,
        metric = metric,
        max_iter = max_iter,
        min_delta = min_delta,
        verbose = verbose,
        keep_log = keep_log,
        reorder_func = reorder_func,
        seed = seed,
        hclust_intra_clusters = hclust_intra_clusters,
        use_cpp_random = use_cpp_random
    )
    if (!missing(id_column)) {
        args$id_column <- id_column
    }
    res <- do.call(TGL_kmeans_tidy, args)


    km <- list()

    km$cluster <- res$cluster$clust
    # Use the first column of res$cluster (which contains the IDs)
    names(km$cluster) <- res$cluster[[1]]

    km$centers <- as.matrix(res$centers[, -1])

    km$size <- tapply(km$cluster, km$cluster, length)

    if (keep_log) {
        if (verbose) {
            cli_warn("cannot keep log when {.field verbose=TRUE}")
        } else {
            km$log <- res$log
        }
    }

    if (hclust_intra_clusters) {
        km$order <- res$order$order
    }

    return(km)
}


#' Predict cluster assignments for new data
#'
#' Project new observations onto existing k-means cluster centers.
#'
#' @param object A tgl_kmeans result from \code{\link{TGL_kmeans_tidy}}
#' @param newdata A matrix or data frame of new observations. Must have the same
#'   features (columns) as the data used to create the k-means model. If the first
#'   column contains observation IDs (character/factor), it will be used as the id column.
#' @param id_column Does \code{newdata}'s first column contain observation IDs?
#'   If \code{TRUE}, the first column is used as IDs. If \code{FALSE} (default),
#'   the rownames (or row numbers, if there are none) are used as IDs.
#' @param ... Additional arguments (currently unused)
#'
#' @return A tibble with columns: \code{id} (observation identifier) and \code{clust}
#'   (assigned cluster).
#'
#' @details
#' For each observation in \code{newdata}, the function computes the distance to every
#' cluster center and assigns the observation to the nearest center. The distance metric
#' used is the same one that was used when creating the k-means model (\code{"euclid"},
#' \code{"pearson"}, or \code{"spearman"}).
#'
#' Distance formulas (matching the training implementation; \code{n} is the number
#' of dimensions present in both \code{x} and \code{center}):
#' \itemize{
#'   \item \code{euclid}: \code{sqrt(sum((x - center)^2, na.rm = TRUE) / n)}
#'   \item \code{pearson}: \code{-cor(x, center, use = "pairwise.complete.obs")}
#'   \item \code{spearman}: \code{-cor(x, center, method = "spearman", use = "pairwise.complete.obs")}
#' }
#'
#' @examples
#' \dontshow{
#' # this line is only for CRAN checks
#' tglkmeans.set_parallel(1)
#' }
#'
#' # create 5 clusters normally distributed around 1:5
#' data <- simulate_data(n = 100, sd = 0.3, nclust = 5, dims = 10)
#' km <- TGL_kmeans_tidy(data[, -1], k = 5, id_column = FALSE, seed = 60427)
#' new_data <- simulate_data(n = 10, sd = 0.3, nclust = 5, dims = 10)
#' predictions <- predict_tgl_kmeans(km, new_data[, -1])
#' predictions
#'
#' @export
predict_tgl_kmeans <- function(object, newdata, id_column = FALSE, ...) {
    if (!inherits(object, "tgl_kmeans")) {
        cli_abort("{.field object} must be a tgl_kmeans object (result of {.fun TGL_kmeans_tidy})")
    }

    if (!is.matrix(newdata) && !is.data.frame(newdata)) {
        cli_abort("{.field newdata} must be a matrix or a data frame")
    }

    if (tibble::is_tibble(newdata)) {
        newdata <- as.data.frame(newdata)
    }

    # Extract IDs (rownames if present, like TGL_kmeans_tidy)
    ids <- as.character(seq_len(nrow(newdata)))
    if (!is.null(rownames(newdata))) {
        ids <- rownames(newdata)
    }
    if (id_column) {
        ids <- as.character(newdata[, 1])
        newdata <- newdata[, -1, drop = FALSE]
    }

    mat <- as.matrix(newdata)
    if (!is.numeric(mat)) {
        cli_abort("{.field newdata} must be numeric (after removing the id column, if present)")
    }

    # Extract center matrix (remove clust column)
    center_clusts <- object$centers$clust
    center_mat <- as.matrix(object$centers[, -1])

    metric <- object$metric

    # Validate that feature dimensions match
    if (ncol(mat) != ncol(center_mat)) {
        cli_abort(
            "Number of features in {.field newdata} ({.val {ncol(mat)}}) does not match the number of features in the cluster centers ({.val {ncol(center_mat)}})"
        )
    }

    # Compute distances and assign clusters
    n_obs <- nrow(mat)
    n_centers <- nrow(center_mat)

    obs_center_dists <- matrix(NA_real_, n_obs, n_centers)

    if (n_obs > 0L) {
        if (metric == "euclid") {
            # Reproduce the training Euclidean distance exactly: sqrt(sum_sq / n)
            # over the dimensions present in BOTH the observation and the center
            # (see KMeansCenterMeanEuclid::dist). tgs_dist's plain Euclidean
            # disagrees once a center has a missing dimension, so n differs
            # across centers. Computed directly per center (n_centers is small),
            # which also avoids the O(n_obs^2) distance matrix entirely.
            for (j in seq_len(n_centers)) {
                sq <- sweep(mat, 2, center_mat[j, ], "-")^2
                n_overlap <- rowSums(!is.na(sq))
                sum_sq <- rowSums(sq, na.rm = TRUE)
                obs_center_dists[, j] <- ifelse(n_overlap > 0, sqrt(sum_sq / n_overlap), Inf)
            }
        } else {
            # Pearson / Spearman via tgs_cor, in chunks. The previous one-shot
            # approach built a full (n_obs + n_centers)^2 correlation matrix; for
            # n_obs above ~46340, length(df) in stats:::as.matrix.dist overflows
            # integer range (issue #21). Only the obs x centers block of each
            # chunk is used; the chunk x chunk block is computed and discarded.
            # Each obs-to-center correlation is pairwise (independent of the other
            # observations in the chunk), so the result is chunk_size-independent.
            chunk_size <- 1000L
            for (start in seq.int(1L, n_obs, by = chunk_size)) {
                end <- min(start + chunk_size - 1L, n_obs)
                chunk <- mat[start:end, , drop = FALSE]
                n_chunk <- nrow(chunk)

                combined <- cbind(t(chunk), t(center_mat))
                cor_mat <- tgs_cor(combined,
                    pairwise.complete.obs = TRUE,
                    spearman = (metric == "spearman")
                )
                obs_center_dists[start:end, ] <- -cor_mat[
                    seq_len(n_chunk),
                    n_chunk + seq_len(n_centers),
                    drop = FALSE
                ]
            }
        }
    }

    # An observation with no usable overlap with any center has all-NA (pearson/
    # spearman) or all-Inf (euclid) distances and cannot be assigned. Return NA
    # for it rather than crashing (which.min would yield integer(0)) or silently
    # picking the first center.
    assigned_idx <- apply(obs_center_dists, 1, function(d) {
        if (!any(is.finite(d))) {
            return(NA_integer_)
        }
        which.min(d)
    })
    assigned_clusts <- center_clusts[assigned_idx]

    tibble(id = ids, clust = assigned_clusts)
}
