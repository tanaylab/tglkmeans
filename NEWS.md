# tglkmeans 0.6.0

Bug fixes. Some of these change results for a fixed seed:

* Fix: the `pearson` metric assigned every point to its *least* correlated center. The distance returned the correlation instead of its negative.
* Fix: the `spearman` metric gave nondeterministic (wrong) results with more than one thread, because the rank buffers were shared between threads.
* Fix: `downsample_matrix` used the same random stream for every column, so columns with the same total were downsampled identically. Each column now gets its own stream.
* Fix: `hclust_intra_clusters = TRUE` ordered observations by the inverse of the dendrogram order. It also failed when the id column was not named "id" and on single-observation clusters.
* Fix: matrices without column names failed.
* Fix: reordering the clusters failed with "object 'new_order' not found" when a center had zero variance.
* Fix: `add_to_data = TRUE` failed for matrix input.
* Fix: `use_cpp_random = TRUE` without a `seed` always used the same seed.
* The `euclid` distance with missing values is now the root mean square over the observed coordinates (`sqrt(sum / n)` instead of `sqrt(sum) / n`). Results without missing values are unchanged.
* Lower memory use when reassigning: no more k x n votes matrix. Fixed a memory leak of the centers and possible out-of-bounds seed picks.

# tglkmeans 0.5.4

* Fixed usage of more than 2 cores when testing on CRAN. 

# tglkmeans 0.5.3

* Fix: colnames and rownames were removed in `downsample_matrix` function.

# tglkmeans 0.5.2

* Fixed docs. 

# tglkmeans 0.5.1

* Fix: `cluster` slot ids were corrupted when data was a tibble and `id_column` was `TRUE`.
* Fix: ids were not used when `id_column` was `FALSE` and data had rownames.

# tglkmeans 0.5.0

* Added `dowsample_matrix` function to downsample the columns of a count matrix to a target number. 

# tglkmeans 0.4.0

* Default of `id_column` parameter was changed to `FALSE`. Note that this is a breaking change, and if you want to use an id column, you need to set it explicitly to `TRUE`.
* Use R random number generator instead of C++11 random number generator. For backwards compatibility, the old random number generator can be used by setting `use_cpp_random` to `TRUE`.
* Added parallelization using `RcppParallel`. 

# tglkmeans 0.3.12

* Added validity checks for `k` and the number of observations. 

# tglkmeans 0.3.11

* Changed pkgdoc, see: https://github.com/r-lib/roxygen2/issues/1491.

# tglkmeans 0.3.10

* Removed broken link to one of the references in the description.

# tglkmeans 0.3.9

* Remove empty clusters. This may happen when the number of clusters is larger than the number of observations, and currently caused an error in the reordering step.

# tglkmeans 0.3.8

* Removed C++11 specification + require R >= 4.0.0.

# tglkmeans 0.3.6

* Fixed error on debian systems. 

# tglkmeans 0.3.5

* Changed errors from cpp to 1 based indexing.
* fix: loading the package failed on machines with a single core. 

# tglkmeans 0.3.4 

* First CRAN release.

# tglkmeans 0.3.3

* Set NA values to zeros in correlation matrix when reordering clusters 
(avoid crashing on some datasets with NA's in the `dist` object)

# tglkmeans 0.3.1

* Use rownames when exist.
* Do not fail when "id" column doesn't exist (warn instead).

# tglkmeans 0.3.0

* Removed bootstrapping (it was causing a lot of problems in travis testing and almost wasn't used).
* Added a `NEWS.md` file to track changes to the package.
