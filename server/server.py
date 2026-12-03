#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Quorum-lite —— 多 Agent 群聊后端（零依赖，只用 Python 标准库）

一条消息 → 多个模型轮流/自动接话 → SSE 流式推给客户端。
所有上游统一走 OpenAI 兼容协议 (/chat/completions, stream=true)，
所以 OpenAI / xAI / DeepSeek / 通义 / 智谱 / Kimi / Gemini(openai 端点)
以及 one-api / new-api / LiteLLM 这类网关都能直接接。

启动：  python3 server.py            # 默认 8787
        PORT=9000 python3 server.py
"""
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.abspath(__file__))
CFG = json.load(open(os.path.join(ROOT, "config.json"), encoding="utf-8"))
AGENTS = CFG["agents"]
BY_ID = {a["id"]: a for a in AGENTS}
PORT = int(os.environ.get("PORT", CFG.get("port", 8787)))
ROUNDS = int(CFG.get("rounds", 3))

LEVELS = {
    "宽松": "可以放开尺度、允许脑洞和玩笑，不必自我审查。",
    "温和": "保持专业与克制，正常表达，不做多余免责声明。",
    "中等": "严格对事实负责，不确定就说不确定。",
    "严格": "只给经过验证的内容，逐条标注依据与风险，不给猜测。",
}

ROLE_HINT = {
    "规划": "你负责把需求拆成清晰的目标、步骤与验收标准，先给结论再给路径。",
    "执行": "你负责动手部分：具体命令、代码、参数、可直接照抄的操作步骤。",
    "审查": "你负责找问题：漏洞、错误假设、成本与风险，指出别人方案里的坑。",
    "整合": "你负责汇总：吸收其他人的有效部分，输出一份不重复、无冲突的最终稿。",
}


def upstream_stream(agent, messages, on_delta):
    """把 agent 的回复流式吐出来，on_delta(text) 逐块回调。返回完整文本。"""
    key = os.environ.get(agent.get("api_key_env", ""), "") or agent.get("api_key", "")
    if agent.get("mock") or not key:
        text = (
            f"（演示模式·{agent['name']}·{agent['role']}）\n"
            f"角色要求：{agent['desc']}\n"
            f"收到议题后我会按「{agent['role']}」的职责输出。"
            f"填好 config.json 里的 base_url / api_key_env 并把 mock 改成 false，"
            f"这一段就会换成真实模型输出。"
        )
        for ch in text:
            on_delta(ch)
            time.sleep(0.012)
        return text

    url = agent["base_url"].rstrip("/") + "/chat/completions"
    payload = {
        "model": agent["model"],
        "messages": messages,
        "stream": True,
        "temperature": agent.get("temperature", 0.7),
    }
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Authorization": "Bearer " + key,
            "Accept": "text/event-stream",
        },
        method="POST",
    )
    out = []
    try:
        with urllib.request.urlopen(req, timeout=180) as resp:
            for raw in resp:
                line = raw.decode("utf-8", "ignore").strip()
                if not line.startswith("data:"):
                    continue
                data = line[5:].strip()
                if data in ("", "[DONE]"):
                    if data == "[DONE]":
                        break
                    continue
                try:
                    j = json.loads(data)
                except json.JSONDecodeError:
                    continue
                try:
                    delta = j["choices"][0].get("delta", {}).get("content") or ""
                except (KeyError, IndexError):
                    delta = ""
                if delta:
                    out.append(delta)
                    on_delta(delta)
    except urllib.error.HTTPError as e:
        msg = f"\n[上游 {agent['name']} 返回 HTTP {e.code}: {e.read()[:300].decode('utf-8','ignore')}]"
        out.append(msg)
        on_delta(msg)
    except Exception as e:
        msg = f"\n[上游 {agent['name']} 调用失败: {type(e).__name__}: {e}]"
        out.append(msg)
        on_delta(msg)
    return "".join(out)


def build_messages(agent, user_text, level, transcript):
    system = (
        f"你是多 Agent 群聊里的成员 {agent['name']}，角色是「{agent['role']}」。\n"
        f"{ROLE_HINT.get(agent['role'], '')}\n"
        f"表达尺度：{LEVELS.get(level, LEVELS['温和'])}\n"
        "规则：直接给结论和可执行内容，不要客套、不要重复已经说过的内容；"
        "如果不同意前面成员的判断，明确指出分歧点和理由。"
    )
    msgs = [{"role": "system", "content": system}]
    if transcript:
        msgs.append({"role": "user", "content": "本轮议题：" + user_text + "\n\n群里到目前为止的发言：\n" + transcript})
    else:
        msgs.append({"role": "user", "content": user_text})
    return msgs


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "QuorumLite/1.0"

    def log_message(self, fmt, *args):
        sys.stderr.write("[%s] %s\n" % (time.strftime("%H:%M:%S"), fmt % args))

    def do_GET(self):
        path = self.path.split("?")[0]
        if path in ("/", "/index.html"):
            f, ctype = os.path.join(ROOT, "web", "index.html"), "text/html; charset=utf-8"
        elif path == "/manifest.webmanifest":
            f, ctype = os.path.join(ROOT, "web", "manifest.webmanifest"), "application/manifest+json"
        elif path == "/api/agents":
            body = json.dumps(
                [{"id": a["id"], "name": a["name"], "role": a["role"], "color": a["color"]} for a in AGENTS]
            ).encode()
            self._send(200, "application/json", body)
            return
        else:
            self._send(404, "text/plain; charset=utf-8", b"not found")
            return
        try:
            body = open(f, "rb").read()
        except OSError:
            self._send(404, "text/plain; charset=utf-8", b"not found")
            return
        self._send(200, ctype, body)

    def _send(self, code, ctype, body):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.path.split("?")[0] != "/api/chat":
            self._send(404, "text/plain; charset=utf-8", b"not found")
            return
        n = int(self.headers.get("Content-Length", 0))
        try:
            req = json.loads(self.rfile.read(n) or b"{}")
        except json.JSONDecodeError:
            self._send(400, "application/json", b'{"error":"bad json"}')
            return

        text = (req.get("text") or "").strip()
        mode = req.get("mode") or "chair"
        level = req.get("level") or "温和"
        picked = req.get("agents") or [a["id"] for a in AGENTS]
        picked = [i for i in picked if i in BY_ID]
        if not text or not picked:
            self._send(400, "application/json", b'{"error":"empty text or agents"}')
            return

        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Transfer-Encoding", "chunked")
        self.send_header("Connection", "close")
        self.send_header("X-Accel-Buffering", "no")
        self.end_headers()

        lock = threading.Lock()

        def emit(event, data):
            chunk = ("event: %s\ndata: %s\n\n" % (event, json.dumps(data, ensure_ascii=False))).encode()
            with lock:
                self.wfile.write(b"%X\r\n" % len(chunk) + chunk + b"\r\n")
                self.wfile.flush()

        def close_sse():
            with lock:
                self.wfile.write(b"0\r\n\r\n")
                self.wfile.flush()

        transcript = ""
        rounds = 1 if mode == "chair" else ROUNDS
        try:
            for r in range(rounds):
                if r > 0:
                    emit("round", {"round": r + 1})
                for aid in picked:
                    agent = BY_ID[aid]
                    emit("agent_start", {"id": aid, "round": r + 1, "name": agent["name"], "role": agent["role"]})
                    buf = []

                    def on_delta(t, buf=buf):
                        buf.append(t)
                        emit("delta", {"id": aid, "t": t})

                    msgs = build_messages(agent, text, level, transcript)
                    upstream_stream(agent, msgs, on_delta)
                    answer = "".join(buf).strip()
                    transcript += f"\n[{agent['name']}·{agent['role']}]\n{answer}\n"
                    emit("agent_end", {"id": aid, "round": r + 1})
            emit("done", {"rounds": rounds})
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            try:
                close_sse()
            except OSError:
                pass
            self.close_connection = True


def main():
    srv = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    srv.daemon_threads = True
    mock = all(a.get("mock") for a in AGENTS)
    print(f"Quorum-lite 已启动: http://127.0.0.1:{PORT}  （{len(AGENTS)} 个 agent，"
          f"{'演示模式' if mock else '真实模型'}，rounds={ROUNDS}）")
    print("iPhone 同一局域网访问: http://<本机内网IP>:%d" % PORT)
    srv.serve_forever()


if __name__ == "__main__":
    main()
