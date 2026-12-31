"""Summarise recorded context trials without a tokenizer or Yoke installation."""
import json
import sys
from pathlib import Path

folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent / "results"
print("Calls   Direct bytes   Proxy bytes   Direct tokens   Proxy tokens   Token change")
for count in (1, 2, 5):
    path = folder / f"{count}.json"
    data = json.loads(path.read_text())
    direct, proxy = data["direct"], data["proxy"]
    assert len(direct) == count + 1 and len(proxy) == count + 2
    assert direct[0]["messages"] == proxy[0]["messages"]
    assert all(row["base"] == direct[0]["base"] for row in direct + proxy)
    assert all(row["external"] == 100 for row in direct)
    assert all(row["external"] == 3 for row in proxy)
    db, dt = map(sum, zip(*(row["request"] for row in direct)))
    pb, pt = map(sum, zip(*(row["request"] for row in proxy)))
    print(f"{count:5} {db:14,} {pb:13,} {dt:15,} {pt:14,} {pt/dt-1:+14.2%}")
