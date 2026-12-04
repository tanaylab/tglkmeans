#' Simulate normal data for kmeans tests
#'
#' Creates \code{nclust} clusters normally distributed around \code{1:nclust}
#'
#' @param n number of observations per cluster
#' @param sd sd
#' @param nclust number of clusters
#' @param dims number of dimensions
#' @param frac_na fraction of NA in the first dimension
#' @param add_true_clust add a column with the true cluster ids
#' @param id_column add a column with the id
#'
#' @return simulated data
#'
#' @examples
#' simulate_data(n = 100, sd = 0.3, nclust = 5, dims = 2)
#'
#' # add 20% missing data
#' simulate_data(n = 100, sd = 0.3, nclust = 5, dims = 2, frac_na = 0.2)
#'
#' @export
simulate_data <- function(n = 100, sd = 0.3, nclust = 30, dims = 2, frac_na = NULL, add_true_clust = TRUE, id_column = TRUE) {
    data <- purrr::map(1:nclust, ~
        as.data.frame(matrix(rnorm(n * dims, mean = .x, sd = sd), ncol = dims)) %>%
            mutate(true_clust = .x)) %>%
        purrr::list_rbind() %>%
        as_tibble() %>%
        mutate(id = 1:n()) %>%
        select(id, everything(), true_clust)
    if (!is.null(frac_na)) {
        data$V1[sample(1:nrow(data), round(nrow(data) * frac_na))] <- NA
    }

    if (!add_true_clust) {
        data <- data %>% select(-true_clust)
    }
    if (!id_column) {
        data <- as.data.frame(data)
        rownames(data) <- data$id
        data <- data %>% select(-id)
    }

    return(as.data.frame(data))
}

#' Match clusters to true clusters
#'
#' @param data data frame with 'id' and 'true_clust' columns
#' @param res a clustering result that has a 'clust' tibble with 'id' and 'clust' columns
#'   (e.g. attach \code{res$clust <- tibble(id = ..., clust = ...)} to a \code{stats::kmeans} result;
#'   for \code{\link{TGL_kmeans_tidy}} output the 'cluster' tibble is matched by partial name)
#' @param nclust number of clusters
#'
#' @return data frame with matched clusters
#'
#' @export
match_clusters <- function(data, res, nclust) {
    d <- data %>% left_join(res$clust %>% mutate(id = as.numeric(as.character(id))), by = "id")
    # Map each found cluster to the true cluster it overlaps with most. slice_max
    # is grouped by `clust` so every cluster gets its own best match; with_ties =
    # FALSE keeps it to one row per cluster (otherwise a tie would duplicate the
    # joined rows below).
    clust_map <- d %>%
        count(clust, true_clust) %>%
        group_by(clust) %>%
        slice_max(n, n = 1, with_ties = FALSE) %>%
        ungroup()
    d <- d %>% left_join(clust_map %>% select(new_clust = true_clust, clust), by = "clust")
    return(d)
}

#' Test clustering performance
#'
#' @param n number of observations per cluster
#' @param sd standard deviation
#' @param nclust number of clusters
#' @param dims number of dimensions
#' @param method distance metric
#' @param frac_na fraction of NA values
#'
#' @return fraction of correctly classified observations
#'
#' @export
test_clustering <- function(n, sd, nclust, dims = 2, method = "euclid", frac_na = NULL) {
    data <- simulate_data(n = n, sd = sd, nclust = nclust, dims = dims, frac_na = frac_na)
    res <- TGL_kmeans_tidy(data %>% select(id, starts_with("V")), nclust, method, id_column = TRUE, verbose = FALSE)
    mres <- match_clusters(data, res, nclust)
    frac_success <- sum(mres$true_clust == mres$new_clust, na.rm = TRUE) / sum(!is.na(mres$new_clust))
    return(frac_success)
}
