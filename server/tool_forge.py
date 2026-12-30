"""Goutou Sovereign Agent OS (v5.0.8) · Self-Forging Tool Engine (Tool Forge).

Enables the private brain to write new Python tools on the fly, verify them with
static AST security checks + isolated sandbox self-tests (with bounded auto-repair),
persist them in `GoutouOS/FORGED_TOOLS/`, and hot-register them into MCP JSON-RPC 2.0
as `forged.<name>`.
"""

from __future__ import annotations

import datetime as _dt
import json
import re
import threading
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

try:
    from server.code_sandbox import run_python_sandbox, validate_python_ast
except ImportError:
    from code_sandbox import run_python_sandbox, validate_python_ast

VALID_TOOL_NAME_RE = re.compile(r"^[a-z][a-z0-9_]{1,31}$")


class ToolForgeManager:
    """Manages creation, AST/sandbox verification, persistence, and live MCP registration of forged tools."""

    def __init__(self, data_dir: Path) -> None:
        self.data_dir = Path(data_dir)
        self.forge_dir = self.data_dir / "GoutouOS" / "FORGED_TOOLS"
        self.forge_dir.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()

    def _meta_path(self, name: str) -> Path:
        return self.forge_dir / f"{name}.json"

    def _code_path(self, name: str) -> Path:
        return self.forge_dir / f"{name}.py"

    @staticmethod
    def validate_name(name: str) -> Tuple[bool, str]:
        clean = str(name or "").strip().lower()
        if not VALID_TOOL_NAME_RE.match(clean):
            return False, "工具名必须以小写字母开头，仅含小写字母/数字/下划线，长度 2~32"
        return True, clean

    def list_tools(self) -> List[Dict[str, Any]]:
        out: List[Dict[str, Any]] = []
        with self._lock:
            for meta_file in sorted(self.forge_dir.glob("*.json")):
                try:
                    item = json.loads(meta_file.read_text(encoding="utf-8"))
                    if isinstance(item, dict) and item.get("name"):
                        out.append(item)
                except Exception:
                    continue
        out.sort(key=lambda x: str(x.get("updated_at", "")), reverse=True)
        return out

    def load_into_registry(self, mcp_registry: Any) -> int:
        """Load all persisted verified forged tools into the live MCPToolRegistry."""
        loaded = 0
        for item in self.list_tools():
            name = str(item.get("name", ""))
            code = str(item.get("code", ""))
            if not name or not code:
                continue
            ok, _ = validate_python_ast(code)
            if not ok:
                continue
            self._register_in_mcp(mcp_registry, item)
            loaded += 1
        return loaded

    def _register_in_mcp(self, mcp_registry: Any, spec: Dict[str, Any]) -> None:
        mcp_name = f"forged.{spec['name']}"
        code = str(spec["code"])

        def _handler(arguments: Dict[str, Any]) -> Dict[str, Any]:
            res = run_python_sandbox(code=code, args=arguments, timeout=5.0)
            if not res["ok"]:
                return {
                    "ok": False,
                    "tool": mcp_name,
                    "error": res.get("stderr") or "执行失败",
                    "violations": res.get("violations") or [],
                }
            summary_val = res.get("result")
            if isinstance(summary_val, dict) and summary_val.get("summary"):
                summary = str(summary_val["summary"])
            elif summary_val is not None:
                summary = json.dumps(summary_val, ensure_ascii=False)[:400]
            else:
                summary = (res.get("stdout") or "执行完成").strip()[:400]
            return {
                "ok": True,
                "tool": mcp_name,
                "result": summary_val,
                "stdout": res.get("stdout", ""),
                "svg_chart": res.get("svg_chart", ""),
                "duration_ms": res.get("duration_ms", 0),
                "summary": summary,
            }

        mcp_registry.register(
            name=mcp_name,
            description=f"[自主锻造] {spec.get('description', spec['name'])}",
            input_schema=spec.get("input_schema") or {"type": "object", "properties": {}},
            handler=_handler,
        )

    def forge_tool(
        self,
        name: str,
        description: str,
        code: str,
        mcp_registry: Any,
        input_schema: Optional[Dict[str, Any]] = None,
        test_args: Optional[Dict[str, Any]] = None,
        repair_fn: Optional[Callable[[str, str], Optional[str]]] = None,
        max_repairs: int = 2,
    ) -> Dict[str, Any]:
        """Validate, sandbox-test (with bounded auto-repair), persist, and hot-register a forged tool."""
        name_ok, clean_or_err = self.validate_name(name)
        if not name_ok:
            return {"ok": False, "error": clean_or_err, "repair_attempts": 0}
        clean_name = clean_or_err
        clean_desc = str(description or clean_name).strip()[:200]
        schema = input_schema if isinstance(input_schema, dict) else {"type": "object", "properties": {}}
        t_args = test_args if isinstance(test_args, dict) else {}

        current_code = str(code or "").strip()
        repair_attempts = 0
        last_run: Dict[str, Any] = {}

        for attempt in range(max(0, min(max_repairs, 2)) + 1):
            ast_ok, violations = validate_python_ast(current_code)
            if not ast_ok:
                err_msg = "AST 安全校验拦截：" + "; ".join(violations)
                if repair_fn and attempt < max_repairs:
                    repaired = repair_fn(current_code, err_msg)
                    if repaired and repaired.strip() != current_code:
                        current_code = repaired.strip()
                        repair_attempts += 1
                        continue
                return {
                    "ok": False,
                    "blocked": True,
                    "error": err_msg,
                    "violations": violations,
                    "repair_attempts": repair_attempts,
                }

            last_run = run_python_sandbox(code=current_code, args=t_args, timeout=5.0)
            if last_run["ok"]:
                break

            if repair_fn and attempt < max_repairs:
                repaired = repair_fn(current_code, str(last_run.get("stderr") or "Runtime error"))
                if repaired and repaired.strip() != current_code:
                    current_code = repaired.strip()
                    repair_attempts += 1
                    continue
            return {
                "ok": False,
                "blocked": False,
                "error": f"沙盒自测未通过：{last_run.get('stderr', '未知错误')}",
                "test_run": last_run,
                "repair_attempts": repair_attempts,
            }

        now_iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
        spec = {
            "name": clean_name,
            "mcp_name": f"forged.{clean_name}",
            "description": clean_desc,
            "input_schema": schema,
            "test_args": t_args,
            "code": current_code,
            "last_test_result": last_run.get("result"),
            "last_test_stdout": last_run.get("stdout", ""),
            "repair_attempts": repair_attempts,
            "updated_at": now_iso,
        }

        with self._lock:
            self._meta_path(clean_name).write_text(json.dumps(spec, ensure_ascii=False, indent=2), encoding="utf-8")
            self._code_path(clean_name).write_text(current_code + "\n", encoding="utf-8")
            self._register_in_mcp(mcp_registry, spec)

        return {
            "ok": True,
            "mcp_name": f"forged.{clean_name}",
            "tool": spec,
            "test_run": last_run,
            "repair_attempts": repair_attempts,
        }

    def delete_tool(self, name: str, mcp_registry: Any) -> Dict[str, Any]:
        name_ok, clean_or_err = self.validate_name(name)
        if not name_ok:
            return {"ok": False, "error": clean_or_err}
        clean_name = clean_or_err
        removed = False
        with self._lock:
            for p in (self._meta_path(clean_name), self._code_path(clean_name)):
                if p.exists():
                    p.unlink()
                    removed = True
            if hasattr(mcp_registry, "unregister"):
                mcp_registry.unregister(f"forged.{clean_name}")
        return {"ok": True, "removed": removed, "mcp_name": f"forged.{clean_name}"}

    def synthesize_from_goal(
        self,
        goal: str,
        mcp_registry: Any,
        llm_json_fn: Optional[Callable[[str, str], Optional[Dict[str, Any]]]] = None,
    ) -> Dict[str, Any]:
        """Autonomously design, test, and register a new MCP tool from a plain Chinese/English goal."""
        clean_goal = str(goal or "").strip()
        if not clean_goal:
            return {"ok": False, "error": "请描述想锻造的工具目标"}

        if llm_json_fn:
            sys_p = (
                "你是 Goutou Sovereign OS 的自主工具锻造官（Tool Forge）。请把用户需求写成安全的纯标准库 Python 工具。\n"
                "约束：只允许 math/statistics/json/csv/re/datetime/collections/itertools/decimal 等安全标准库；"
                "严禁 import os/sys/subprocess/socket/urllib.request/open/eval/exec 或双下划线属性；"
                "输入从全局变量 ARGS (dict) 读取，输出写入全局变量 RESULT (dict，含 summary 字段)，可选调用 make_bar_chart_svg 写入 SVG_CHART。\n"
                '只输出严格 JSON：{"name":"snake_case名","description":"≤40字描述","input_schema":{"type":"object","properties":{}},"test_args":{},"code":"完整Python源码"}'
            )
            parsed = llm_json_fn(sys_p, f"工具需求：{clean_goal}")
            if isinstance(parsed, dict) and parsed.get("name") and parsed.get("code"):
                def _repair(broken_code: str, err: str) -> Optional[str]:
                    r = llm_json_fn(
                        sys_p,
                        f"原工具代码报错：{err}\n请修复代码，保持相同输入输出契约，只返回 JSON {{\"code\":\"...\"}}。\n原代码：\n{broken_code}",
                    )
                    return str(r.get("code", "")).strip() if isinstance(r, dict) and r.get("code") else None

                return self.forge_tool(
                    name=str(parsed["name"]),
                    description=str(parsed.get("description", clean_goal)),
                    code=str(parsed["code"]),
                    mcp_registry=mcp_registry,
                    input_schema=parsed.get("input_schema"),
                    test_args=parsed.get("test_args"),
                    repair_fn=_repair,
                )

        # Deterministic offline synthesizer for high-frequency utility domains
        if any(k in clean_goal for k in ["房贷", "贷款", "月供", "利率", "分期"]):
            code = (
                "principal = float(ARGS.get('principal', 1000000))\n"
                "annual_rate = float(ARGS.get('annual_rate', 0.032))\n"
                "years = int(ARGS.get('years', 30))\n"
                "r = annual_rate / 12.0\n"
                "n = max(1, years * 12)\n"
                "monthly = principal * r * (1 + r) ** n / ((1 + r) ** n - 1) if r > 0 else principal / n\n"
                "total = monthly * n\n"
                "interest = total - principal\n"
                "RESULT = {'monthly': round(monthly, 2), 'total_interest': round(interest, 2), 'total_payment': round(total, 2), "
                "'summary': f'本金{principal:,.0f}元/{years}年/年化{annual_rate*100:.2f}%：月供{monthly:,.2f}元，总利息{interest:,.2f}元'}\n"
                "SVG_CHART = make_bar_chart_svg('本金 vs 总利息 (万元)', ['贷款本金', '总利息', '还款总额'], [round(principal/10000,1), round(interest/10000,1), round(total/10000,1)])\n"
            )
            return self.forge_tool(
                name="mortgage_calc",
                description="等额本息月供/总利息精确测算并生成对比柱状图",
                code=code,
                mcp_registry=mcp_registry,
                input_schema={"type": "object", "properties": {"principal": {"type": "number"}, "annual_rate": {"type": "number"}, "years": {"type": "integer"}}},
                test_args={"principal": 1000000, "annual_rate": 0.032, "years": 30},
            )

        if any(k in clean_goal for k in ["AA", "聚餐", "分摊", "预算", "人均", "账单"]):
            code = (
                "items = ARGS.get('items') or [{'name': '主餐', 'amount': 360}, {'name': '饮品', 'amount': 120}]\n"
                "people = max(1, int(ARGS.get('people', 2)))\n"
                "total = sum(float(x.get('amount', 0)) for x in items)\n"
                "per_head = total / people\n"
                "RESULT = {'total': round(total, 2), 'people': people, 'per_head': round(per_head, 2), "
                "'summary': f'共{len(items)}项合计{total:.2f}元，{people}人分摊人均{per_head:.2f}元'}\n"
                "SVG_CHART = make_bar_chart_svg('消费结构拆分 (元)', [str(x.get('name','项')) for x in items], [float(x.get('amount',0)) for x in items])\n"
            )
            return self.forge_tool(
                name="budget_splitter",
                description="约会/聚餐多笔消费汇总、人均分摊与开销结构图",
                code=code,
                mcp_registry=mcp_registry,
                input_schema={"type": "object", "properties": {"items": {"type": "array"}, "people": {"type": "integer"}}},
                test_args={"items": [{"name": "晚餐", "amount": 420}, {"name": "看展", "amount": 180}], "people": 2},
            )

        # Generic numeric / text stats utility tool
        code = (
            "numbers = [float(x) for x in (ARGS.get('numbers') or [10, 20, 30])]\n"
            "import statistics\n"
            "avg = statistics.mean(numbers)\n"
            "med = statistics.median(numbers)\n"
            "RESULT = {'count': len(numbers), 'sum': round(sum(numbers), 4), 'avg': round(avg, 4), 'median': round(med, 4), 'min': min(numbers), 'max': max(numbers), "
            "'summary': f'共{len(numbers)}项：总和{sum(numbers):g}，均值{avg:.2f}，中位数{med:.2f}，范围[{min(numbers):g}, {max(numbers):g}]'}\n"
            "SVG_CHART = make_bar_chart_svg('数值分布', [f'#{i+1}' for i in range(len(numbers))], numbers)\n"
        )
        return self.forge_tool(
            name="quick_stats_chart",
            description=f"围绕「{clean_goal[:24]}」的数值统计汇总与可视化柱图工具",
            code=code,
            mcp_registry=mcp_registry,
            input_schema={"type": "object", "properties": {"numbers": {"type": "array"}}},
            test_args={"numbers": [120, 185, 240, 195]},
        )
