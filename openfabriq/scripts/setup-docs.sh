#!/bin/sh
# Prepares a fresh checkout for the docs check: MkDocs in a virtualenv at .venv (ignored by git).
# Reads requirements-docs.txt. No secret.
set -eu
python3 -m venv .venv
.venv/bin/pip install --quiet --disable-pip-version-check -r requirements-docs.txt
