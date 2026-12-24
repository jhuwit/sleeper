Compact inference models derived from Zenodo record 3752645.
Each file retains the first tree from the original fold-2 best random forest.
They are intended for fast examples/development only; validate accuracy before research use.

Stored in sleeper's converted .npz format (plain numpy arrays; see
inst/export_models.py). Predictions from these files are made by
inst/predict_sleep.py with numpy alone, and were verified to match the
original pickled scikit-learn 0.22.1 models exactly.
