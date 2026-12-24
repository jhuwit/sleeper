"""Predict sleep stages from converted .npz models, using numpy alone.

This is the counterpart to `export_models.py`. It walks the exported random
forests directly, so prediction needs no scikit-learn, no joblib and no
unpickling -- and therefore no version pins. The arithmetic is the same as
scikit-learn's: each tree contributes its leaf's class distribution, the trees
are averaged within a forest, the folds are averaged across model files, and
the arg-max is taken last.

See `export_models.py` for the file layout.
"""

import json
import os

import numpy as np
import pandas as pd

from features import compute_features

SUPPORTED_FORMAT_VERSIONS = (1,)


def load_forest(path):
    with np.load(path, allow_pickle=False) as data:
        forest = {k: data[k] for k in data.files if k != "meta"}
        meta = json.loads(str(data["meta"]))
    version = meta.get("format_version")
    if version not in SUPPORTED_FORMAT_VERSIONS:
        raise ValueError(
            "%s uses model format version %r, but this version of sleeper "
            "supports %r. Re-run sl_convert_models()."
            % (os.path.basename(path), version, list(SUPPORTED_FORMAT_VERSIONS))
        )
    forest["meta"] = meta
    return forest


def forest_proba(forest, feat):
    """Mean predicted class probability over the forest's trees."""
    mean, scale = forest["scaler_mean"], forest["scaler_scale"]
    X = (np.asarray(feat, dtype=np.float64) - mean) / scale

    left, right = forest["left"], forest["right"]
    feature, threshold = forest["feature"], forest["threshold"]
    value, offsets = forest["value"], forest["node_offset"]

    n_rows = X.shape[0]
    n_trees = len(offsets) - 1
    total = np.zeros((n_rows, value.shape[1]), dtype=np.float64)

    for t in range(n_trees):
        node = np.full(n_rows, offsets[t], dtype=np.int64)
        while True:
            # A leaf stores -1 for both children (scikit-learn's TREE_LEAF).
            active = left[node] != -1
            if not active.any():
                break
            idx = np.flatnonzero(active)
            here = node[idx]
            go_left = X[idx, feature[here]] <= threshold[here]
            node[idx] = np.where(go_left, left[here], right[here])
        total += value[node]

    return total / float(n_trees)


def _fold_proba(model_files, feat):
    """Average predicted probabilities over the given fold model files."""
    out = None
    for fold, path in enumerate(model_files):
        print("Predicting with model " + str(fold + 1))
        proba = forest_proba(load_forest(path), feat)
        out = proba if out is None else out + proba
    return out / float(len(model_files))


def get_sleep_stage(data, time_interval, modeldir, mode, cores=1):
    """Classify each epoch. `cores` is accepted and ignored: the numpy
    predictor is vectorised and single-threaded."""
    if mode == "binary":
        states = ["Wake", "Sleep"]
    else:  # multiclass
        states = ["Wake", "NREM 1", "NREM 2", "NREM 3", "REM"]

    df = pd.DataFrame(data, columns=["timestamp", "x", "y", "z"])
    df["timestamp"] = pd.to_datetime(df["timestamp"], unit="s")

    feat = compute_features(df, time_interval)
    n_epochs = feat.shape[0]

    names = [f for f in os.listdir(modeldir) if f.endswith(".npz")]
    nonwear_files = [os.path.join(modeldir, f) for f in names if "nonwear" in f]
    mode_files = [os.path.join(modeldir, f) for f in names if mode in f]
    if not nonwear_files:
        raise ValueError("no nonwear .npz models found in " + modeldir)
    if not mode_files:
        raise ValueError("no '%s' .npz models found in %s" % (mode, modeldir))

    nw_pred = np.argmax(_fold_proba(nonwear_files, feat), axis=1)
    y_pred = np.argmax(_fold_proba(mode_files, feat), axis=1)
    y_pred = np.array([states[i] for i in y_pred])

    results = np.array(["Nonwear"] * n_epochs)
    results[nw_pred == 0] = y_pred[nw_pred == 0]
    # Plain `str`, not `np.str_`, so reticulate hands R a character vector.
    return [str(state) for state in results]
