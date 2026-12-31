"""Goutou Sovereign Agent OS (v5.0.8) · Defense-in-Depth Isolated Python Code Sandbox.

Pure Python 3.9+ standard library implementation (zero external pip dependencies).
Security layers:
1. Static AST Security Gate:
   - Explicit allowlist of safe stdlib modules (math, statistics, json, csv, re, datetime, etc.)
   - Blocks all filesystem/OS/network/subprocess/reflection imports
   - Blocks dangerous builtins (eval, exec, compile, open, __import__, getattr, setattr, globals, locals, vars)
   - Blocks ALL dunder attribute accesses (e.g., __class__, __subclasses__, __globals__, __builtins__)
   - Caps code length (<= 16 KB) and AST complexity (<= 1500 nodes)
2. Isolated Subprocess Execution (`python -I`):
   - Clean temporary working directory
   - Sanitized minimal environment (zero API keys, zero brain tokens, zero user secrets)
   - Restricted runtime `__builtins__` + `_safe_import`
   - Hard wall-clock timeout (<= 8s) and stdout/stderr cap (<= 32 KB)
3. Built-in zero-dep SVG chart helper (`make_bar_chart_svg`) for instant visual summaries.
"""

from __future__ import annotations

import ast
import json
import os
import subprocess
import sys
import tempfile
import time
from typing import Any, Dict, List, Optional, Tuple

MAX_CODE_BYTES = 16_384
MAX_AST_NODES = 1_500
MAX_OUTPUT_CHARS = 32_768
MAX_TIMEOUT_SECONDS = 8.0

SAFE_IMPORTS = frozenset(
    {
        "bisect",
        "base64",
        "calendar",
        "collections",
        "csv",
        "datetime",
        "decimal",
        "fractions",
        "functools",
        "hashlib",
        "heapq",
        "itertools",
        "json",
        "math",
        "random",
        "re",
        "statistics",
        "string",
        "struct",
        "textwrap",
        "urllib.parse",
        "zlib",
    }
)

FORBIDDEN_CALL_NAMES = frozenset(
    {
        "__import__",
        "breakpoint",
        "compile",
        "delattr",
        "dir",
        "eval",
        "exec",
        "getattr",
        "globals",
        "input",
        "locals",
        "memoryview",
        "open",
        "setattr",
        "vars",
    }
)


FORBIDDEN_ATTR_NAMES = frozenset(
    {
        "format",
        "format_map",
        "gi_frame",
        "gi_code",
        "cr_frame",
        "cr_code",
        "ag_frame",
        "ag_code",
        "f_globals",
        "f_locals",
        "f_builtins",
        "f_back",
        "tb_frame",
        "func_globals",
        "func_code",
    }
)


def validate_python_ast(code: str) -> Tuple[bool, List[str]]:
    """Statically inspect Python source code before sandbox execution."""
    violations: List[str] = []
    if not isinstance(code, str) or not code.strip():
        return False, ["代码为空"]
    if len(code.encode("utf-8")) > MAX_CODE_BYTES:
        return False, [f"代码体积超过上限 ({MAX_CODE_BYTES} 字节)"]

    try:
        tree = ast.parse(code, mode="exec")
    except SyntaxError as exc:
        return False, [f"语法错误 (第 {exc.lineno} 行): {exc.msg}"]

    node_count = 0
    for node in ast.walk(tree):
        node_count += 1
        if node_count > MAX_AST_NODES:
            violations.append(f"AST 复杂度超过安全上限 ({MAX_AST_NODES} 节点)")
            break

        if isinstance(node, ast.Import):
            for alias in node.names:
                mod = alias.name.strip()
                if mod not in SAFE_IMPORTS:
                    violations.append(f"禁止导入模块: {mod}")

        elif isinstance(node, ast.ImportFrom):
            mod = (node.module or "").strip()
            if node.level and node.level > 0:
                violations.append("禁止相对导入")
            elif mod not in SAFE_IMPORTS:
                violations.append(f"禁止从模块导入: {mod}")

        elif isinstance(node, ast.Attribute):
            if node.attr.startswith("__"):
                violations.append(f"禁止访问双下划线内部属性: {node.attr}")
            elif node.attr in FORBIDDEN_ATTR_NAMES:
                violations.append(f"禁止访问受限属性/格式化逃逸方法: {node.attr}")

        elif isinstance(node, ast.Name):
            if node.id.startswith("__") and node.id not in ("__name__",):
                violations.append(f"禁止访问内部标识符: {node.id}")

        elif isinstance(node, ast.Call):
            fn = node.func
            if isinstance(fn, ast.Name):
                if fn.id in FORBIDDEN_CALL_NAMES:
                    violations.append(f"禁止调用危险内建函数: {fn.id}")
                elif fn.id == "type" and len(node.args) >= 3:
                    violations.append("禁止动态 type(name, bases, dict) 构造类")

    return (len(violations) == 0), violations


