#!/usr/bin/env bash
# Local Yoke v0.37.1 overlay. Scripted loopback provider, no hosted requests.
set -euo pipefail
cd "$(dirname "$0")/../.."
release=${1:-"$HOME/.yoke/releases/v0.37.1"}
# Resolve shims before the terminal trial switches to an empty HOME.
if [[ "$(command -v elixir)" == */shims/elixir ]]; then
  elixir_root=$(asdf where elixir)
  erlang_root=$(asdf where erlang)
  export PATH="$elixir_root/bin:$erlang_root/bin:$PATH"
fi
elixir -pa "$release/grepex/ebin" benchmarks/yoke_native/prompt_test.exs >&2
elixir -pa "$release/grepex/ebin" benchmarks/yoke_native/graph_test.exs "$release/provider-tools.json" >&2
exec uv run --offline --no-project --with tiktoken==0.12.0 --python 3.14 python "$release/trial.py" "$release"
