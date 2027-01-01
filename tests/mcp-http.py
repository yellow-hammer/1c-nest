"""Проверка внешнего HTTP на случайном порту стенда Compose."""
import http.client
from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "edt-mcp"))
import bridge

bridge.port = int(sys.argv[1])
token = Path(sys.argv[2]).read_text().strip()


def status(headers, expected):
    for attempt in range(20):
        connection = http.client.HTTPConnection("127.0.0.1", bridge.port, timeout=5)
        try:
            connection.request("POST", "/mcp", b"{}", headers)
            actual = connection.getresponse().status
            if actual != expected:
                sys.exit(f"HTTP {actual}, ожидался {expected}")
            return
        except (ConnectionError, http.client.RemoteDisconnected):
            if attempt == 19:
                raise
            time.sleep(1)
        finally:
            connection.close()


status({}, 401)
status({"Authorization": "Bearer invalid"}, 401)
status({"Authorization": "Bearer " + token, "Origin": "https://example.org"}, 403)
bridge.headers["Authorization"] = "Bearer " + token
bridge.check()
