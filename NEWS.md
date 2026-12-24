# sleeper 0.6.0

## Models no longer require `scikit-learn`

* Added `sl_convert_models()`, which converts the pickled `.sav` models from
  Sundararajan (2020) into an `.npz` file of plain numpy arrays.
* `estimate_sleep()` predicts from converted models with numpy alone, walking
  the random forests directly: no `scikit-learn`, no `joblib`, no unpickling.
  Predictions are identical to the original models, verified by a round-trip
  test against `scikit-learn`'s own output.
* `estimate_sleep()` chooses its Python stack from what `model_dir` holds, and
  prefers converted models.  The original `.sav` models still work and still
  use the pinned stack, so existing model directories keep working unchanged.
* Dropped the Python 3.8 pin from the normal workflow.  The package now runs on
  current Python (tested on 3.12 with numpy 2.x and pandas 3.x).  This matters
  beyond tidiness: `scikit-learn` 0.22.1 publishes no arm64 wheels, so the old
  model path could not be provisioned on Apple Silicon at all.
* The bundled compact example models now ship converted, so examples and tests
  run on every platform.  The `.sav` copies were removed: shipping both formats
  exceeded CRAN's tarball size limit, and the converted files are smaller.
* Added `py_require_sleeper_legacy()` for the pinned stack needed to read
  pickles.  `py_require_sleeper()` now registers the numpy-only stack.
* `sl_python_modules_installed()` gained a `"legacy"` component.

## Fixes

* Constrained `numpy` to `< 1.24` in the legacy stack.  numpy 1.24 removed the
  deprecated `np.float` alias used by the pinned `scikit-learn` 0.22.1, so
  loading the models failed with "module 'numpy' has no attribute 'float'".
* `estimate_sleep()` now fails with an explanation when the required Python
  modules are missing.  `reticulate::py_require()` cannot change requirements
  after Python has started, so a call that initialised Python with a different
  stack used to surface as an unrelated `ModuleNotFoundError`.
* `estimate_sleep()` reports an empty `model_dir` instead of failing inside
  Python.
* Fixed feature extraction under current pandas: the deprecated `'S'`
  frequency alias (removed in pandas 3) and an in-place write to a read-only
  array returned under copy-on-write.

## Testing

* Added `tests/testthat/test-predict-npz.R`, an end-to-end test of the numpy
  prediction path against classifications produced by the original pickled
  models.  It runs in the normal CI matrix on all platforms.
* Added `tests/testthat/test-convert-legacy.R` and
  `.github/workflows/python-models.yaml`, a round-trip conversion test on
  ubuntu-latest, where the pinned stack can still be installed.

# sleeper 0.4.0

* Added `sl_example_model()` to bundle compact fold-2 example in package.
* Updated the runnable sleep-estimation example and tests to use a short data
  segment and compact models.
* Reduced the example-only forests to one tree each to keep CRAN example CPU
  time below the checking threshold.


# sleeper 0.3.0

* Initial CRAN submission.
* Added in ability to download individual models
