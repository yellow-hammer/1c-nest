"""MCP stdio ↔ HTTP на loopback EDT. В stdout только ответы JSON-RPC."""
import http.client
import json
from pathlib import Path
import sys

port = 8765
headers = {"Accept": "application/json, text/event-stream", "Content-Type": "application/json"}
secret = Path("/tmp/bearer")
if secret.exists():
    headers["Authorization"] = "Bearer " + secret.read_text().strip()


def request(message):
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=300)
    try:
        connection.request("POST", "/mcp", json.dumps(message).encode(), headers)
        response = connection.getresponse()
        if response.status >= 400:
            raise RuntimeError(f"HTTP {response.status}")
        session = response.getheader("Mcp-Session-Id")
        if session:
            headers["Mcp-Session-Id"] = session
        if "id" not in message:
            return None
        if "text/event-stream" in response.getheader("Content-Type", ""):
            for line in response:
                if line.startswith(b"data:") and line[5:].strip():
                    event = json.loads(line[5:])
                    if event.get("id") == message["id"]:
                        return event
            raise ValueError("Нет ответа на запрос MCP")
        return json.load(response)
    finally:
        connection.close()


def exchange(message):
    reply = request(message)
    if message.get("method") == "initialize" and reply and "result" in reply:
        headers["MCP-Protocol-Version"] = reply["result"]["protocolVersion"]
    return reply


def check():
    info = exchange({"jsonrpc": "2.0", "id": 1, "method": "initialize",
                     "params": {"protocolVersion": "2025-03-26", "capabilities": {},
                                "clientInfo": {"name": "1c-nest", "version": "1"}}})
    print(info["result"]["serverInfo"]["name"])
    exchange({"jsonrpc": "2.0", "method": "notifications/initialized"})
    tools = exchange({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})["result"]["tools"]
    if not tools:
        sys.exit("Пустой список инструментов MCP")
    print("MCP tools:", len(tools))


if __name__ == "__main__":
    if "--check" in sys.argv:
        check()
    else:
        for line in sys.stdin:
            msg = {}
            try:
                msg = json.loads(line)
                result = exchange(msg)
            except (OSError, ValueError, RuntimeError, http.client.HTTPException) as error:
                result = {"jsonrpc": "2.0", "id": msg.get("id"),
                          "error": {"code": -32603, "message": str(error)}}
            if result is not None:
                print(json.dumps(result, ensure_ascii=False), flush=True)
