"""Drive a context-mode MCP server over stdio and check its core tools.

Usage: context-mode-mcp-probe.py COMMAND [ARG...]

The server does not exit when stdin closes, so the probe stops it after the
last reply.
"""

import json
import select
import subprocess
import sys
import time

TIMEOUT_SECONDS = 30
MARKER = "_".join(["CONTEXT", "MODE", "RUNTIME", "INDEXED"])


def main() -> None:
    server = subprocess.Popen(
        sys.argv[1:],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
    )
    next_id = 0

    def request(method: str, params: dict) -> dict:
        nonlocal next_id
        next_id += 1
        message = {"jsonrpc": "2.0", "id": next_id, "method": method, "params": params}
        server.stdin.write(json.dumps(message) + "\n")
        server.stdin.flush()
        deadline = time.monotonic() + TIMEOUT_SECONDS
        while time.monotonic() < deadline:
            ready, _, _ = select.select([server.stdout], [], [], deadline - time.monotonic())
            if not ready:
                break
            line = server.stdout.readline()
            if line == "":
                raise SystemExit(f"{method}: server exited with {server.wait()}")
            reply = json.loads(line)
            if reply.get("id") == next_id:
                if "error" in reply:
                    raise SystemExit(f"{method}: {reply['error']}")
                return reply["result"]
        raise SystemExit(f"{method} timed out")

    def call(tool: str, arguments: dict) -> str:
        result = request("tools/call", {"name": tool, "arguments": arguments})
        text = json.dumps(result)
        if result.get("isError"):
            raise SystemExit(f"{tool} failed: {text}")
        return text

    try:
        request(
            "initialize",
            {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": {"name": "context-mode-probe", "version": "1"},
            },
        )
        server.stdin.write(json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n")
        server.stdin.flush()

        # The code builds the marker, so only the run output contains it.
        code = "console.log(" + json.dumps(MARKER.split("_")) + ".join('_'))"
        if MARKER not in call("ctx_execute", {"language": "javascript", "code": code}):
            raise SystemExit("ctx_execute output lacks the marker")

        call("ctx_index", {"content": f"# Probe\n\n{MARKER}\n", "source": "probe"})
        if MARKER not in call("ctx_search", {"queries": [MARKER]}):
            raise SystemExit("ctx_search did not find the indexed marker")
    finally:
        server.kill()
        server.wait()


if __name__ == "__main__":
    main()
