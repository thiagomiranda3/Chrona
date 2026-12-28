"""Optional end-to-end HTTPS check for the Chrona synthetic statement on macOS.

Run with CHRONA_PROXY_TEST=1 swift test --filter proxyServesSyntheticSnapshot.
No system configuration, DNS, trust store, real account or public interface is used.
"""
from http.client import HTTPResponse
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import re
import socket
import ssl
import subprocess
import sys
import time


def verify(directory: Path, port: int, path: str) -> None:
    with socket.socket() as local:
        local.bind(("127.0.0.1", 0))
        listen = local.getsockname()[1]
    subprocess.run(
        ["openssl", "req", "-new", "-newkey", "rsa:2048", "-x509", "-nodes",
         "-days", "1", "-subj", "/CN=client.example", "-addext", "subjectAltName=DNS:client.example",
         "-keyout", "test.key", "-out", "test.crt"],
        cwd=directory, stderr=subprocess.PIPE, check=True)
    modules = ["mpm_prefork", "unixd", "authz_core", "proxy", "proxy_http", "headers", "ssl"]
    loaders = "\n".join(f"LoadModule {m}_module /usr/libexec/apache2/mod_{m}.so" for m in modules)
    conf = directory / "fixture.conf"
    (directory / "empty").mkdir()
    conf.write_text(f"""
ServerRoot "{directory}"
{loaders}
DefaultRuntimeDir "{directory}"
PidFile "{directory}/fixture.pid"
ErrorLog "{directory}/fixture.log"
ServerName client.example
Listen 127.0.0.1:{listen} https
DocumentRoot "{directory}/empty"
<Directory />
  Require all denied
</Directory>
SSLEngine on
SSLCertificateFile "{directory}/test.crt"
SSLCertificateKeyFile "{directory}/test.key"
ProxyRequests Off
ProxyPreserveHost On
RequestHeader set X-Forwarded-Proto "https"
ProxyPass "{path}" "http://127.0.0.1:{port}{path}" connectiontimeout=2 timeout=3
""", encoding="utf-8")
    context = ssl.create_default_context(cafile=str(directory / "test.crt"))
    server = subprocess.Popen(["/usr/sbin/httpd", "-X", "-d", str(directory), "-f", str(conf)],
                              cwd=directory)
    try:
        for _ in range(80):
            if server.poll() is not None:
                raise RuntimeError("Test Apache instance exited during startup")
            try:
                stream = socket.create_connection(("127.0.0.1", listen), timeout=5)
                break
            except ConnectionRefusedError:
                time.sleep(0.05)
        else:
            raise TimeoutError("Local test proxy did not start")
        with stream, context.wrap_socket(stream, server_hostname="client.example") as conn:
            conn.sendall(f"GET {path} HTTP/1.1\r\nHost: client.example\r\nConnection: close\r\n\r\n".encode("ascii"))
            response = HTTPResponse(conn)
            response.begin()
            assert response.status == 200, response.status
            assert response.getheader("Cache-Control") == "no-store"
            page = response.read(65536)
            assert b"Example studio" in page and b"Private task" not in page
            print("Verified synthetic invoice over local HTTPS and Apache")
    finally:
        if server.poll() is None:
            server.terminate()
            try:
                server.wait(timeout=5)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait()


if __name__ == "__main__":
    if os.geteuid() == 0:
        raise SystemExit("Run as a regular user")
    backend = int(sys.argv[1])
    route = sys.stdin.readline().strip()
    if not 49152 <= backend <= 65535 or not re.fullmatch(r"/[A-F0-9-]{72}", route):
        raise SystemExit("Missing synthetic portal route")
    with TemporaryDirectory() as scratch:
        verify(Path(scratch).resolve(), backend, route)
