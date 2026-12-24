example_accelerometer_data <- function() {
  file <- system.file("extdata", "example_data.csv.gz", package = "sleeper")
  # A short segment exercises the feature bridge without parsing the entire
  # 12-hour recording for every test run.
  readr::read_csv(file, n_max = 3600L, show_col_types = FALSE)
}

test_that("standardize_data accepts supported timestamp column names", {
  data <- data.frame(
    Time = 1:2,
    X = 3:4,
    Y = 5:6,
    Z = 7:8,
    extra = 9:10
  )
  standardized <- sleeper:::standardize_data(data)
  expect_named(standardized, c("timestamp", "x", "y", "z"))
  expect_equal(standardized$timestamp, 1:2)

  data <- data.frame(header_time_stamp = 1:2, x = 3:4, y = 5:6, z = 7:8)
  expect_equal(sleeper:::standardize_data(data)$timestamp, 1:2)
})

test_that("Python dependency helpers delegate to reticulate", {
  # Prediction from converted .npz models is numpy-only, so the default
  # "models" set is the feature set: no joblib, threadpoolctl or sklearn.
  expect_true(with_mocked_bindings(
    sl_python_modules_installed(),
    .python_modules_available = function(modules) {
      expect_equal(modules, c("pandas", "numpy", "scipy", "collections"))
      TRUE
    },
    .package = "sleeper"
  ))
  expect_false(with_mocked_bindings(
    sl_python_modules_installed("features"),
    .python_modules_available = function(modules) {
      expect_equal(modules, c("pandas", "numpy", "scipy", "collections"))
      FALSE
    },
    .package = "sleeper"
  ))
  # Only reading the original pickles needs scikit-learn.
  expect_true(with_mocked_bindings(
    sl_python_modules_installed("legacy"),
    .python_modules_available = function(modules) {
      expect_equal(
        modules,
        c("pandas", "numpy", "scipy", "collections",
          "joblib", "threadpoolctl", "sklearn")
      )
      TRUE
    },
    .package = "sleeper"
  ))

  # The normal stack pins nothing: no Python version, no scikit-learn.
  expect_true(with_mocked_bindings(
    py_require_sleeper(),
    py_require = function(packages, ...) {
      expect_equal(packages, c("pandas", "numpy>=1.20", "scipy"))
      expect_false(any(grepl("scikit-learn", packages)))
      expect_false("python_version" %in% names(list(...)))
      TRUE
    },
    .package = "reticulate"
  ))

  # The legacy stack must keep both bounds: scikit-learn 0.22.1 only works on
  # Python 3.8, and it uses the `np.float` alias numpy 1.24 removed.
  expect_true(with_mocked_bindings(
    py_require_sleeper_legacy(),
    py_require = function(packages, python_version, ...) {
      expect_equal(python_version, "3.8")
      expect_true("scikit-learn==0.22.1" %in% packages)
      expect_true("numpy>=1.20,<1.24" %in% packages)
      expect_true("joblib" %in% packages)
      expect_true("threadpoolctl" %in% packages)
      TRUE
    },
    .package = "reticulate"
  ))
})

test_that("the load hook registers feature Python dependencies", {
  expect_true(with_mocked_bindings(
    sleeper:::.onLoad("unused", "sleeper"),
    .py_require_sleeper_features = function(...) TRUE,
    .package = "sleeper"
  ))
})

test_that("feature extraction requests only its Python dependencies", {
  expect_true(with_mocked_bindings(
    sleeper:::.py_require_sleeper_features(),
    py_require = function(packages, ...) {
      expect_equal(packages, c("pandas", "numpy>=1.20", "scipy"))
      # No Python version pin: features.py runs on current Python.
      expect_false("python_version" %in% names(list(...)))
      TRUE
    },
    .package = "reticulate"
  ))
})

test_that("module availability probe does not import target modules", {
  importlib_util = list(
    find_spec = function(module) if (module == "missing") NULL else list()
  )
  expect_true(with_mocked_bindings(
    sleeper:::.python_modules_available(c("numpy", "pandas")),
    import = function(module, ...) {
      expect_equal(module, "importlib.util")
      importlib_util
    },
    .package = "reticulate"
  ))
  expect_false(with_mocked_bindings(
    sleeper:::.python_modules_available(c("numpy", "missing")),
    import = function(module, ...) importlib_util,
    .package = "reticulate"
  ))
})

test_that("sl_features returns named feature output through the Python bridge", {
  skip_if_not_installed("readr")
  fake_source_python <- function(file, envir) {
    assign(
      "compute_features_out",
      function(data, time_interval) list("time", "enmo", "angle", "lids"),
      envir = envir
    )
  }

  features <- with_mocked_bindings(
    sl_features(example_accelerometer_data()),
    source_python = fake_source_python,
    .package = "reticulate"
  )
  expect_named(features, c("times", "ENMO", "angle_z", "LIDS"))
  expect_equal(unname(unlist(features)), c("time", "enmo", "angle", "lids"))
})

