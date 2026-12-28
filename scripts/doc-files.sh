#!/usr/bin/env bash
# Lists the QA documents of a test-docs folder, NUL-separated, for the scripts that search them.
#
# Why: they used to grep the whole folder. In a real project that was 8,900 files and 280 MB for every search, and
# only 1,300 of them were documents: the rest were saved outputs, scripts and code copies of finished runs.
#
# A run's bundle (`<docs-dir>/runs/…`) gives its Markdown only; elsewhere every file counts, because a project may
# keep older docs in another format. `artifacts/` folders hold evidence, never documents.
#
# Usage: doc-files.sh <docs-dir> | xargs -0 grep -l <pattern> /dev/null
#   (/dev/null: with no documents, GNU xargs still runs grep once, and it would wait for stdin)
set -uo pipefail
dir="${1:?usage: doc-files.sh <docs-dir>}"
[ -d "$dir" ] || { echo "DOCS-DIR-MISSING: $dir" >&2; exit 1; }
runs="${dir%/}/runs"
find "$dir" -type d \( -name artifacts -o -name runs \) -prune -o -type f -print0 2>/dev/null
[ ! -d "$runs" ] || find "$runs" -type d -name artifacts -prune -o -type f -name '*.md' -print0 2>/dev/null
