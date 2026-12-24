"""Stdio MCP server wrapping on-demand, RTD3-safe local Ollama inference."""

import atexit
import fnmatch
import json
import os
import pathlib
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

OLLAMA_HOST = "127.0.0.1"
OLLAMA_PORT = 11434
OLLAMA_BASE_URL = f"http://{OLLAMA_HOST}:{OLLAMA_PORT}"
IDLE_TIMEOUT_SECONDS = 120.0
MAX_INPUT_CHARS = 36000
MAX_FILE_BYTES = 200_000
DEFAULT_MODEL = os.environ.get("LOCAL_WORKER_MODEL", "qwen3:8b")

SENSITIVE_PATTERNS = (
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

SENSITIVE_DIRS = (
    "/home/data",
    str(pathlib.Path.home() / ".ssh"),
    str(pathlib.Path.home() / ".config" / "ai"),
    str(pathlib.Path.home() / ".config" / "docker"),
    str(pathlib.Path.home() / ".config" / "gh"),
    str(pathlib.Path.home() / ".config" / "npm"),
    str(pathlib.Path.home() / ".config" / "rclone"),
    str(pathlib.Path.home() / ".config" / "syncthing"),
    str(pathlib.Path.home() / ".local" / "share" / "gnupg"),
    str(pathlib.Path.home() / ".local" / "share" / "keyrings"),
)

# Exact regex mirrored from scripts/secret-scan.sh
SECRET_RE = re.compile(
    r"((^|[^A-Za-z0-9_-])("
    r"sk-[A-Za-z0-9_-]{16,}|"
    r"nvapi-[A-Za-z0-9_-]{16,}|"
    r"AIza[0-9A-Za-z_-]{35}|"
    r"gh[pousr]_[A-Za-z0-9]{20,}|"
    r"github_pat_[A-Za-z0-9_]{22,}|"
    r"(AKIA|ASIA)[0-9A-Z]{16}|"
    r"xox[baprs]-[A-Za-z0-9-]{10,}|"
    r"hf_[A-Za-z0-9]{20,}|"
    r"eyJ[A-Za-z0-9_-]{10,}\.eyJ"
    r")|-----BEGIN [A-Z ]*PRIVATE KEY-----)",
    re.MULTILINE,
)

TOOLS = [
    {
        "name": "local_status",
        "description": (
            "Strictly read-only status check (zero GPU wake): reports ollama binary, "
            "power_source, NVIDIA dGPU runtime_status, 127.0.0.1:11434 reachability, and cached models."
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
            "Supervisor-order-only local model worker on local NVIDIA dGPU (Ollama). "
            "Starts ollama serve on demand and shuts it down after 120s idle."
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

_state_lock = threading.Lock()
_managed_proc: subprocess.Popen[bytes] | None = None
_last_activity = 0.0
_in_flight = 0
_watchdog_started = False


def _ollama_models_dir() -> pathlib.Path:
    env_dir = os.environ.get("OLLAMA_MODELS")
    if env_dir:
        return pathlib.Path(env_dir).expanduser()
    xdg_data = os.environ.get("XDG_DATA_HOME")
    base = (
        pathlib.Path(xdg_data).expanduser()
        if xdg_data
        else pathlib.Path.home() / ".local" / "share"
    )
    return base / "ollama" / "models"


def _is_sensitive_path(raw_path: str) -> str | None:
    if not raw_path:
        return None
    expanded = os.path.expanduser(raw_path)
    candidates = [os.path.normpath(expanded), os.path.realpath(expanded)]
    for path in candidates:
        base = os.path.basename(path)
        for sdir in SENSITIVE_DIRS:
            norm_sdir = os.path.normpath(sdir)
            if path == norm_sdir or path.startswith(norm_sdir + os.sep):
                return raw_path
        if path.endswith("/ai/env") or path == "ai/env":
            return raw_path
        if path.endswith("/gh/hosts.yml") or path == "gh/hosts.yml":
            return raw_path
        if base and any(fnmatch.fnmatch(base, pat) for pat in SENSITIVE_PATTERNS):
            return raw_path
    return None


def _is_server_reachable(timeout: float = 0.5) -> bool:
    try:
        with socket.create_connection((OLLAMA_HOST, OLLAMA_PORT), timeout=timeout):
            return True
    except OSError:
        return False


def is_on_battery() -> bool:
    ps_root = pathlib.Path("/sys/class/power_supply")
    if not ps_root.is_dir():
        return False
    for bat in sorted(ps_root.glob("BAT*")):
        try:
            status = (bat / "status").read_text(encoding="utf-8").strip().lower()
        except OSError:
            continue
        if status == "discharging":
            return True
    return False


def _read_dgpu_runtime_status() -> str:
    pci_root = pathlib.Path("/sys/bus/pci/devices")
    if not pci_root.is_dir():
        return "unknown"
    statuses = []
    for dev in sorted(pci_root.iterdir()):
        try:
            vendor = (dev / "vendor").read_text(encoding="utf-8").strip().lower()
            cls = (dev / "class").read_text(encoding="utf-8").strip().lower()
        except OSError:
            continue
        if vendor == "0x10de" and cls.startswith("0x03"):
            try:
                rt = (dev / "power" / "runtime_status").read_text(encoding="utf-8")
                statuses.append(f"{dev.name}:{rt.strip()}")
            except OSError:
                statuses.append(f"{dev.name}:unknown")
    return ", ".join(statuses) if statuses else "not-found"


def _list_cached_models() -> list[str]:
    manifests = _ollama_models_dir() / "manifests"
    if not manifests.is_dir():
        return []
    models: list[str] = []
    for root, _dirs, files in os.walk(manifests):
        if not files:
            continue
        rel = pathlib.Path(root).relative_to(manifests)
        parts = rel.parts
        # Typical layout: registry.ollama.ai/library/<model>/<tag>
        if (
            len(parts) >= 3
            and parts[0] == "registry.ollama.ai"
            and parts[1] == "library"
        ):
            name = "/".join(parts[2:])
        else:
            name = "/".join(parts)
        for tag in sorted(files):
            models.append(f"{name}:{tag}")
    return sorted(set(models))


def _stop_managed_ollama() -> None:
    global _managed_proc
    with _state_lock:
        proc = _managed_proc
        _managed_proc = None
    if proc is None:
        return
    if proc.poll() is not None:
        return
    try:
        proc.terminate()
        proc.wait(timeout=5.0)
    except subprocess.TimeoutExpired:
        try:
            proc.kill()
            proc.wait(timeout=2.0)
        except OSError:
            pass
    except OSError:
        pass


def _idle_watchdog() -> None:
    global _managed_proc
    while True:
        time.sleep(5.0)
        should_stop = False
        with _state_lock:
            if (
                _managed_proc is not None
                and _managed_proc.poll() is None
                and _in_flight == 0
                and (time.monotonic() - _last_activity) >= IDLE_TIMEOUT_SECONDS
            ):
                should_stop = True
            elif _managed_proc is not None and _managed_proc.poll() is not None:
                _managed_proc = None
        if should_stop:
            _stop_managed_ollama()


def _ensure_watchdog_started() -> None:
    global _watchdog_started
    if _watchdog_started:
        return
    thread = threading.Thread(target=_idle_watchdog, daemon=True)
    thread.start()
    _watchdog_started = True


def _ensure_ollama_running() -> tuple[bool, str]:
    global _managed_proc, _last_activity
    if _is_server_reachable(timeout=0.5):
        with _state_lock:
            _last_activity = time.monotonic()
        return True, ""

    ollama_bin = shutil.which("ollama")
    if not ollama_bin:
        return False, "ollama binary not found in PATH."

    env = os.environ.copy()
    env.update(
        {
            "OLLAMA_HOST": f"{OLLAMA_HOST}:{OLLAMA_PORT}",
            "OLLAMA_MODELS": str(_ollama_models_dir()),
            "OLLAMA_KEEP_ALIVE": "2m",
            "OLLAMA_FLASH_ATTENTION": "1",
            "OLLAMA_KV_CACHE_TYPE": "q8_0",
            "OLLAMA_MAX_LOADED_MODELS": "1",
        }
    )
    with _state_lock:
        if _managed_proc is None or _managed_proc.poll() is not None:
            try:
                _managed_proc = subprocess.Popen(
                    [ollama_bin, "serve"],
                    env=env,
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
            except OSError as exc:
                return False, f"Failed to start ollama serve: {exc}"
        _last_activity = time.monotonic()
        _ensure_watchdog_started()

    deadline = time.monotonic() + 20.0
    while time.monotonic() < deadline:
        if _is_server_reachable(timeout=0.5):
            return True, ""
        with _state_lock:
            proc = _managed_proc
        if proc is not None and proc.poll() is not None:
            return False, f"ollama serve exited early with code {proc.returncode}."
        time.sleep(0.25)
    return False, "Timed out waiting for ollama serve on 127.0.0.1:11434."


def _post_chat(payload: dict) -> tuple[dict | None, str]:
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        f"{OLLAMA_BASE_URL}/api/chat",
        data=data,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=180.0) as resp:
            body = json.loads(resp.read().decode("utf-8"))
            return body, ""
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace")
        if exc.code == 400 and "think" in err_body.lower() and "think" in payload:
            retry_payload = {k: v for k, v in payload.items() if k != "think"}
            return _post_chat(retry_payload)
        return None, f"Ollama HTTP {exc.code}: {err_body.strip()}"
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError) as exc:
        return None, f"Ollama request failed: {exc}"


def _handle_local_status() -> dict:
    ollama_bin = shutil.which("ollama") or "missing"
    power_source = "battery" if is_on_battery() else "ac"
    dgpu = _read_dgpu_runtime_status()
    reachable = _is_server_reachable(timeout=0.3)
    models = _list_cached_models()
    models_text = ", ".join(models) if models else "(none cached)"
    text = (
        f"ollama_bin: {ollama_bin}\n"
        f"power_source: {power_source}\n"
        f"dgpu_runtime_status: {dgpu}\n"
        f"server_127_0_0_1_11434: {'reachable' if reachable else 'stopped'}\n"
        f"models_dir: {_ollama_models_dir()}\n"
        f"cached_models: {models_text}\n"
        f"default_model: {DEFAULT_MODEL}"
    )
    return {"content": [{"type": "text", "text": text}], "isError": False}


def _handle_local_run(args: dict) -> dict:
    global _in_flight, _last_activity
    allow_battery = bool(args.get("allow_battery", False))
    if is_on_battery() and not allow_battery:
        return {
            "content": [
                {
                    "type": "text",
                    "text": "[local_worker skipped: on battery; use cloud executor directly]",
                }
            ],
            "isError": False,
        }

    instruction = str(args.get("instruction") or "").strip()
    if not instruction:
        return {
            "content": [{"type": "text", "text": "Error: instruction is required."}],
            "isError": True,
        }

    file_paths = args.get("file_paths") or []
    if not isinstance(file_paths, list):
        return {
            "content": [
                {"type": "text", "text": "Error: file_paths must be a list of strings."}
            ],
            "isError": True,
        }

    inline_text = str(args.get("inline_text") or "")
    model = str(args.get("model") or DEFAULT_MODEL).strip() or DEFAULT_MODEL
    try:
        raw_max_tok = int(args.get("max_output_tokens", 1024))
    except (TypeError, ValueError):
        raw_max_tok = 1024
    num_predict = min(max(64, raw_max_tok), 4096)
    think = bool(args.get("think", False))

    parts = [f"Instruction:\n{instruction}"]
    for raw_path in file_paths:
        path_str = str(raw_path)
        blocked = _is_sensitive_path(path_str)
        if blocked:
            return {
                "content": [
                    {
                        "type": "text",
                        "text": f"Error: blocked sensitive path: {blocked}",
                    }
                ],
                "isError": True,
            }
        p = pathlib.Path(path_str).expanduser()
        if not p.is_file():
            return {
                "content": [
                    {"type": "text", "text": f"Error: file not found: {path_str}"}
                ],
                "isError": True,
            }
        try:
            file_size = p.stat().st_size
        except OSError as exc:
            return {
                "content": [
                    {"type": "text", "text": f"Error stating {path_str}: {exc}"}
                ],
                "isError": True,
            }
        if file_size > MAX_FILE_BYTES:
            return {
                "content": [
                    {
                        "type": "text",
                        "text": (
                            f"Error: {path_str} is {file_size} bytes, exceeding "
                            f"the {MAX_FILE_BYTES}-byte per-file limit."
                        ),
                    }
                ],
                "isError": True,
            }
        try:
            content = p.read_text(encoding="utf-8", errors="replace")
        except OSError as exc:
            return {
                "content": [
                    {"type": "text", "text": f"Error reading {path_str}: {exc}"}
                ],
                "isError": True,
            }
        parts.append(f"\n--- File: {path_str} ---\n{content}")

    if inline_text:
        parts.append(f"\n--- Inline Text ---\n{inline_text}")

    combined = "\n".join(parts)
    if len(combined) > MAX_INPUT_CHARS:
        return {
            "content": [
                {
                    "type": "text",
                    "text": (
                        f"Error: combined input length ({len(combined)} chars) exceeds "
                        f"the {MAX_INPUT_CHARS}-char limit (~12k tokens). Narrow file_paths or inline_text."
                    ),
                }
            ],
            "isError": True,
        }

    if SECRET_RE.search(combined):
        return {
            "content": [
                {
                    "type": "text",
                    "text": "Error: possible secret/API key/private key detected in input; aborting.",
                }
            ],
            "isError": True,
        }

    with _state_lock:
        _in_flight += 1
    try:
        ok, err = _ensure_ollama_running()
        if not ok:
            return {
                "content": [{"type": "text", "text": f"Error: {err}"}],
                "isError": True,
            }

        payload = {
            "model": model,
            "messages": [{"role": "user", "content": combined}],
            "stream": False,
            "think": think,
            "options": {
                "num_ctx": 16384,
                "num_predict": num_predict,
                "temperature": 0.1,
            },
        }
        resp, err = _post_chat(payload)
        if err or resp is None:
            return {
                "content": [{"type": "text", "text": f"Error: {err}"}],
                "isError": True,
            }

        msg = resp.get("message") or {}
        reply = str(msg.get("content") or "").strip()
        if not think:
            reply = re.sub(
                r"^\s*<think>.*?</think>\s*", "", reply, flags=re.DOTALL
            ).strip()
        used_model = str(resp.get("model") or model)
        prompt_tok = int(resp.get("prompt_eval_count") or 0)
        eval_tok = int(resp.get("eval_count") or 0)
        eval_ns = int(resp.get("eval_duration") or 0)
        tok_s = (eval_tok / (eval_ns / 1e9)) if eval_ns > 0 else 0.0
        footer = (
            f"\n\n[local_worker: model={used_model}, prompt_tok={prompt_tok}, "
            f"eval_tok={eval_tok}, tok/s={tok_s:.1f}]"
        )
        return {
            "content": [{"type": "text", "text": f"{reply}{footer}"}],
            "isError": False,
        }
    finally:
        with _state_lock:
            _in_flight = max(0, _in_flight - 1)
            _last_activity = time.monotonic()


def _send_response(msg_id: object, result: object = None, error: object = None) -> None:
    payload: dict[str, object] = {"jsonrpc": "2.0", "id": msg_id}
    if error is not None:
        payload["error"] = error
    else:
        payload["result"] = result
    sys.stdout.write(json.dumps(payload) + "\n")
    sys.stdout.flush()


def _handle_request(req: dict) -> None:
    method = req.get("method")
    msg_id = req.get("id")
    params = req.get("params") or {}

    if method == "notifications/initialized":
        return

    if method == "initialize":
        proto = params.get("protocolVersion") or "2024-11-05"
        _send_response(
            msg_id,
            result={
                "protocolVersion": proto,
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "local_worker", "version": "1.0.0"},
            },
        )
        return

    if method == "ping":
        _send_response(msg_id, result={})
        return

    if method == "tools/list":
        _send_response(msg_id, result={"tools": TOOLS})
        return

    if method == "tools/call":
        name = params.get("name")
        arguments = params.get("arguments") or {}
        if name == "local_status":
            _send_response(msg_id, result=_handle_local_status())
            return
        if name == "local_run":
            _send_response(msg_id, result=_handle_local_run(arguments))
            return
        _send_response(
            msg_id,
            error={"code": -32602, "message": f"Unknown tool: {name}"},
        )
        return

    if msg_id is not None:
        _send_response(
            msg_id,
            error={"code": -32601, "message": f"Method not found: {method}"},
        )


def _signal_handler(_signum: int, _frame: object) -> None:
    _stop_managed_ollama()
    sys.exit(0)


def main() -> None:
    atexit.register(_stop_managed_ollama)
    signal.signal(signal.SIGTERM, _signal_handler)
    signal.signal(signal.SIGINT, _signal_handler)

    for line in sys.stdin:
        stripped = line.strip()
        if not stripped:
            continue
        try:
            req = json.loads(stripped)
        except json.JSONDecodeError:
            _send_response(
                None,
                error={"code": -32700, "message": "Parse error"},
            )
            continue
        if isinstance(req, dict):
            _handle_request(req)


if __name__ == "__main__":
    main()