test_that("sl_features returns feature matrices when Python is available", {
  skip_on_cran()
  skip_if_not_installed("readr")
  if (!sl_python_modules_installed("features")) {
    if (identical(Sys.getenv("CI"), "true")) {
      fail("Required Python modules could not be provisioned")
    }
    skip("Required Python modules are not available")
  }

  features <- tryCatch(sl_features(example_accelerometer_data()), error = identity)
  if (inherits(features, "error")) {
    if (identical(Sys.getenv("CI"), "true")) {
      fail(conditionMessage(features))
    }
    skip(paste("Python feature extraction is unavailable:", conditionMessage(features)))
  }

  expect_named(features, c("times", "ENMO", "angle_z", "LIDS"))
  expect_true(length(features$times) > 0)
  expect_equal(length(features$times), nrow(features$ENMO))
})

test_that("estimate_sleep combines Python predictions with resampled times", {
  model_dir <- tempfile("sleeper-models-")
  dir.create(model_dir)
  # `estimate_sleep()` chooses its Python stack from what is in `model_dir`;
  # the contents are never read here because `source_python` is mocked.
  file.create(file.path(model_dir, c("fold2_binary_balanced_RF.npz",
                                     "fold2_nonwear_balanced_RF.npz")))
  fake_source_python <- function(file, envir) {
    # Either prediction module exposes `get_sleep_stage()`: the .npz path uses
    # predict_sleep.py, the legacy .sav path get_sleep_stage.py.
    if (basename(file) %in% c("predict_sleep.py", "get_sleep_stage.py")) {
      assign(
        "get_sleep_stage",
        function(data, time_interval, modeldir, mode, cores) {
          expect_equal(cores, -1L)
          c("Wake", "Sleep")
        },
        envir = envir
      )
    } else {
      assign(
        "get_resampled_time",
        function(data, time_interval) c("first", "second"),
        envir = envir
      )
    }
  }

  # Mock the module probe as well, so this stays a pure R-plumbing test and
  # needs no Python at all. test-python-models.R covers provisioning for real.
  output <- with_mocked_bindings(
    with_mocked_bindings(
      estimate_sleep(
        data.frame(timestamp = 1:2, x = 0, y = 0, z = 1),
        epoch = 30L,
        model_dir = model_dir,
        cores = -1L
      ),
      source_python = fake_source_python,
      .package = "reticulate"
    ),
    .python_modules_available = function(modules) TRUE,
    .package = "sleeper"
  )
  expect_equal(output$time, c("first", "second"))
  expect_equal(output$classification, c("Wake", "Sleep"))
})

test_that("estimate_sleep validates epoch and model directory before Python work", {
  data <- data.frame(timestamp = 1, x = 0, y = 0, z = 1)

  expect_error(estimate_sleep(data, epoch = 0L, model_dir = tempdir()))
  expect_error(
    estimate_sleep(data, model_dir = tempdir(), cores = 0L),
    "cores must be a non-zero integer"
  )
  expect_error(
    estimate_sleep(data, epoch = 30L, model_dir = file.path(tempdir(), "missing-models")),
    "model_dir must be an existing directory"
  )
})

test_that("model format is detected from the directory, preferring .npz", {
  model_dir <- tempfile("sleeper-format-")
  dir.create(model_dir)
  expect_true(is.na(sleeper:::.sleeper_model_format(model_dir)))

  file.create(file.path(model_dir, "fold2_binary_balanced_RF.sav"))
  expect_equal(sleeper:::.sleeper_model_format(model_dir), "sav")

  # Converted models win when both are present: they need no pinned stack.
  file.create(file.path(model_dir, "fold2_binary_balanced_RF.npz"))
  expect_equal(sleeper:::.sleeper_model_format(model_dir), "npz")
})

test_that("estimate_sleep reports an empty model directory", {
  model_dir <- tempfile("sleeper-empty-")
  dir.create(model_dir)
  expect_error(
    estimate_sleep(
      data.frame(timestamp = 1:2, x = 0, y = 0, z = 1),
      model_dir = model_dir
    ),
    "contains no model files"
  )
})

test_that("a missing Python stack is reported as a session problem", {
  expect_error(
    with_mocked_bindings(
      sleeper:::.assert_python_stack("models", "sleep classification"),
      .python_modules_available = function(modules) FALSE,
      .package = "sleeper"
    ),
    "Python can only be configured once per R session"
  )
  expect_true(with_mocked_bindings(
    sleeper:::.assert_python_stack("models", "sleep classification"),
    .python_modules_available = function(modules) TRUE,
    .package = "sleeper"
  ))
})

test_that("module sets are correct per component", {
  expect_equal(
    sleeper:::.sleeper_modules_for("features"),
    c("pandas", "numpy", "scipy", "collections")
  )
  expect_equal(
    sleeper:::.sleeper_modules_for("models"),
    c("pandas", "numpy", "scipy", "collections")
  )
  expect_equal(
    sleeper:::.sleeper_modules_for("legacy"),
    c("pandas", "numpy", "scipy", "collections",
      "joblib", "threadpoolctl", "sklearn")
  )
})
