#!/usr/bin/env python3
"""Exercise OpenSSH keepalive and tmux recovery using a private loopback sshd."""
import contextlib
import getpass
import os
from pathlib import Path
import select
import shutil
import socket
import subprocess
import struct
import tempfile
import threading
import time

SSH = "/usr/bin/ssh"
IDLE_TIMEOUT = 3
TEST_IDLE = 8


def run(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.PIPE, timeout=10).strip()


def key(name):
    run("/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(name))


@contextlib.contextmanager
def child(args, **kwargs):
    proc = subprocess.Popen(args, **kwargs)
    try:
        yield proc
    finally:
        if proc.poll() is None:
            proc.kill()
        proc.wait(timeout=3)
        for stream in (proc.stdin, proc.stdout, proc.stderr):
            if stream is not None:
                stream.close()


def wait_listen(port, proc):
    deadline = time.monotonic() + 4
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise RuntimeError(proc.stderr.read().decode())
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                return
        except ConnectionRefusedError:
            time.sleep(0.04)
    raise RuntimeError("sshd did not start")


@contextlib.contextmanager
def relay(upstream):
    with socket.create_server(("127.0.0.1", 0)) as listener:
        def forward():
            try:
                with listener.accept()[0] as client, socket.create_connection(("127.0.0.1", upstream)) as server:
                    peers = {client: server, server: client}
                    while True:
                        ready = select.select([client, server], [], [], IDLE_TIMEOUT)[0]
                        if not ready:
                            return
                        for source in ready:
                            data = source.recv(65536)
                            if not data:
                                return
                            peers[source].sendall(data)
            except (EOFError, OSError):
                return

        thread = threading.Thread(target=forward, daemon=True)
        thread.start()
        yield listener.getsockname()[1]


def line(proc):
    if not select.select([proc.stdout], [], [], 4)[0]:
        raise RuntimeError("ssh command did not respond")
    value = proc.stdout.readline()
    if not value:
        raise RuntimeError(proc.stderr.read().decode())
    return value.strip()


def quote(arg):
    return "'" + str(arg).replace("'", "'\"'\"'") + "'"


def main():
    with tempfile.TemporaryDirectory(prefix="harbor-ssh-", dir="/tmp") as temp:
        root = Path(temp)
        host = root / "host"
        client = root / "client"
        key(host)
        key(client)
        known = root / "known_hosts"
        known.write_text("harbor-test " + host.with_suffix(".pub").read_text())
        with socket.create_server(("127.0.0.1", 0)) as reserved:
            port = reserved.getsockname()[1]
        config = root / "sshd_config"
        config.write_text("\n".join([
            "ListenAddress 127.0.0.1", f"Port {port}", f"HostKey {host}",
            f"PidFile {root / 'sshd.pid'}", f"AuthorizedKeysFile {client.with_suffix('.pub')}",
            "StrictModes no", "PasswordAuthentication no", "KbdInteractiveAuthentication no",
            "UsePAM no", "AllowTcpForwarding yes",
            "Subsystem sftp /usr/libexec/sftp-server", "",
        ]))

        def ssh(port, interval, *args, command=()):
            return [SSH, "-F", "/dev/null", "-i", str(client), "-p", str(port), "-l", getpass.getuser(),
                    "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "HostKeyAlias=harbor-test",
                    "-o", f"UserKnownHostsFile={known}", "-o", "StrictHostKeyChecking=yes",
                    "-o", f"ServerAliveInterval={interval}", "-o", "ServerAliveCountMax=3",
                    "-o", "TCPKeepAlive=yes", *args, "--", "127.0.0.1", *command]

        with child(["/usr/sbin/sshd", "-D", "-e", "-f", str(config)], stderr=subprocess.PIPE) as daemon:
            wait_listen(port, daemon)
            with relay(port) as idle_port, relay(port) as alive_port:
                command = ("printf 'ready\\n'; cat",)
                io = {"stdin": subprocess.PIPE, "stdout": subprocess.PIPE, "stderr": subprocess.PIPE}
                with child(ssh(idle_port, 0, "-T", command=command), **io) as idle:
                    with child(ssh(alive_port, 1, "-T", command=command), **io) as alive:
                        assert line(idle) == b"ready"
                        assert line(alive) == b"ready"
                        time.sleep(TEST_IDLE)
                        assert idle.poll() == 255, f"expected idle disconnect, status {idle.poll()}"
                        alive.stdin.write(b"still-connected\n")
                        alive.stdin.flush()
                        assert line(alive) == b"still-connected"
            print(f"PASS: {IDLE_TIMEOUT}s idle relay disconnected SSH without application keepalive; "
                  f"1s keepalive still passed traffic after {TEST_IDLE}s.", flush=True)

            tmux = shutil.which("tmux", path="/opt/homebrew/bin:/usr/local/bin:/usr/bin")
            if tmux is None:
                raise RuntimeError("tmux is needed for the recovery check")
            session = [tmux, "-f", "/dev/null", "-S", str(root / "tmux")]
            work = "harbor-test"
            socket_path = str(root / "ssh")
            def cleanup_tmux():
                subprocess.run([*session, "kill-server"], capture_output=True, timeout=5)
            remote = "exec " + " ".join(map(quote, [*session, "new-session", "-A", "-s", work]))
            try:
                with child(ssh(port, 1, "-tt", "-M", "-S", socket_path, command=(remote,)),
                           stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           env={**os.environ, "TERM": "xterm-256color"}) as connection:
                    deadline = time.monotonic() + 5
                    while True:
                        try:
                            before = run(*session, "display-message", "-p", "-t", work, "#{session_id}")
                            clients = run(*session, "list-clients", "-t", work)
                            if clients and os.path.exists(socket_path):
                                break
                        except subprocess.CalledProcessError:
                            pass
                        if connection.poll() is not None:
                            raise RuntimeError((connection.stderr.read() + connection.stdout.read()).decode(errors="replace"))
                        if time.monotonic() > deadline:
                            raise RuntimeError("tmux did not attach")
                        time.sleep(0.05)
                    channel = [
                        SSH, "-F", "/dev/null", "-T", "-o", "BatchMode=yes",
                        "-o", "ControlMaster=no", "-o", "ProxyCommand=/usr/bin/false",
                        "-S", socket_path, "-p", str(port), "-l", getpass.getuser(),
                        "-s", "--", "127.0.0.1", "sftp",
                    ]
                    with child(channel, **io) as sftp:
                        sftp.stdin.write(struct.pack(">IBI", 5, 1, 3))
                        sftp.stdin.flush()
                        if not select.select([sftp.stdout], [], [], 5)[0]:
                            raise RuntimeError("SFTP handshake timed out")
                        reply = sftp.stdout.read(9)
                        if len(reply) != 9 or struct.unpack(">BI", reply[4:9]) != (2, 3):
                            detail = sftp.stderr.read().decode() if sftp.poll() is not None else ""
                            raise RuntimeError(f"Unexpected SFTP reply {reply.hex()}: {detail}")
                    print("PASS: SFTP negotiated over the existing SSH master, with direct network fallback disabled.",
                          flush=True)
                    connection.kill()
                    connection.wait(timeout=3)
                Path(socket_path).unlink(missing_ok=True)
                with child(ssh(port, 1, "-tt", "-M", "-S", socket_path, command=(remote,)),
                           stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           env={**os.environ, "TERM": "xterm-256color"}) as reconnected:
                    deadline = time.monotonic() + 5
                    while not os.path.exists(socket_path):
                        if time.monotonic() > deadline:
                            raise RuntimeError("SSH did not reconnect")
                        time.sleep(0.05)
                    assert run(*session, "display-message", "-p", "-t", work, "#{session_id}") == before
                    assert reconnected.poll() is None
            finally:
                cleanup_tmux()
            print("PASS: disconnecting the SSH client and reconnecting reattached the same tmux session.", flush=True)


if __name__ == "__main__":
    main()
