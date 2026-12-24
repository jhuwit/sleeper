standardize_data = function(data) {
  x = y = z = timestamp = NULL
  rm(list = c("x", "y", "z", "timestamp"))
  data = data |>
    dplyr::rename_all(tolower)
  data = data |>
    dplyr::rename(timestamp = dplyr::any_of("time")) |>
    dplyr::rename(timestamp = dplyr::any_of("header_timestamp")) |>
    dplyr::rename(timestamp = dplyr::any_of("header_time_stamp"))

  data = data |>
    dplyr::select(timestamp, x, y, z)
}

remove_python_version = function(modules) {
   modules = sub(">.*", "", modules)
   modules = sub("=.*", "", modules)
   modules = unique(modules)
}

#' @rdname estimate_sleep
#' @param component Python dependency set to check. The default, `"models"`,
#'   checks the modules needed to classify sleep from converted `.npz` models,
#'   which is numpy-only; `"features"` checks only the feature-extraction
#'   modules; `"legacy"` checks the pinned scikit-learn stack needed to read
#'   the original pickled `.sav` models.
#' @export
sl_python_modules_installed = function(
    component = c("models", "features", "legacy")) {
  component = match.arg(component)
  modules = .sleeper_modules_for(component)
  .python_modules_available(modules)
}

# Modules each component needs, with any version bounds stripped: these are
# import names, not install requirements.
.sleeper_modules_for = function(component) {
  modules = switch(
    component,
    features = .sleeper_feature_modules,
    models = .sleeper_model_modules,
    legacy = c(.sleeper_feature_modules, .sleeper_legacy_modules)
  )
  unique(remove_python_version(modules))
}

# Which model files `model_dir` holds. Converted `.npz` models are preferred
# when both are present: they need no pinned scikit-learn.
.sleeper_model_format = function(model_dir) {
  if (length(list.files(model_dir, pattern = "[.]npz$")) > 0) {
    return("npz")
  }
  if (length(list.files(model_dir, pattern = "[.]sav$")) > 0) {
    return("sav")
  }
  NA_character_
}

# `reticulate::py_require()` can only add NEW packages once Python has started;
# it cannot tighten or change a bound that is already registered. So if another
# call initialised Python with a different stack, the requirements registered
# just above were dropped with only a warning, and the import below fails in a
# way that says nothing about the cause. Check explicitly and explain it.
.assert_python_stack = function(component, what) {
  if (.python_modules_available(.sleeper_modules_for(component))) {
    return(invisible(TRUE))
  }
  stop(
    "The Python modules needed for ", what, " are not available.\n",
    "Python can only be configured once per R session, so this usually means ",
    "Python was already started with a different set of requirements (for ",
    "example by an earlier sl_features() or sl_python_modules_installed() ",
    "call).\n",
    "Restart R and call estimate_sleep() first, or use py_estimate_sleep(), ",
    "which runs in a fresh R process.",
    call. = FALSE
  )
}

# `reticulate::py_module_available()` imports each target module. In
# particular, importing scikit-learn loads its native dependencies, which is
# needlessly expensive for an availability check. `importlib` is part of the
# Python standard library; `find_spec()` only checks whether a module can be
# located on Python's import path.
.python_modules_available = function(modules) {
  tryCatch({
    importlib_util = reticulate::import("importlib.util")
    all(vapply(
      modules,
      function(module) !is.null(importlib_util$find_spec(module)),
      logical(1)
    ))
  }, error = function(error) FALSE)
}

#' Get Sleep Features
#'
#' @param data A `data.frame` with columns of `timestamp`, `x`, `y`, `z`
#'
#' @return A `tibble` of times and classification of sleep.
#' @export
#' @examples
#' \donttest{
#' file = system.file("extdata", "example_data.csv.gz", package = "sleeper")
#' if (requireNamespace("readr", quietly = TRUE)) {
#'   data = readr::read_csv(file, n_max = 3600L)
#'   feat = sl_features(data)
#' }
#' }
sl_features = function(data) {

  .py_require_sleeper_features()

  data = standardize_data(data)

  file = system.file("features.py", package = "sleeper")
  feat_env = new.env()
  reticulate::source_python(file, envir = feat_env)

  res = feat_env$compute_features_out(
    data = data,
    time_interval = 30L)
  names(res) = c("times", "ENMO", "angle_z", "LIDS")
  res
}