_SANDBOX_RUNNER_SCRIPT = r'''
import builtins as _py_builtins
import html as _html
import io as _io
import json as _json
import sys as _sys
import contextlib as _ctx

_SAFE_IMPORTS = {
    "bisect", "base64", "calendar", "collections", "csv", "datetime",
    "decimal", "fractions", "functools", "hashlib", "heapq", "itertools",
    "json", "math", "random", "re", "statistics", "string", "struct",
    "textwrap", "urllib.parse", "zlib",
}

def _safe_import(name, globals=None, locals=None, fromlist=(), level=0):
    if level != 0 or name not in _SAFE_IMPORTS:
        raise ImportError(f"Sandbox blocked import: {name}")
    return _py_builtins.__import__(name, globals, locals, fromlist, 0)

def _make_bar_chart_svg(title, labels, values, width=560, height=280):
    labels = [str(x)[:16] for x in (labels or [])][:12]
    vals = [float(v) for v in (values or [])][:len(labels)]
    if not labels or not vals:
        return ""
    max_v = max(max(vals), 1e-9)
    pad_l, pad_r, pad_t, pad_b = 44, 24, 42, 46
    plot_w = max(120, width - pad_l - pad_r)
    plot_h = max(80, height - pad_t - pad_b)
    step = plot_w / max(1, len(vals))
    bar_w = max(12, min(42, step * 0.58))
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" rx="12" fill="#0f172a"/>',
        f'<text x="20" y="26" fill="#f8fafc" font-size="14" font-family="sans-serif" font-weight="700">{_html.escape(str(title))}</text>',
    ]
    for i, (lbl, val) in enumerate(zip(labels, vals)):
        h = max(2.0, (val / max_v) * plot_h)
        x = pad_l + i * step + (step - bar_w) / 2.0
        y = pad_t + (plot_h - h)
        parts.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{bar_w:.1f}" height="{h:.1f}" rx="5" fill="#f59e0b"/>')
        parts.append(f'<text x="{x + bar_w/2:.1f}" y="{y - 5:.1f}" text-anchor="middle" fill="#fcd34d" font-size="11" font-family="monospace">{val:g}</text>')
        parts.append(f'<text x="{x + bar_w/2:.1f}" y="{height - 16}" text-anchor="middle" fill="#94a3b8" font-size="11" font-family="sans-serif">{_html.escape(lbl)}</text>')
    parts.append('</svg>')
    return "\n".join(parts)

_SAFE_BUILTINS = {
    "__import__": _safe_import,
    "abs": abs, "all": all, "any": any, "ascii": ascii, "bin": bin,
    "bool": bool, "bytearray": bytearray, "bytes": bytes, "callable": callable,
    "chr": chr, "complex": complex, "dict": dict, "divmod": divmod,
    "enumerate": enumerate, "filter": filter, "float": float, "format": format,
    "frozenset": frozenset, "hash": hash, "hex": hex, "int": int,
    "isinstance": isinstance, "issubclass": issubclass, "iter": iter,
    "len": len, "list": list, "map": map, "max": max, "min": min,
    "next": next, "oct": oct, "ord": ord, "pow": pow, "print": print,
    "range": range, "repr": repr, "reversed": reversed, "round": round,
    "set": set, "slice": slice, "sorted": sorted, "str": str, "sum": sum,
    "tuple": tuple, "zip": zip,
    "Exception": Exception, "ValueError": ValueError, "TypeError": TypeError,
    "KeyError": KeyError, "IndexError": IndexError, "ZeroDivisionError": ZeroDivisionError,
}

def _main():
    payload = _json.loads(_sys.stdin.buffer.read().decode("utf-8"))
    code = payload["code"]
    args = payload.get("args") or {}
    captured_result = {"value": None, "svg": ""}

    def emit_result(val):
        captured_result["value"] = val

    def emit_svg(svg_str):
        captured_result["svg"] = str(svg_str or "")[:65536]

    ns = {
        "__builtins__": _SAFE_BUILTINS,
        "__name__": "__sandbox__",
        "ARGS": args,
        "RESULT": None,
        "SVG_CHART": "",
        "emit_result": emit_result,
        "emit_svg": emit_svg,
        "make_bar_chart_svg": _make_bar_chart_svg,
    }

    out_buf = _io.StringIO()
    err_buf = _io.StringIO()
    ok = True
    try:
        with _ctx.redirect_stdout(out_buf), _ctx.redirect_stderr(err_buf):
            exec(compile(code, "<goutou-sandbox>", "exec"), ns, ns)
    except Exception as exc:
        ok = False
        err_buf.write(f"{type(exc).__name__}: {exc}\n")

    final_res = captured_result["value"] if captured_result["value"] is not None else ns.get("RESULT")
    final_svg = captured_result["svg"] or str(ns.get("SVG_CHART") or "")
    try:
        _json.dumps(final_res, ensure_ascii=False)
    except TypeError:
        final_res = repr(final_res)

    _sys.stdout.buffer.write(_json.dumps({
        "ok": ok,
        "stdout": out_buf.getvalue()[:32768],
        "stderr": err_buf.getvalue()[:16384],
        "result": final_res,
        "svg_chart": final_svg[:65536],
    }, ensure_ascii=False).encode("utf-8"))
    _sys.stdout.buffer.flush()

_main()
'''


