#' Convert Pickled Sleep Models to a Version-Neutral Format
#'
#' Reads the pickled `.sav` models from Sundararajan (2020)
#' \doi{10.5281/zenodo.3752645} and writes each one as an `.npz` file of plain
#' numpy arrays.  [estimate_sleep()] predicts from the converted files with
#' numpy alone, so the converted models need no `scikit-learn`, no `joblib` and
#' no unpickling, and are not tied to a Python or `scikit-learn` version.
#'
#' Conversion itself still needs the stack that wrote the pickles
#' (Python 3.8, `scikit-learn` 0.22.1, `numpy < 1.24`), which
#' [py_require_sleeper_legacy()] registers.  That stack has no arm64 wheels, so
#' conversion must be run on x86_64; the converted models it produces work
#' everywhere.
#'
#' Run this once per set of models.  Because Python can only be configured once
#' per R session, run it in a fresh R session, before anything else starts
#' Python.
#'
#' @param model_dir Directory holding the `.sav` models to convert.
#' @param output_dir Directory to write the `.npz` models to.  Defaults to
#'   `model_dir`, which leaves the originals in place alongside them.
#' @param quiet Logical; suppress per-file progress messages.
#'
#' @returns A character vector of the `.npz` files written, invisibly.
#' @export
#' @examples
#' \donttest{
#'   # Converting the compact bundled models, which ship already converted:
#'   if (sl_python_modules_installed("legacy")) {
#'     sav_dir = tempfile("sleeper-sav-")
#'     dir.create(sav_dir)
#'     out = tempfile("sleeper-npz-")
#'     try({sl_convert_models(sav_dir, out)})
#'   }
#' }
sl_convert_models = function(
    model_dir,
    output_dir = model_dir,
    quiet = FALSE) {

  assertthat::assert_that(
    assertthat::is.string(model_dir),
    dir.exists(model_dir),
    msg = "model_dir must be an existing directory"
  )
  model_dir = normalizePath(
    path.expand(model_dir),
    winslash = "/",
    mustWork = TRUE
  )

  sav = list.files(model_dir, pattern = "[.]sav$")
  assertthat::assert_that(
    length(sav) > 0,
    msg = paste0("No .sav models found in ", model_dir)
  )

  output_dir = path.expand(output_dir)
  dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
  output_dir = normalizePath(output_dir, winslash = "/", mustWork = TRUE)

  # Reading the pickles needs the pinned stack, not the numpy predictor stack.
  py_require_sleeper_legacy()
  .assert_python_stack("legacy", "reading pickled .sav models")

  file = system.file("export_models.py", package = "sleeper")
  export_env = new.env()
  reticulate::source_python(file, envir = export_env)

  if (!quiet) {
    message("Converting ", length(sav), " model(s) from ", model_dir)
  }
  written = export_env$export_dir(model_dir, output_dir)
  written = as.character(unlist(written))

  if (!quiet) {
    message("Wrote ", length(written), " converted model(s) to ", output_dir)
  }
  invisible(written)
}
