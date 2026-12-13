"""Run one real client against a synthetic, short-lived Swift test server.
Receive the disposable endpoint on stdin. Never print client output or the URL.
"""
import json
import os
from pathlib import Path
import platform
import select
import subprocess
import sys
import tempfile
import time


def codex(url, env, tmp):
    (tmp / "config.toml").write_text('[mcp_servers.kestrel]\nurl="' + url + '"\n')
    proc = subprocess.Popen(["codex", "app-server"], env=env, cwd=tmp,
                            stdin=-1, stdout=-1, stderr=-3, bufsize=0)

    def request(method, params):
        proc.stdin.write((json.dumps(dict(method=method, id=1, params=params)) + "\n").encode())
        deadline = time.monotonic() + 24
        while time.monotonic() < deadline and select.select([proc.stdout], [], [], max(0, deadline - time.monotonic()))[0]:
            line = proc.stdout.readline()
            if not line:
                break
            reply = json.loads(line)
            if reply.get("id") == 1:
                return reply["result"]
        raise TimeoutError(method)

    try:
        request("initialize", dict(clientInfo=dict(name="kestrel-audit", version="1"),
                                   capabilities=dict(experimentalApi=True)))
        proc.stdin.write(b'{"method":"initialized"}\n')
        info = request("mcpServerStatus/list", {})
        if not any(s["name"] == "kestrel" for s in info["data"]):
            return False
        thread = request("thread/start", dict(ephemeral=True, cwd=str(tmp), approvalPolicy="never", sandbox="read-only"))
        # No turn or provider request. Only the MCP client transport is under test.
        request("mcpServer/tool/call", dict(server="kestrel", threadId=thread["thread"]["id"],
                                            tool="kestrel_get_active_tab", arguments={}))
        return True
    finally:
        proc.terminate()
        proc.wait(timeout=5)


def check(client, endpoint, tmp):
    modules = Path(os.environ["KESTREL_CLIENT_MODULES"])
    env = dict(PATH=str(modules / ".bin") + ":" + os.environ["PATH"], HOME=str(tmp), CODEX_HOME=str(tmp),
               NO_PROXY="127.0.0.1", TERM="dumb", LANG="en_US.UTF-8", DISABLE_TELEMETRY="1",
               CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC="1", KILO_DISABLE_AUTOUPDATE="1",
               XDG_CONFIG_HOME=str(tmp / ".config"), XDG_DATA_HOME=str(tmp / ".local/share"))
    if client == "codex":
        return codex(endpoint, env, tmp)
    executable = client
    if client == "claude":
        arch = "arm64" if platform.machine() == "arm64" else "x64"
        executable = str(modules / f"@anthropic-ai/claude-code-{sys.platform}-{arch}" / "claude")

    def run(*args):
        return subprocess.run([executable, "mcp", *args], env=env, cwd=tmp, stdin=-3,
                              stdout=-1, stderr=-2, check=True, timeout=45).stdout

    if client == "kilo":
        folder = tmp / ".config" / "kilo"
        folder.mkdir(parents=True)
        (folder / "kilo.json").write_text(json.dumps(dict(mcp=dict(kestrel=dict(type="remote", url=endpoint, oauth=False)))))
    else:
        run("add", "--transport", "http", "--scope", "user", "kestrel", endpoint)
    output = run("list").lower()
    return b"kestrel" in output and b"connected" in output


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory() as directory:
            ok = check(sys.argv[1], sys.stdin.readline().strip(), Path(directory))
    except Exception:
        ok = False
    sys.exit(0 if ok else 1)