def _minimal_clean_env() -> Dict[str, str]:
    """Construct a zero-secret subprocess environment."""
    env: Dict[str, str] = {"PYTHONIOENCODING": "utf-8", "PYTHONUTF8": "1"}
    if os.name == "nt":
        for k in ("SYSTEMROOT", "WINDIR", "COMSPEC"):
            if os.environ.get(k):
                env[k] = os.environ[k]
    else:
        env["PATH"] = "/usr/bin:/bin"
    return env


def run_python_sandbox(
    code: str,
    args: Optional[Dict[str, Any]] = None,
    timeout: float = 5.0,
) -> Dict[str, Any]:
    """Validate AST and execute Python code inside an isolated child interpreter."""
    started = time.perf_counter()
    safe_ok, violations = validate_python_ast(code)
    if not safe_ok:
        return {
            "ok": False,
            "blocked": True,
            "violations": violations,
            "exit_code": -1,
            "stdout": "",
            "stderr": "; ".join(violations),
            "result": None,
            "svg_chart": "",
            "duration_ms": int((time.perf_counter() - started) * 1000),
        }

    bounded_timeout = max(0.5, min(float(timeout), MAX_TIMEOUT_SECONDS))
    stdin_payload = json.dumps({"code": code, "args": args or {}}, ensure_ascii=False).encode("utf-8")

    with tempfile.TemporaryDirectory(prefix="goutou_sbx_") as tmpdir:
        try:
            proc = subprocess.run(
                [sys.executable, "-I", "-X", "utf8", "-c", _SANDBOX_RUNNER_SCRIPT],
                input=stdin_payload,
                capture_output=True,
                cwd=tmpdir,
                env=_minimal_clean_env(),
                timeout=bounded_timeout,
                check=False,
            )
        except subprocess.TimeoutExpired:
            return {
                "ok": False,
                "blocked": False,
                "violations": [],
                "exit_code": 124,
                "stdout": "",
                "stderr": f"沙盒执行超时（已硬限制 {bounded_timeout:.1f} 秒）",
                "result": None,
                "svg_chart": "",
                "duration_ms": int((time.perf_counter() - started) * 1000),
            }
        except Exception as exc:
            return {
                "ok": False,
                "blocked": False,
                "violations": [],
                "exit_code": 1,
                "stdout": "",
                "stderr": f"沙盒进程拉起失败: {exc}",
                "result": None,
                "svg_chart": "",
                "duration_ms": int((time.perf_counter() - started) * 1000),
            }

    duration_ms = int((time.perf_counter() - started) * 1000)
    raw_out = proc.stdout.decode("utf-8", errors="replace").strip()
    raw_err = proc.stderr.decode("utf-8", errors="replace").strip()

    try:
        parsed = json.loads(raw_out) if raw_out else {}
        return {
            "ok": bool(parsed.get("ok")) and proc.returncode == 0,
            "blocked": False,
            "violations": [],
            "exit_code": proc.returncode,
            "stdout": str(parsed.get("stdout", ""))[:MAX_OUTPUT_CHARS],
            "stderr": str(parsed.get("stderr", "") or raw_err)[:MAX_OUTPUT_CHARS],
            "result": parsed.get("result"),
            "svg_chart": str(parsed.get("svg_chart", ""))[:65536],
            "duration_ms": duration_ms,
        }
    except Exception:
        return {
            "ok": False,
            "blocked": False,
            "violations": [],
            "exit_code": proc.returncode,
            "stdout": raw_out[:MAX_OUTPUT_CHARS],
            "stderr": raw_err[:MAX_OUTPUT_CHARS] or "沙盒输出解析失败",
            "result": None,
            "svg_chart": "",
            "duration_ms": duration_ms,
        }