#' Estimate Sleep from Wrist-Worn Accelerometry
#'
#' @param data A `data.frame` with columns of `timestamp`, `x`, `y`, `z`
#' @param epoch Time in seconds for the time interval estimate
#' @param model_dir path to the folder with models from
#' \doi{10.5281/zenodo.3752645}. Either the converted `.npz` models written by
#'   [sl_convert_models()], which are predicted with numpy alone, or the
#'   original pickled `.sav` models, which additionally need the pinned
#'   `scikit-learn` 0.22.1 stack (see [py_require_sleeper_legacy()]).
#'   Converted models are used when both are present.
#' @param cores Number of workers to use for model prediction. Any non-zero
#'   integer accepted by Python `joblib` is allowed; `-1` uses all available
#'   workers. Defaults to one worker for CRAN compatibility. This applies only
#'   to the legacy `.sav` path; the numpy predictor used for `.npz` models is
#'   vectorised and single-threaded, and ignores `cores`.
#'
#' @return A `tibble` of times and classification of category.
#' @export
#'
#' @examples
#' \donttest{
#'   if (sl_python_modules_installed("models")) {
#'     # Ships converted: prediction needs numpy only.
#'     models = sl_example_model()
#'     if (!is.null(models) && requireNamespace("readr", quietly = TRUE)) {
#'       file = system.file("extdata", "example_data.csv.gz", package = "sleeper")
#'       data = readr::read_csv(file, n_max = 3600L)
#'       # Two minutes is sufficient to demonstrate the workflow and avoids
#'       # applying the forest to the full 12-hour example recording.
#'       try({estimate_sleep(data, model_dir = dirname(models$binary[1]))})
#'     }
#'   }
#' }
estimate_sleep = function(
    data,
    epoch = 30L,
    model_dir,
    cores = 1L) {

  assertthat::assert_that(
    assertthat::is.count(epoch)
  )
  assertthat::assert_that(
    is.numeric(cores),
    length(cores) == 1L,
    is.finite(cores),
    cores == trunc(cores),
    cores != 0,
    msg = "cores must be a non-zero integer"
  )
  data = standardize_data(data)

  model_dir = path.expand(model_dir)
  assertthat::assert_that(
    dir.exists(model_dir),
    msg = "model_dir must be an existing directory"
  )
  model_dir = normalizePath(model_dir, winslash = "/", mustWork = TRUE)

  # Converted `.npz` models are predicted with numpy alone; the original
  # pickled `.sav` models still need the stack that wrote them. Decide from
  # what is actually in `model_dir`, so only one of the two is ever requested.
  format = .sleeper_model_format(model_dir)
  assertthat::assert_that(
    !is.na(format),
    msg = paste0(
      "model_dir contains no model files. Expected converted .npz models ",
      "(see sl_convert_models()) or the original .sav models from ",
      "https://doi.org/10.5281/zenodo.3752645"
    )
  )

  if (format == "npz") {
    py_require_sleeper()
    .assert_python_stack("models", "sleep classification")
    script = "predict_sleep.py"
  } else {
    py_require_sleeper_legacy()
    .assert_python_stack("legacy", "reading pickled .sav models")
    script = "get_sleep_stage.py"
  }

  file = system.file(script, package = "sleeper")
  sleep_env = new.env()
  reticulate::source_python(file, envir = sleep_env)

  res = sleep_env$get_sleep_stage(
    data = data,
    time_interval = epoch,
    modeldir = model_dir,
    mode = "binary",
    cores = cores)

  file = system.file("features.py", package = "sleeper")
  feat_env = new.env()
  reticulate::source_python(file, envir = feat_env)
  times = feat_env$get_resampled_time(data, time_interval = epoch)
  times = c(times)
  # times = unique(lubridate::floor_date(data$timestamp, "30 seconds"))

  output = dplyr::tibble(
    time = times,
    classification = res
  )
  output
}

#' Run `estimate_sleep` with Python
#'
#' @param ... arguments to pass to [estimate_sleep]
#' @param pyenv_function function that loads the forest Python package.
#' By default, it uses [sleeper::py_require_sleeper] to import
#' the package. If this function has an `args` argument, the output of
#' `pyenv_function` will be re-assigned to `args`.
#' @param show Logical, whether to show the standard output on the
#' screen while the child process is running, passed to [callr::r()]
#'
#' @export
#' @returns Output from [sleeper::estimate_sleep()],
#' a `tibble` of times and classification of sleep.
py_estimate_sleep = function(
    ...,
    pyenv_function = function() {
      sleeper::py_require_sleeper()
    },
    show = FALSE) {
  rlang::check_installed("callr")
  steps <- callr::r(
    show = show,
    func = function(..., pyenv_function) {
      args = list(...)
      if ("args" %in% methods::formalArgs(pyenv_function)) {
        args = pyenv_function(args)
      } else {
        pyenv_function()
      }
      res = do.call(sleeper::estimate_sleep, args = args)
    },
    args = list(...,
                pyenv_function = pyenv_function)
  ) # Safely injects data into the process
}
