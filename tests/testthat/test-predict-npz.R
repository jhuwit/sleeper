# End-to-end test of the normal prediction path: converted .npz models walked
# by `predict_sleep.py` with numpy alone.
#
# This needs no pinned stack and no download -- the compact models in
# inst/extdata ship converted -- so unlike the legacy stack it runs on every
# platform in the CI matrix, arm64 included.

test_that("estimate_sleep runs end to end on the bundled .npz models", {
  skip_on_cran()
  skip_if_not_installed("readr")

  if (!sl_python_modules_installed("models")) {
    if (identical(Sys.getenv("CI"), "true")) {
      fail("Required Python modules could not be provisioned")
    }
    skip("Required Python modules are not available")
  }

  models <- sl_example_model()
  expect_true(all(file.exists(unlist(models[c("binary", "nonwear")]))))
  expect_true(all(grepl("[.]npz$", unlist(models[c("binary", "nonwear")]))))

  file <- system.file("extdata", "example_data.csv.gz", package = "sleeper")
  data <- readr::read_csv(file, n_max = 18000L, show_col_types = FALSE)

  output <- tryCatch(
    estimate_sleep(data, model_dir = dirname(models$binary[1])),
    error = identity
  )
  if (inherits(output, "error")) {
    if (identical(Sys.getenv("CI"), "true")) {
      fail(conditionMessage(output))
    }
    skip(paste("Python prediction is unavailable:", conditionMessage(output)))
  }

  expect_s3_class(output, "data.frame")
  expect_named(output, c("time", "classification"))
  expect_gt(nrow(output), 0L)
  expect_true(all(output$classification %in% c("Wake", "Sleep", "Nonwear")))

  # Reference classification of this segment, produced by the original pickled
  # scikit-learn 0.22.1 models before conversion. The numpy predictor must
  # reproduce it exactly, or the converted models are not equivalent.
  expected <- c(
    "Wake", "Sleep", "Wake", "Wake", "Sleep", "Wake", "Wake", "Wake",
    "Wake", "Wake", "Wake", "Wake", "Wake", "Wake", "Wake", "Sleep",
    "Wake", "Sleep", "Sleep", "Sleep"
  )
  expect_equal(nrow(output), length(expected))
  expect_equal(output$classification, expected)
})

test_that("prediction needs no scikit-learn", {
  skip_on_cran()
  if (!sl_python_modules_installed("models")) {
    skip("Required Python modules are not available")
  }
  # The whole point of the converted format: the prediction stack contains
  # numpy and pandas, and nothing that unpickles scikit-learn estimators.
  expect_false(any(c("joblib", "threadpoolctl", "sklearn") %in%
                     sleeper:::.sleeper_modules_for("models")))
})
