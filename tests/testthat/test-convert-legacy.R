# Round-trip test for `sl_convert_models()`: pickle -> .npz -> numpy
# prediction, checked against what scikit-learn itself predicts.
#
# This is the test that pins down the conversion's correctness. The subtle way
# to get it wrong is silent: scikit-learn 0.22.1 stores weighted class COUNTS
# in each node, while the exported format stores normalised probabilities. Copy
# the counts across unchanged and nothing errors -- the forest average is just
# quietly weighted by node sample counts instead of being a mean of
# probabilities, which flips a fraction of the labels.
#
# It needs the pinned legacy stack (Python 3.8, scikit-learn 0.22.1,
# numpy < 1.24), which has no arm64 wheels, so it is opt-in via
# SLEEPER_TEST_PYTHON_MODELS=true and runs in .github/workflows/python-models.yaml
# on ubuntu-latest only.
#
# The .sav fixture is built here rather than shipped: the package no longer
# contains pickled models, and a fixture written by the same scikit-learn that
# wrote the real ones is a faithful stand-in.

skip_unless_legacy_requested = function() {
  skip_on_cran()
  skip_if_not(
    identical(Sys.getenv("SLEEPER_TEST_PYTHON_MODELS"), "true"),
    "Set SLEEPER_TEST_PYTHON_MODELS=true to run the legacy conversion test"
  )
  py_require_sleeper_legacy()
  if (!sl_python_modules_installed("legacy")) {
    fail("The legacy scikit-learn stack could not be provisioned")
  }
}

test_that("converted models reproduce scikit-learn's predictions exactly", {
  skip_unless_legacy_requested()

  sav_dir <- tempfile("sleeper-sav-")
  dir.create(sav_dir)
  npz_dir <- tempfile("sleeper-npz-")
  sav <- file.path(sav_dir, "fold1_binary_balanced_RF.sav")
  xt <- file.path(sav_dir, "xt.npy")
  ref <- file.path(sav_dir, "ref.npy")

  # Build a model with the same structure as the Sundararajan files: a
  # StandardScaler and a multi-tree forest inside a search wrapper.
  reticulate::py_run_string(sprintf(
    paste(
      "import numpy as np, joblib",
      "from sklearn.preprocessing import StandardScaler",
      "from sklearn.ensemble import RandomForestClassifier",
      "from sklearn.model_selection import RandomizedSearchCV",
      "rs = np.random.RandomState(0)",
      "X = rs.randn(300, 36)",
      "y = (X[:, 0] + 0.5 * X[:, 3] + rs.randn(300) > 0).astype(int)",
      "sc = StandardScaler().fit(X)",
      "cv = RandomizedSearchCV(RandomForestClassifier(random_state=1),",
      "                        {'n_estimators': [8], 'max_depth': [4, 6]},",
      "                        n_iter=2, cv=3, random_state=3)",
      "cv = cv.fit(sc.transform(X), y)",
      "joblib.dump([sc, cv], r'%s')",
      "Xt = rs.randn(120, 36)",
      "np.save(r'%s', Xt)",
      "np.save(r'%s', cv.predict_proba(sc.transform(Xt)))",
      sep = "\n"
    ),
    sav, xt, ref
  ))

  written <- sl_convert_models(sav_dir, npz_dir, quiet = TRUE)
  expect_length(written, 1L)
  expect_true(file.exists(written[1]))
  expect_match(written[1], "fold1_binary_balanced_RF[.]npz$")

  # Predict from the converted file with the numpy-only predictor and compare
  # against scikit-learn's own probabilities for the same inputs.
  reticulate::py_run_string(sprintf(
    paste(
      "import sys, numpy as np",
      "sys.path.insert(0, r'%s')",
      "import predict_sleep",
      "forest = predict_sleep.load_forest(r'%s')",
      "proba = predict_sleep.forest_proba(forest, np.load(r'%s'))",
      "reference = np.load(r'%s')",
      "max_abs_diff = float(np.abs(proba - reference).max())",
      "label_agreement = float((proba.argmax(1) == reference.argmax(1)).mean())",
      "n_trees = int(forest['meta']['n_trees'])",
      sep = "\n"
    ),
    system.file(package = "sleeper"), written[1], xt, ref
  ))

  expect_equal(reticulate::py$n_trees, 8L)
  expect_equal(reticulate::py$label_agreement, 1)
  expect_lt(reticulate::py$max_abs_diff, 1e-12)
})

test_that("sl_convert_models validates its inputs", {
  expect_error(
    sl_convert_models(file.path(tempdir(), "sleeper-not-a-directory")),
    "model_dir must be an existing directory"
  )
  empty <- tempfile("sleeper-no-sav-")
  dir.create(empty)
  expect_error(sl_convert_models(empty), "No .sav models found")
})
