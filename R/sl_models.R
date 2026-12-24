model_df = function(model_dir = NULL, folds = 1:5, ext = "sav") {
  binary = nonwear = NULL
  rm(list = c("binary", "nonwear"))
  if (is.null(folds)) {
    folds = 1:5
  }
  ext = sub("^[.]", "", ext)
  files = data.frame(
    fold = folds,
    binary = paste0("fold", folds, "_binary_balanced_RF.", ext),
    nonwear = paste0("fold", folds, "_nonwear_balanced_RF.", ext)
  )
  if (!is.null(model_dir)) {
    model_dir = normalizePath(
      path.expand(model_dir),
      winslash = "/",
      mustWork = FALSE
    )
    files = files |>
      dplyr::mutate(
        binary = file.path(model_dir, binary),
        nonwear = file.path(model_dir, nonwear)
      )
  }
  files
}

#' Check for Downloaded Sleep Models
#'
#' @param model_dir path to the folder with models from
#' \doi{10.5281/zenodo.3752645}
#'
#' @return A logical indicating all folds are downloaded.
#' @export
#' @rdname sl_models
sl_have_models = function(model_dir) {

  check = dir.exists(model_dir)
  # Either format counts: converted `.npz` models (see `sl_convert_models()`)
  # are as usable as the original pickles, and are preferred.
  check = check && any(vapply(c("npz", "sav"), function(ext) {
    files = model_df(model_dir, ext = ext)
    all(file.exists(files$binary)) && all(file.exists(files$nonwear))
  }, logical(1)))
  if (!check) {
    msg = paste0("Some folds are missing. Download the data from: \n",
                 "https://doi.org/10.5281/zenodo.3752645 and unzip the output into ",
                 "a folder.")
    message(msg)
  }
  check
}

#' @rdname sl_models
#' @param quiet argument passed to [curl::curl_download]
#' @param ... additional arguments to pass to [curl::curl_download]
#' @param overwrite logical, if `TRUE` will overwrite existing files
#' @param folds should all model folds be downloaded?  If only some folds,
#' specify that (used almost exclusively for testing).
#' @export
sl_download_models = function(
    model_dir,
    quiet = FALSE,
    ...,
    overwrite = FALSE,
    folds = 1:5) {

  binary = nonwear = NULL
  rm(list = c("binary", "nonwear"))

  files = model_df(model_dir, folds = folds)
  base_url = "https://zenodo.org/records/3752645/files/"
  files = files |>
    dplyr::mutate(
      binary_url = paste0(base_url, basename(binary), "?download=1"),
      nonwear_url = paste0(base_url, basename(nonwear), "?download=1")
    )
  mapply(function(url, destfile) {
    if (!file.exists(destfile) && !overwrite) {
      curl::curl_download(url, destfile, quiet = quiet, ...)
    }
  },
  c(files$binary_url, files$nonwear_url),
  c(files$binary, files$nonwear))
  stopifnot(all(file.exists(c(files$binary, files$nonwear))))
  files
}

#' Compact Example Sleep Models
#'
#' @param model_dir Directory in which to save the example models.
#' @param overwrite Logical; overwrite files that are already present.
#'
#' @return The downloaded model paths, or `NULL` when a download fails.
#' @export
#' @examples
#' models = sl_example_model()
sl_example_model = function(
    model_dir = file.path(tempdir(), "sleeper-example-models"),
    overwrite = FALSE
) {

  # The bundled examples ship converted: they predict with numpy alone, so the
  # examples run anywhere, including on platforms with no scikit-learn 0.22.1
  # wheels (arm64).
  files = paste0("fold2_", c("binary", "nonwear"), "_balanced_RF.npz")
  files = system.file("extdata", files, package = "sleeper")
  dir.create(model_dir, recursive = TRUE, showWarnings = FALSE)
  file.copy(files, file.path(model_dir, basename(files)), overwrite = overwrite)

  files = model_df(model_dir = model_dir, folds = 2, ext = "npz")
  files
}
