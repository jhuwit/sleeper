# Regenerate the compact example models shipped in inst/extdata.
#
# The bundled models are the first tree of the original fold-2 forests from
# Zenodo record 3752645, stored in sleeper's converted .npz format. This script
# rebuilds them from the pickles.
#
# Run it in a FRESH R session on an x86_64 machine: reading the pickles needs
# scikit-learn 0.22.1, which has no arm64 wheels and only supports Python 3.8,
# and Python can only be configured once per R session.
#
#   Rscript data-raw/convert_bundled_models.R /path/to/zenodo/models
#
# The pickled .sav files are deliberately NOT kept in the package: shipping
# both formats pushes the tarball over CRAN's 5 MB limit, and the converted
# files are both smaller and usable without a pinned Python stack.

args = commandArgs(trailingOnly = TRUE)
if (length(args) < 1) {
  stop("usage: convert_bundled_models.R <dir with fold2_*_balanced_RF.sav>")
}
sav_dir = args[[1]]
out_dir = file.path("inst", "extdata")

devtools::load_all(".")

written = sl_convert_models(sav_dir, out_dir)
message("Wrote:\n  ", paste(written, collapse = "\n  "))

# Verify the converted models reproduce the pickles before committing them.
message(
  "Now check parity: run tests/testthat/test-convert-legacy.R with\n",
  "SLEEPER_TEST_PYTHON_MODELS=true, and the end-to-end expectations in\n",
  "tests/testthat/test-predict-npz.R."
)
