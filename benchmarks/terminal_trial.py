"""Drive an isolated Yoke REPL with a loopback responder."""
import os
import pty
import select
import subprocess
import sys
import threading
import time
from http.server import HTTPServer


def run(binary, workspace, home, provider, prompt, command, allowed, finished, errors, rows, expected_rows):
    with HTTPServer(("127.0.0.1", 0), provider) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        master, slave = pty.openpty()
        env = dict(HOME=str(home), PATH=os.environ["PATH"], TERM="xterm-256color", LANG="en_US.UTF-8",
                   YOKE_API_KEY="fake-local-only", ERL_FLAGS="+S 4:4")
        process = subprocess.Popen([str(binary), "--endpoint",
            f"http://127.0.0.1:{server.server_port}/v1/chat/completions", "--model", "fixture"],
            cwd=workspace, env=env, stdin=slave, stdout=slave, stderr=slave, start_new_session=True)
        os.close(slave)
        transcript = bytearray()

        def drain(seconds):
            until = time.monotonic() + seconds
            while time.monotonic() < until and process.poll() is None:
                if select.select([master], [], [], .05)[0]:
                    try:
                        transcript.extend(os.read(master, 65536))
                    except OSError:
                        break

        def send(text):
            if process.poll() is not None:
                raise RuntimeError(transcript.decode(errors="replace")[-1600:])
            os.write(master, text.encode())
            drain(.3)
            os.write(master, b"\r")

        try:
            drain(5)
            if command:
                send("/mcp add bench " + " ".join(command))
            drain(3)
            send(prompt)
            approved = 0
            for _ in range(200):
                drain(.2)
                if b"Select option number (1-8) or enter response:" in transcript:
                    assert approved < len(allowed)
                    assert ("Tool: " + allowed[approved] + "\r").encode() in transcript
                    assert b"1. Allow once (this call only)" in transcript
                    transcript.clear()
                    approved += 1
                    send("1")
                if finished.is_set() or process.poll() is not None:
                    break
            if errors or not finished.is_set():
                print(transcript.decode(errors="replace")[-1800:], file=sys.stderr)
                raise RuntimeError(errors or "no final response")
            assert len(rows) == expected_rows
            return rows
        finally:
            if process.poll() is None:
                drain(.4)
                send("/exit")
                drain(2)
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait()
            os.close(master)
            server.shutdown()
