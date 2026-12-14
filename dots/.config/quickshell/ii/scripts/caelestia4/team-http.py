"""One isolated text request. No URL, path, model, tool or header comes from a brief."""
import contextlib
import http.client
import json
import re
import socket
import ssl

MODEL = "mistral-medium-3-5"


def connection():
    # HTTPSConnection verifies the certificate and hostname. No proxy environment,
    # redirect handling, cookie jar, connection pool or automatic request retry.
    return http.client.HTTPSConnection("api.mistral.ai", timeout=20)


def google_connection():
    return http.client.HTTPSConnection("generativelanguage.googleapis.com", timeout=20)


def unique(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError
    return dict(pairs)


def events(response):
    # Bound the wire independently of displayed text, including comments and
    # incomplete events. A process deadline also bounds a slow byte trickle.
    left = 1 << 20
    data = []
    while left:
        line = response.readline(min(65537, left))
        if not line or len(line) > 65536 or not line.endswith(b"\n"):
            raise ValueError
        left -= len(line)
        s = line.decode("utf-8").removesuffix("\n").removesuffix("\r")
        if not s:
            if data:
                yield "\n".join(data)
                data = []
        elif s.startswith("data:"):
            data.append(s[5:].lstrip(" "))
        elif not s.startswith(":") and s != "event: message":
            raise ValueError
    raise ValueError


def read_reply(response, emit, model):
    if response.headers.get_content_type() != "text/event-stream":
        return "invalid-reply"
    remaining = 4096
    stopped = False
    visible = False
    for event in events(response):
        if event == "[DONE]":
            return "complete" if stopped and visible else "incomplete"
        obj = json.loads(event, object_pairs_hook=unique)
        if not isinstance(obj, dict) or "error" in obj or obj.get("model") != model:
            return "invalid-reply"
        choices = obj.get("choices")
        if choices == [] and isinstance(obj.get("usage"), dict):
            continue
        if stopped or not isinstance(choices, list) or len(choices) != 1:
            return "invalid-reply"
        item = choices[0]
        delta = item["delta"]
        if (item["index"] != 0 or not isinstance(delta, dict) or delta.get("role", "assistant") != "assistant"
                or delta.get("tool_calls") or delta.get("function_call")):
            return "invalid-reply"
        part = delta.get("content", "")
        if part is None:
            part = ""
        if not isinstance(part, str) or "\x00" in part:
            return "invalid-reply"
        if part:
            visible |= bool(part.strip())
            # Same units as QML. Never cut a surrogate pair in half.
            raw = part.encode("utf-16-le")
            piece = raw[:remaining*2].decode("utf-16-le", errors="ignore")
            if piece:
                emit(piece)
            remaining -= len(raw)//2
            if remaining < 0:
                return "too-long"
        reason = item.get("finish_reason")
        if reason is not None:
            if reason != "stop":
                return "incomplete"
            stopped = True
    return "incomplete"


def review(request, emit, connect=connection, authorize=lambda: True, received=lambda: None,
           sender="mistral"):
    if sender == "mistral":
        model, path = MODEL, "/v1/chat/completions"
    elif sender == "gemini":
        model, path = "gemini-3.5-flash-lite", "/v1beta/openai/chat/completions"
        connect = google_connection
    else:
        return "invalid"
    try:
        key, text = request["key"], request["text"]
        if (not re.fullmatch(r"[!-~]{1,4096}", key) or not text.strip() or "\x00" in text
                or len(text.encode("utf-8")) > 262144):
            return "invalid"
        body = json.dumps(dict(model=model, messages=[dict(role="user", content=text)],
                               stream=True, tool_choice="none", max_tokens=768), ensure_ascii=False).encode()
        with contextlib.closing(connect()) as client:
            # A slow resolver or TLS handshake can outlive the user's consent.
            # Require a fresh grant on this exact socket, with no reconnect.
            client.connect()
            client.auto_open = False
            if not authorize():
                return "revoked"
            client.request("POST", path, body, {
                "Content-Type": "application/json", "Accept": "text/event-stream",
                "Authorization": "Bearer " + key, "Connection": "close"})
            with client.getresponse() as response:
                received()
                status = response.status
                if 300 <= status < 400:
                    return "redirect"
                if status in (401, 403):
                    return "unauthorized"
                if status == 429:
                    return "rate-limit"
                if 400 <= status < 500:
                    return "client-error"
                if status >= 500:
                    return "server-error"
                if status != 200:
                    return "invalid-reply"
                # A service could echo the credential across delta boundaries.
                # Keep only a possible prefix until the next chunk rules it out.
                pending = ""

                def safe_emit(piece):
                    nonlocal pending
                    data = pending + piece
                    if key in data:
                        raise ValueError
                    n = min(len(key)-1, len(data))
                    while n and not data.endswith(key[:n]):
                        n -= 1
                    pending = data[len(data)-n:]
                    if len(data) > n:
                        emit(data[:len(data)-n])

                result = read_reply(response, safe_emit, model)
                if result == "complete" and pending:
                    emit(pending)
                return result
    except socket.gaierror:
        return "dns"
    except ssl.SSLError:
        return "tls"
    except ConnectionRefusedError:
        return "refused"
    except TimeoutError:
        return "timeout"
    except (http.client.HTTPException, OSError):
        return "disconnected"
    except (TypeError, KeyError, ValueError, AttributeError, RecursionError):
        return "invalid-reply"
