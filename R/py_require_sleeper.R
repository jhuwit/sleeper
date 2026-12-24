# Python requirements used by feature extraction.  Keep this separate from
# the classifier requirements: importing scikit-learn is unnecessary when a
# user only wants `sl_features()`.
.sleeper_feature_packages = c(
  "pandas",
  "numpy>=1.20",
  "scipy"
)

# Module names are separate from package requirements: `collections` is part
# of Python's standard library and is imported by `utils.py`, so uv must not
# be asked to install it.
.sleeper_feature_modules = c(
  "pandas",
  "numpy>=1.20",
  "scipy",
  "collections"
)

# Prediction from converted `.npz` models needs nothing beyond the feature
# stack: `predict_sleep.py` walks the forests with numpy alone, so there is no
# unpickling, no scikit-learn, and nothing to pin.
.sleeper_model_modules = .sleeper_feature_modules

# Reading the ORIGINAL pickled `.sav` models still needs the exact versions
# that wrote them.  scikit-learn 0.22.1 only publishes wheels up to Python 3.8
# (and none for arm64), and it uses the `np.float` alias that numpy 1.24
# removed, so numpy must stay below 1.24 here.  Do not relax either bound:
# they describe what the pickles require, not a preference.  This stack is
# needed only to CONVERT models -- see [sl_convert_models()] -- after which
# the numpy predictor above is used instead.
.sleeper_legacy_packages = c(
  "joblib",
  "threadpoolctl",
  "scikit-learn==0.22.1",
  # `.sleeper_feature_packages` deliberately leaves numpy unbounded: only the
  # pinned scikit-learn needs the ceiling.
  "numpy>=1.20,<1.24"
)

.sleeper_legacy_modules = c(
  "joblib",
  "threadpoolctl",
  "sklearn"
)

.sleeper_legacy_python_version = "3.8"

#' Command for `py_require` for the full `sleeper` workflow
#'
#' `py_require_sleeper()` registers what the normal workflow needs: feature
#' extraction and prediction from converted `.npz` models, which is numpy-only
#' and runs on current Python.
#'
#' `py_require_sleeper_legacy()` registers the pinned stack needed to read the
#' original pickled `.sav` models (Python 3.8, scikit-learn 0.22.1,
#' numpy < 1.24).  Use it only to convert models with [sl_convert_models()], or
#' to predict directly from `.sav` files.
#'
#' @param ... arguments to pass to [reticulate::py_require()]
#'
#' @returns A logical value indicating whether the package is available.
#' @export
py_require_sleeper = function(...) {
  reticulate::py_require(
    packages = .sleeper_feature_packages,
    ...)
}

#' @rdname py_require_sleeper
#' @export
py_require_sleeper_legacy = function(...) {
  reticulate::py_require(
    packages = c(.sleeper_feature_packages, .sleeper_legacy_packages),
    python_version = .sleeper_legacy_python_version,
    ...)
}

# Register only the packages imported by `features.py`. This deliberately is
# not exported; `py_require_sleeper()` remains the public full installer.
.py_require_sleeper_features = function(...) {
  reticulate::py_require(
    packages = .sleeper_feature_packages,
    ...)
}
