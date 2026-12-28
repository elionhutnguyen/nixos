"""Standalone stdio MCP server for on-demand, RTD3-safe local Ollama inference."""

import fnmatch
import functools
import json
import os
import pathlib
import re
import subprocess
import sys
import urllib.error
import urllib.request

OLLAMA_CHAT_URL = "http://127.0.0.1:11434/api/chat"
try:
    DEFAULT_NUM_CTX = max(2048, int(os.environ.get("LOCAL_WORKER_NUM_CTX", "16384")))
except ValueError:
    DEFAULT_NUM_CTX = 16384
MAX_INPUT_CHARS = min(36000, DEFAULT_NUM_CTX * 2)
MAX_FILE_BYTES = 200_000
DEFAULT_MODEL = os.environ.get("LOCAL_WORKER_MODEL", "qwen3:8b")

_HOME = os.path.expanduser("~")
_THINK_RE = re.compile(r"^\s*(?:<think>)?.*?</think>\s*", re.DOTALL)
_SENSITIVE_PATTERNS = (
    ".env",
    ".env.*",
    "*.key",
    "*.pem",
    "id_ed25519*",
    "id_rsa*",
    "rclone.conf",
    ".netrc",
    "npmrc",
    ".npmrc",
    ".git-credentials",
    "*.kdbx",
    "*.p12",
    "*.pfx",
)

TOOLS = [
    {
        "name": "local_status",
        "description": (
            "Strictly read-only status check (zero GPU wake): reports power_source, "
            "NVIDIA dGPU runtime_status, ollama.service active state, and cached models."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {},
            "additionalProperties": False,
        },
    },
    {
        "name": "local_run",
        "description": (
            "Supervisor-order-only local model worker on local NVIDIA dGPU via "
            "systemd socket-activated Ollama (3m idle stop)."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "instruction": {
                    "type": "string",
                    "description": "Task instruction and expected output format.",
                },
                "file_paths": {
                    "type": "array",
                    "items": {"type": "string"},
                    "description": "Exact local file paths to read (non-sensitive only).",
                    "default": [],
                },
                "inline_text": {
                    "type": "string",
                    "description": "Optional inline text payload.",
                    "default": "",
                },
                "model": {
                    "type": "string",
                    "description": f"Ollama model name (default: {DEFAULT_MODEL}).",
                },
                "max_output_tokens": {
                    "type": "integer",
                    "description": "Max output tokens (clamped to 64..4096).",
                    "default": 1024,
                },
                "think": {
                    "type": "boolean",
                    "description": "Enable model thinking tokens if supported.",
                    "default": False,
                },
                "allow_battery": {
                    "type": "boolean",
                    "description": "Allow running local Ollama even when on battery power.",
                    "default": False,
                },
            },
            "required": ["instruction"],
            "additionalProperties": False,
        },
    },
]


def _text(msg: str, err: bool = False) -> dict:
    return {"content": [{"type": "text", "text": msg}], "isError": err}


def _ollama_models_dir() -> pathlib.Path:
    if env_dir := os.environ.get("OLLAMA_MODELS"):
        return pathlib.Path(env_dir).expanduser()
    xdg_data = os.environ.get("XDG_DATA_HOME")
    base = (
        pathlib.Path(xdg_data).expanduser()
        if xdg_data
        else pathlib.Path.home() / ".local" / "share"
    )
    return base / "ollama" / "models"


def is_on_battery() -> bool:
    ps_root = pathlib.Path("/sys/class/power_supply")
    if not ps_root.is_dir():
        return False
    for bat in sorted(ps_root.glob("BAT*")):
        try:
            if (bat / "status").read_text(
                encoding="utf-8"
            ).strip().lower() == "discharging":
                return True
        except OSError:
            continue
    return False


def read_dgpu_runtime_status() -> str:
    pci_root = pathlib.Path("/sys/bus/pci/devices")
    if not pci_root.is_dir():
        return "unknown"
    statuses: list[str] = []
    for dev in sorted(pci_root.iterdir()):
        try:
            vendor = (dev / "vendor").read_text(encoding="utf-8").strip().lower()
            cls = (dev / "class").read_text(encoding="utf-8").strip().lower()
        except OSError:
            continue
        if vendor == "0x10de" and cls.startswith("0x03"):
            try:
                rt = (
                    (dev / "power" / "runtime_status")
                    .read_text(encoding="utf-8")
                    .strip()
                )
                statuses.append(f"{dev.name}:{rt}")
            except OSError:
                statuses.append(f"{dev.name}:unknown")
    return ", ".join(statuses) if statuses else "not-found"


