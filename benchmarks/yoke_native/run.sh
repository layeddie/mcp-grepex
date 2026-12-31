#!/usr/bin/env bash
set -euo pipefail
if [ "$#" -ne 2 ]; then
  echo "Usage: bash benchmarks/yoke_native/run.sh YOKE_ESCRIPT YOKE_SOURCE" >&2
  exit 2
fi
export PYTHONDONTWRITEBYTECODE=1
# Resolve asdf shims before Yoke switches to a disposable HOME.
runtime=$(elixir -e 'IO.write(Path.dirname(System.find_executable("elixir")) <> ":" <> Path.join(:code.root_dir(), "bin"))')
export PATH="$runtime:$PATH"
work=$(mktemp -d /tmp/grepex.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
here=$(cd "$(dirname "$0")" && pwd)
python3 "$here/build.py" "$1" "$2" "$work/build"
uv run --no-project --with tiktoken==0.12.0 --python 3.14 python "$here/trial.py" "$work/build"
