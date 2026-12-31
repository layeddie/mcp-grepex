# Yoke context benchmark, 14 December 2026

The proxy reduced the opening request by 19.7%. Repeating a tool after
one search saved cumulative input in the five-call case. One and two calls
cost more. These results apply to the tested catalogue and scripted path.

## Observations

| One-call task, first request | Direct | Proxy |
|---|---:|---:|
| External tools | 100 | 3 |
| All tools | 223 | 126 |
| External definitions, bytes | 24,741 | 780 |
| External definitions, estimated tokens | 5,473 | 178 |
| Request bytes | 121,632 | 97,671 |
| Estimated request tokens | 26,922 | 21,627 |

| Fixture calls | Provider requests, direct / proxy | Direct estimated input | Proxy estimated input | Change |
|---:|---:|---:|---:|---:|
| 1 | 2 / 3 | 53,906 | 65,210 | +20.97% |
| 2 | 3 / 4 | 80,979 | 87,148 | +7.62% |
| 5 | 6 / 7 | 162,534 | 153,355 | −5.65% |

Each search requires another provider request carrying the remaining catalogue
and history. Yoke supplied 123 other tools (19,710 estimated tokens), including
102 with ragex in the name (17,326 tokens, 78,565 bytes). That subset alone
accounts for 87.9% of the existing catalogue by estimated tokens. A native
Ragex experiment should compare full and deferred definitions with the same
permission checks, tool availability and results. This external test leaves
those 102 definitions unchanged.

## Method and limits

Apple M2 Max, macOS 26.7.1 (25G241), Elixir 1.20.5, OTP 29.1.2,
Yoke 0.31.1 with Ragex 0.46.1, Python 3.14.3, tiktoken 0.12.0.
Yoke escript SHA-256 `a567042fcc64e21746746b732d3060519ea870d84cf1626223a63b25f16775d3`.

One recorded pair per workload, direct first. A separate one-call run
reproduced the same request sizes. The harness starts the installed REPL in
temporary workspaces with isolated homes and a fake key, registers the same
100 short synthetic definitions directly or behind the built proxy, and uses
a loopback HTTP responder. The harness selects Allow once for expected fixture
calls. It checks every returned message. The responder scripts the exact actions.
The proxy does one exact-name search then reuses the target. Repeated calls
use distinct messages because Yoke suppressed duplicate requests in a discarded
pilot. No hosted inference or changes to Yoke were required.

Each pair in the [results](../benchmarks/results) is UTF-8 bytes then
o200k_base tokens. Request totals use actual incoming HTTP bodies without
headers. Subsets use compact JSON. Tokenisation boundaries and message formatting
mean subset counts need not sum. These are comparative estimates, with no
provider chat template, caching, billing or completion accounting. Cumulative
input sums over requests and does not describe simultaneous context usage.
The experiment cannot establish model selection accuracy, real inference
latency, or savings when a model searches repeatedly.

## Reproduction on this Mac

Run from the repository root. First install the tokenizer with uv if uncached.
Only use a trusted Yoke executable. The script needs macOS PTYs, a loopback
listener and paths without spaces. It uses the executable directly.

```sh
nix develop -c mix escript.build
export PATH="$HOME/.asdf/installs/elixir/1.20.5-otp-29/bin:$HOME/.asdf/installs/erlang/29.1.2/bin:$PATH"
out=$(mktemp -d)
for n in 1 2 5; do
  uv run --offline --no-project --with tiktoken==0.12.0 --python 3.14 python benchmarks/context.py \
    ~/.yoke/releases/v0.31.1/yoke-darwin-arm64 "$n" > "$out/$n.json" || exit 1
done
python3 benchmarks/summarise.py "$out"
```

Run `python3 benchmarks/summarise.py` alone to check the recorded results.
