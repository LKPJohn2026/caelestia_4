"""One bounded, tool-free local review. No environment or URL from the caller."""
import contextlib
import http.client
import json

MODEL = "qwen3.5:2b"
DIGEST = "0689d44085e06d165161a8a9a1731344278cfb5aade63a3c3dbdb48ab54b130a"
MAX_BYTES = 6000


def connection():
    return http.client.HTTPConnection("127.0.0.1", 11434, timeout=45)


def unique(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError
    return dict(pairs)


def installed(client):
    # A tag may also name a cloud model. Only the qualified local manifest
    # is eligible, including after an alias change or model update.
    client.request("GET", "/api/tags")
    with client.getresponse() as reply:
        if reply.status != 200 or reply.headers.get_content_type() != "application/json":
            return False
        wire = reply.read(1048577)
        if len(wire) > 1048576:
            return False
        models = json.loads(wire.decode(), object_pairs_hook=unique)["models"]
        matches = [m for m in models if m.get("name") == MODEL]
        return (len(matches) == 1 and matches[0].get("model") == MODEL
                and matches[0].get("digest") == DIGEST and not matches[0].get("remote_host")
                and not matches[0].get("remote_model") and matches[0]["details"].get("format") == "gguf")


def stream(reply, emit):
    if reply.headers.get_content_type() != "application/x-ndjson":
        return "invalid-reply"
    left = 1048576
    remaining = 4096
    visible = False
    pending = ""
    tags = ("<think>", "</think>")
    while left:
        line = reply.readline(min(left, 65537))
        if not line:
            return "incomplete"
        if len(line) > 65536 or not line.endswith(b"\n"):
            return "invalid-reply"
        left -= len(line)
        row = json.loads(line.decode(), object_pairs_hook=unique)
        if (row.get("model") != MODEL or "error" in row or type(row.get("done")) is not bool
                or row.get("remote_host") or row.get("remote_model")):
            return "invalid-reply"
        msg = row["message"]
        part = msg["content"]
        if (msg.get("role") != "assistant" or msg.get("thinking") or msg.get("tool_calls")
                or not isinstance(part, str) or "\x00" in part):
            return "invalid-reply"
        if part:
            remaining -= len(part.encode("utf-16-le"))//2
            if remaining < 0:
                return "too-long"
            visible |= bool(part.strip())
        # Some runtimes put reasoning delimiters directly in content.
        # Keep any partial delimiter private across frame boundaries.
        pending += part
        lower = pending.lower()
        if any(tag in lower for tag in tags):
            return "invalid-reply"
        split = pending.rfind("<")
        if row["done"] or split < 0 or not any(tag.startswith(pending[split:].lower()) for tag in tags):
            split = len(pending)
        if split:
            emit(pending[:split])
            pending = pending[split:]
        if row["done"]:
            return "complete" if visible and row.get("done_reason") == "stop" else "incomplete"
    return "too-long"


def review(request, emit, authorize, received):
    try:
        text = request["text"]
        # Allow space for the chat template and generated tokens, even for
        # inputs where each byte needs a token. Never silently clip a brief.
        if (set(request) != {"text"} or not text.strip() or "\x00" in text or len(text.encode()) > MAX_BYTES):
            return "invalid"
        body = json.dumps(dict(model=MODEL, stream=True, think=False, messages=[dict(role="user", content=text)],
                               options=dict(num_ctx=8192, num_predict=768)), ensure_ascii=False).encode()
        with contextlib.closing(connection()) as client:
            client.connect()
            client.auto_open = False
            if not installed(client) or client.sock is None:
                return "model-unavailable"
            if not authorize():
                return "revoked"
            client.request("POST", "/api/chat", body, {"Content-Type": "application/json"})
            with client.getresponse() as response:
                received()
                if response.status != 200:
                    return "redirect" if 300 <= response.status < 400 else "server-error"
                result = stream(response, emit)
        if result == "complete":
            with contextlib.closing(connection()) as client:
                if not installed(client):
                    return "model-unavailable"
        return result
    except ConnectionRefusedError:
        return "refused"
    except TimeoutError:
        return "timeout"
    except (http.client.HTTPException, OSError):
        return "disconnected"
    except (TypeError, KeyError, ValueError, AttributeError, RecursionError):
        return "invalid-reply"