@functools.lru_cache(maxsize=1)
def _sensitive_dirs() -> tuple[str, ...]:
    env_file = os.environ.get("SENSITIVE_DIRS_FILE", "").strip()
    dirs_path = (
        pathlib.Path(env_file)
        if env_file
        else pathlib.Path(__file__).with_name("sensitive-dirs.json")
    )
    if not dirs_path.is_file():
        return ()
    data = json.loads(dirs_path.read_text(encoding="utf-8"))
    if not isinstance(data, list):
        return ()
    return tuple(
        os.path.normpath(os.path.expanduser(str(p)))
        for p in data
        if isinstance(p, str) and p
    )


def is_sensitive_path(path: str) -> str | None:
    if not path:
        return None
    expanded = os.path.expanduser(
        path.replace("${HOME}", _HOME).replace("$HOME", _HOME)
    )
    for candidate in (os.path.normpath(expanded), os.path.realpath(expanded)):
        base = os.path.basename(candidate)
        for sdir in _sensitive_dirs():
            if candidate == sdir or candidate.startswith(sdir + os.sep):
                return candidate
        if candidate.endswith(("/ai/env", "/gh/hosts.yml")) or candidate in (
            "ai/env",
            "gh/hosts.yml",
        ):
            return candidate
        if base and any(fnmatch.fnmatch(base, pat) for pat in _SENSITIVE_PATTERNS):
            return base
    return None


@functools.lru_cache(maxsize=1)
def _secret_regex() -> re.Pattern[str]:
    env_file = os.environ.get("SECRET_PATTERNS_FILE", "").strip()
    patterns_path = (
        pathlib.Path(env_file)
        if env_file
        else pathlib.Path(__file__).with_name("secret-patterns.txt")
    )
    lines = [
        line.strip()
        for line in patterns_path.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]
    if not lines:
        raise ValueError(f"No secret patterns found in {patterns_path}")
    return re.compile("|".join(f"(?:{pat})" for pat in lines), re.MULTILINE)


def has_secret(text: str) -> bool:
    return bool(_secret_regex().search(text))


def _post_chat(payload: dict[str, object]) -> tuple[dict[str, object] | None, str]:
    req = urllib.request.Request(
        OLLAMA_CHAT_URL,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=180.0) as resp:
            return json.loads(resp.read().decode("utf-8")), ""
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace")
        if exc.code == 400 and "think" in err_body.lower() and "think" in payload:
            return _post_chat({k: v for k, v in payload.items() if k != "think"})
        return None, f"Ollama HTTP {exc.code}: {err_body.strip()}"
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError) as exc:
        return None, f"Ollama request failed: {exc}"


def _list_cached_models() -> list[str]:
    manifests = _ollama_models_dir() / "manifests"
    if not manifests.is_dir():
        return []
    models: list[str] = []
    for root, _dirs, files in os.walk(manifests):
        if not files:
            continue
        parts = pathlib.Path(root).relative_to(manifests).parts
        name = (
            "/".join(parts[2:])
            if len(parts) >= 3 and parts[:2] == ("registry.ollama.ai", "library")
            else "/".join(parts)
        )
        models.extend(f"{name}:{tag}" for tag in sorted(files))
    return sorted(set(models))


def _handle_local_status() -> dict:
    try:
        rc = subprocess.run(
            ["systemctl", "--user", "is-active", "--quiet", "ollama.service"],
            check=False,
        ).returncode
        svc_state = "active" if rc == 0 else "inactive"
    except OSError:
        svc_state = "unknown"
    models = _list_cached_models()
    return _text(
        f"power_source: {'battery' if is_on_battery() else 'ac'}\n"
        f"dgpu_runtime_status: {read_dgpu_runtime_status()}\n"
        f"ollama_service: {svc_state}\n"
        f"models_dir: {_ollama_models_dir()}\n"
        f"cached_models: {', '.join(models) if models else '(none cached)'}\n"
        f"default_model: {DEFAULT_MODEL}\n"
        f"default_num_ctx: {DEFAULT_NUM_CTX}\n"
        f"max_input_chars: {MAX_INPUT_CHARS}"
    )


