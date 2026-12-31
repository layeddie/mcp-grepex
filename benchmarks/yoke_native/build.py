"""Build a disposable comparison with a trusted matching Yoke source and release."""
import hashlib
import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
release, source, work = [Path(p).resolve() for p in sys.argv[1:]]
work.mkdir(mode=0o700)
with zipfile.ZipFile(release) as archive:
    version = re.search(rb'vsn,"([^"]+)"', archive.read("yoke/ebin/yoke.app"))[1].decode()
    patch = {"0.31.1": "yoke.patch", "0.36.1": "yoke-0361.patch", "0.40.0": "yoke-0400.patch"}[version]
    archive.extractall(work / "release")

(work / "version.json").write_text(json.dumps({"version": version}))
modules = []
pins = [
    ("mcp/server_manager", "20bff003d486297d2b6345894471aba7be1b8d7233447846942ddaae41dd3465"),
    ("brain/session", "f4a47c2855ce12e6ef6e5f2afb1292219ba869afc82d629ec08a4c19551b4d1d"),
]
if version == "0.36.1":
    pins = [("mcp/server_manager", "0dd4050f95eca7a4f23e9e9372f6688786027d876f6c36e084f6700e33aca3b4"),
            ("brain/session", "083e197b5965eb4cae52d09bcc281a7f9a3c917cd753e5829cc54c3e607c3b0b")]
elif version == "0.40.0":
    pins = [("mcp/server_manager", "a66304aed8db82b19cb6d270b6ffa6ae7132846e7abd0a480e478e5a4c9261df"),
            ("brain/session", "6037cce421770c13063db33c19dea298fe2ce5bbf8f26e615eba1b6e4596f0bd")]
for path, digest in pins:
    relative = Path("lib/yoke") / (path + ".ex")
    original = (source / relative).read_bytes()
    if hashlib.sha256(original).hexdigest() != digest:
        raise RuntimeError(f"Expected matching unmodified Yoke source for {path}")
    dest = work / relative
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(original)
    modules.append(dest)

subprocess.run(["patch", "-s", "-p1", "-i", HERE / patch], cwd=work, check=True)
ebins = str(work / "release/*/ebin")
out = work / "trial"
subprocess.run(["elixirc", "--ignore-module-conflict", "-pa", ebins, "-o", out,
                ROOT / "lib/mcp_grepex.ex", ROOT / "lib/mcp_grepex/catalogue.ex",
                HERE / "adapter.ex", *modules], cwd=work, check=True)
subprocess.run(["elixir", "-pa", ebins, "-pa", out, HERE / "prompt_test.exs"], check=True, stdout=sys.stderr)
for mode in ("original", "native"):
    launcher = work / mode
    options = ["elixir", "-pa", ebins, "-pa", str(work / "release")]
    if mode == "native":
        options.extend(["-pa", str(out)])
    options.extend(["-e", "Mix.start(); :yoke_escript.main(Enum.map(System.argv(), &String.to_charlist/1))", "--"])
    launcher.write_text("#!/bin/sh\nexec " + shlex.join(options) + ' "$@"\n')
    launcher.chmod(0o700)
