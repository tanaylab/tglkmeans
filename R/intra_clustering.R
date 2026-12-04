hclust_every_cluster <- function(km, df) {
    # rows are matched back by position (idx): ids are not necessarily unique
    df <- df %>% mutate(idx = seq_len(n()), .before = 1)
    all_hc <- df %>%
        dplyr::group_split(clust) %>%
        purrr::map(function(x) {
            ids <- x$id
            dist <- as.matrix(x %>% select(-idx, -clust, -id)) %>%
                t() %>%
                tgs_cor(pairwise.complete.obs = TRUE, spearman = TRUE) %>%
                tgs_dist()

            if (length(dist) == 0 || any(is.na(dist))) {
                return(tibble(idx = x$idx, intra_clust_order = seq_along(ids)))
            }

            hc <- hclust(dist, method = "ward.D2")
            # hc$order maps dendrogram position -> observation; we need the
            # inverse (observation -> position) so that arranging by
            # intra_clust_order reproduces the dendrogram leaf order.
            return(tibble(idx = x$idx, intra_clust_order = order(hc$order)))
        }) %>%
        purrr::list_rbind()

    res <- df %>%
        select(idx, id, clust) %>%
        left_join(all_hc, by = "idx") %>%
        arrange(clust, intra_clust_order) %>%
        mutate(order = 1:n()) %>%
        arrange(idx) %>%
        select(id, clust, order, intra_clust_order)
    return(res)
}
