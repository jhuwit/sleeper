"""Export pickled scikit-learn sleep models to a version-neutral .npz.

Runs under the LEGACY stack (Python 3.8 / scikit-learn 0.22.1 / numpy < 1.24),
because reading the Sundararajan (2021) pickles needs the version that wrote
them: newer scikit-learn cannot unpickle them at all (the Cython `Tree`
constructor signature changed), and numpy >= 1.24 removed the `np.float` alias
that 0.22.1 uses while unpickling.

The output is plain numpy arrays, which `predict_sleep.py` reads with numpy
alone -- no scikit-learn, no joblib, no pickle, and so no version pinning.

Run this once per model file; see `sl_convert_models()` on the R side.
"""

import json
import os

import numpy as np

# Flat layout: all trees of one forest concatenated into shared arrays, with
# `node_offset` marking where each tree starts. Child indices are stored
# GLOBAL (already offset), except leaves, which keep scikit-learn's -1.
FORMAT_VERSION = 1


def _forest_of(model):
    """The fitted forest, whether or not a search wrapper is around it."""
    forest = getattr(model, "best_estimator_", None)
    return model if forest is None else forest


def export_model(sav_path, npz_path):
    import joblib  # imported lazily: only the legacy stack has it

    scaler, model = joblib.load(sav_path)
    forest = _forest_of(model)
    trees = forest.estimators_

    offsets, left, right, feature, threshold, values = [0], [], [], [], [], []
    for est in trees:
        state = est.tree_.__getstate__()
        nodes = state["nodes"]
        base = offsets[-1]
        n = int(state["node_count"])

        lc = np.asarray(nodes["left_child"][:n], dtype=np.int64)
        rc = np.asarray(nodes["right_child"][:n], dtype=np.int64)
        # Keep -1 (scikit-learn's TREE_LEAF) as -1; offset real children only.
        lc = np.where(lc >= 0, lc + base, -1)
        rc = np.where(rc >= 0, rc + base, -1)
        left.append(lc)
        right.append(rc)
        feature.append(np.asarray(nodes["feature"][:n], dtype=np.int64))
        threshold.append(np.asarray(nodes["threshold"][:n], dtype=np.float64))

        # scikit-learn 0.22 stores weighted class COUNTS per node. Normalising
        # here is what `predict_proba()` does at predict time, and it is also
        # what modern scikit-learn stores. Skipping it silently changes the
        # fold averaging below, so it must happen exactly once -- here.
        val = np.asarray(state["values"][:n], dtype=np.float64)[:, 0, :]
        total = val.sum(axis=1, keepdims=True)
        total[total == 0] = 1.0
        values.append(val / total)

        offsets.append(base + n)

    # Fold `with_mean` / `with_std` into the stored arrays so the predictor can
    # always apply `(x - mean) / scale` without needing the scaler's flags.
    n_feat = len(forest.estimators_[0].tree_.__getstate__()["nodes"]["feature"])
    mean = (np.asarray(scaler.mean_, dtype=np.float64) if scaler.with_mean
            else np.zeros(scaler.scale_.shape[0] if scaler.with_std else n_feat))
    scale = (np.asarray(scaler.scale_, dtype=np.float64) if scaler.with_std
             else np.ones(mean.shape[0]))

    meta = {
        "format_version": FORMAT_VERSION,
        "source_file": os.path.basename(sav_path),
        "n_trees": len(trees),
        "n_features": int(mean.shape[0]),
        "sklearn_version": __import__("sklearn").__version__,
        "numpy_version": np.__version__,
    }

    np.savez_compressed(
        npz_path,
        meta=np.array(json.dumps(meta)),
        classes=np.asarray(forest.classes_),
        node_offset=np.asarray(offsets, dtype=np.int64),
        left=np.concatenate(left),
        right=np.concatenate(right),
        feature=np.concatenate(feature),
        threshold=np.concatenate(threshold),
        value=np.concatenate(values, axis=0),
        scaler_mean=mean,
        scaler_scale=scale,
    )
    return meta


def export_dir(model_dir, output_dir):
    """Convert every .sav in `model_dir`, returning the files written."""
    if not os.path.isdir(output_dir):
        os.makedirs(output_dir)
    written = []
    for name in sorted(os.listdir(model_dir)):
        if not name.endswith(".sav"):
            continue
        out = os.path.join(output_dir, name[: -len(".sav")] + ".npz")
        meta = export_model(os.path.join(model_dir, name), out)
        print("converted %s -> %s (%d trees)" % (name, os.path.basename(out),
                                                 meta["n_trees"]))
        written.append(out)
    return written