def _handle_local_run(args: dict) -> dict:
    if is_on_battery() and not bool(args.get("allow_battery", False)):
        return _text("[local_worker skipped: on battery; use cloud executor directly]")

    instruction = str(args.get("instruction") or "").strip()
    if not instruction:
        return _text("Error: instruction is required.", err=True)

    file_paths = args.get("file_paths") or []
    if not isinstance(file_paths, list):
        return _text("Error: file_paths must be a list of strings.", err=True)

    inline_text = str(args.get("inline_text") or "")
    model = str(args.get("model") or DEFAULT_MODEL).strip() or DEFAULT_MODEL
    try:
        raw_max_tok = int(args.get("max_output_tokens", 1024))
    except (TypeError, ValueError):
        raw_max_tok = 1024
    num_predict = min(max(64, raw_max_tok), min(4096, DEFAULT_NUM_CTX // 4))
    think = bool(args.get("think", False))

    parts = [f"Instruction:\n{instruction}"]
    for raw_path in file_paths:
        path_str = str(raw_path)
        if blocked := is_sensitive_path(path_str):
            return _text(f"Error: blocked sensitive path: {blocked}", err=True)
        p = pathlib.Path(path_str).expanduser()
        if not p.is_file():
            return _text(f"Error: file not found: {path_str}", err=True)
        try:
            file_size = p.stat().st_size
            if file_size > MAX_FILE_BYTES:
                return _text(
                    f"Error: {path_str} is {file_size} bytes, exceeding the {MAX_FILE_BYTES}-byte per-file limit.",
                    err=True,
                )
            content = p.read_text(encoding="utf-8", errors="replace")
        except OSError as exc:
            return _text(f"Error reading {path_str}: {exc}", err=True)
        parts.append(f"\n--- File: {path_str} ---\n{content}")

    if inline_text:
        parts.append(f"\n--- Inline Text ---\n{inline_text}")

    combined = "\n".join(parts)
    if len(combined) > MAX_INPUT_CHARS:
        return _text(
            f"Error: combined input length ({len(combined)} chars) exceeds the {MAX_INPUT_CHARS}-char limit.",
            err=True,
        )
    if has_secret(combined):
        return _text(
            "Error: possible secret/API key/private key detected in input; aborting.",
            err=True,
        )

    resp, err = _post_chat(
        {
            "model": model,
            "messages": [{"role": "user", "content": combined}],
            "stream": False,
            "think": think,
            "options": {
                "num_ctx": DEFAULT_NUM_CTX,
                "temperature": 0.1,
                "num_predict": num_predict,
            },
        }
    )
    if err or resp is None:
        return _text(f"Error: {err}", err=True)

    msg = resp.get("message") or {}
    reply = str(msg.get("content") or "") if isinstance(msg, dict) else ""
    if not think:
        reply = _THINK_RE.sub("", reply, count=1)
    reply = reply.strip()
    used_model = str(resp.get("model") or model)
    prompt_tok = int(resp.get("prompt_eval_count") or 0)
    eval_tok = int(resp.get("eval_count") or 0)
    eval_ns = int(resp.get("eval_duration") or 0)
    tok_s = (eval_tok / (eval_ns / 1e9)) if eval_ns > 0 else 0.0
    return _text(
        f"{reply}\n\n[local_worker: model={used_model}, prompt_tok={prompt_tok}, eval_tok={eval_tok}, tok/s={tok_s:.1f}]"
    )


def _send_response(msg_id: object, result: object = None, error: object = None) -> None:
    payload: dict[str, object] = {"jsonrpc": "2.0", "id": msg_id}
    payload["error" if error is not None else "result"] = (
        error if error is not None else result
    )
    sys.stdout.write(json.dumps(payload) + "\n")
    sys.stdout.flush()


def _handle_request(req: dict) -> None:
    method = req.get("method")
    msg_id = req.get("id")
    params = req.get("params") or {}
    if method == "notifications/initialized":
        return
    if method == "initialize":
        _send_response(
            msg_id,
            result={
                "protocolVersion": params.get("protocolVersion") or "2024-11-05",
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "local_worker", "version": "1.0.0"},
            },
        )
    elif method == "ping":
        _send_response(msg_id, result={})
    elif method == "tools/list":
        _send_response(msg_id, result={"tools": TOOLS})
    elif method == "tools/call":
        name = params.get("name")
        arguments = params.get("arguments") or {}
        if name == "local_status":
            _send_response(msg_id, result=_handle_local_status())
        elif name == "local_run":
            _send_response(msg_id, result=_handle_local_run(arguments))
        else:
            _send_response(
                msg_id, error={"code": -32602, "message": f"Unknown tool: {name}"}
            )
    elif msg_id is not None:
        _send_response(
            msg_id, error={"code": -32601, "message": f"Method not found: {method}"}
        )


def main() -> None:
    for line in sys.stdin:
        stripped = line.strip()
        if not stripped:
            continue
        try:
            req = json.loads(stripped)
        except json.JSONDecodeError:
            _send_response(None, error={"code": -32700, "message": "Parse error"})
            continue
        if isinstance(req, dict):
            _handle_request(req)


if __name__ == "__main__":
    main()
