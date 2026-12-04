hclust_every_cluster <- function(km, df) {
    # df has the columns clust, id and then the data. Rows are handled by position
    # (ids are not necessarily unique), without adding a helper column that could
    # clash with a data column.
    data_mat <- as.matrix(df[, -1:-2, drop = FALSE])
    intra_clust_order <- integer(nrow(df))
    for (rows in split(seq_len(nrow(df)), df$clust)) {
        dist <- data_mat[rows, , drop = FALSE] %>%
            t() %>%
            tgs_cor(pairwise.complete.obs = TRUE, spearman = TRUE) %>%
            tgs_dist()

        if (length(dist) == 0 || any(is.na(dist))) {
            intra_clust_order[rows] <- seq_along(rows)
        } else {
            hc <- hclust(dist, method = "ward.D2")
            # hc$order maps dendrogram position -> observation; we need the
            # inverse (observation -> position) so that arranging by
            # intra_clust_order reproduces the dendrogram leaf order.
            intra_clust_order[rows] <- order(hc$order)
        }
    }

    # position of each row when sorted by cluster and then by its dendrogram order
    ord <- order(df$clust, intra_clust_order)
    tibble(
        id = df$id,
        clust = df$clust,
        order = order(ord),
        intra_clust_order = intra_clust_order
    )
}
