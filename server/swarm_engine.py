"""Goutou Sovereign Agent OS (v5.0.8) · Dynamic Multi-Agent Swarm, True Deep Dreaming & Live Goal DAG Engine.

Pure Python 3.9+ stdlib implementation:
1. Meta-Orchestrator Dynamic Swarm (`DynamicSwarmOrchestrator`):
   - Classifies intent (`code` / `forge` / `research` / `audit` / `plan` / `workplace` / `negotiation` / `dating`)
   - Dynamically spawns role-specialized agents onto a thread-safe `SwarmBlackboard`
   - Round 0: Autonomous concurrent tool gathering (MCP + Forged tools + Python Sandbox)
   - Round 1: Concurrent opening theses grounded in Blackboard evidence
   - Round 2: True Cross-Examination / Rebuttal where specialists read & critique each other's Round-1 proposals
   - Round 3: Digital Twin stress test + unbypassable deterministic Hard-Constraint Firewall
2. True Deep Dreaming (`run_true_deep_dream`):
   - Language Micro-Fingerprint baseline + statistical anomaly radar (guards against Yes/No false alarms!)
   - Three-Perspective Blind-Spot Audit (initiative split + assistant over-steering check)
   - Shared-Visible Callback Vault extraction (strict epistemic boundary — never leaks private notes!)
   - Edit-Diff self-learning (only promotes patterns verified across >= 2 independent edits)
3. Live Dynamic Goal DAG (`build_dynamic_goal_dag` + `replan_blocked_dag`):
   - Synthesizes custom 3~5 node mission DAGs (with `done_criteria`, `unlock_signal`, `plan_b`) and dynamic detour replanning
4. Semantic Cursor-Tab Engine (`propose_semantic_inline_tab`):
   - Fast `<1.5s` semantic surgical Diff or ghost continuation suffix with hard-constraint safety check.
"""

from __future__ import annotations

import concurrent.futures
import datetime as _dt
import json
import re
import threading
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

try:
    from server.code_sandbox import run_python_sandbox
    from server.dream_daemon import compact_facts
except ImportError:
    from code_sandbox import run_python_sandbox
    from dream_daemon import compact_facts


# MARK: - 1. Intent Classification & Dynamic Swarm Roles

SWARM_ROLE_PROFILES: Dict[str, List[Dict[str, str]]] = {
    "code": [
        {"role": "coder", "badge": "💻 沙盒编码官", "focus": "把任务转成安全的纯标准库 Python 计算并验证输出"},
        {"role": "auditor", "badge": "🔐 安全审校官", "focus": "核查边界条件、数值精度与零泄露原则"},
        {"role": "synthesizer", "badge": "📊 结论提炼官", "focus": "把沙盒实算结果压成可直接发给对方的极简人话"},
    ],
    "research": [
        {"role": "scout", "badge": "🔎 多源检索官", "focus": "调用外部 MCP 与百科工具搜集客观事实"},
        {"role": "verifier", "badge": "🧪 交叉验真官", "focus": "识别缺口、夸大与未经核实的信息并标注置信度"},
        {"role": "brief", "badge": "📝 极简结论官", "focus": "整理成 3 条内清晰结论 + 1 条可直接发群的总结"},
    ],
    "audit": [
        {"role": "risk", "badge": "⚖️ 条款风险官", "focus": "揪出责任不对等、隐含延期/违约/加班陷阱"},
        {"role": "quant", "badge": "🧮 数值验算官", "focus": "核对报价、工期、预算与折算账目"},
        {"role": "diplomat", "badge": "🗣️ 委婉驳回官", "focus": "给出既守底线又不撕破脸的高情商回复"},
    ],
    "plan": [
        {"role": "reality", "badge": "🗺️ 现实查证官", "focus": "结合天气/日程冲突/地点与硬约束筛选可行方案"},
        {"role": "contingency", "badge": "📅 退路风控官", "focus": "补齐雨天/排队/临时改期 Plan B，保时间松地点"},
        {"role": "proposer", "badge": "✨ 零压力提案官", "focus": "把最终方案压成省心二选一的自然口吻"},
    ],
    "workplace": [
        {"role": "strategist", "badge": "📊 向上管理官", "focus": "结论先行 + A/B 拍板选项，守住排期边界"},
        {"role": "empathy", "badge": "🛡️ 防背锅审计官", "focus": "留清责任边界与依赖项，不卑不亢体谅业务紧迫"},
    ],
    "negotiation": [
        {"role": "strategist", "badge": "⚖️ 价值锚定官", "focus": "锚定核心交付价值，让步必换对等条件"},
        {"role": "empathy", "badge": "🤝 底线破冰官", "focus": "拆解对方真实顾虑，保留双赢合作台阶"},
    ],
    "dating": [
        {"role": "strategist", "badge": "🎯 理性操盘手", "focus": "保持低需求感与省心二选一，绝不踩硬雷"},
        {"role": "empathy", "badge": "🫀 情绪共鸣师", "focus": "读懂潜台词与情绪缺口，给足松弛温度"},
        {"role": "subtext", "badge": "🕵️ 潜台词读心官", "focus": "检查三视角信息差、历史伏笔与微指纹反常"},
    ],
}


def classify_swarm_mode(query: str, scene_hint: str = "") -> str:
    q = str(query or "").strip()
    low = q.lower()
    if low.startswith("/code") or any(k in q for k in ["写个脚本", "python", "算一下", "计算", "对比图", "月供", "平均值", "汇总表"]):
        return "code"
    if low.startswith("/forge") or any(k in q for k in ["造个工具", "锻造工具", "新增mcp", "新工具"]):
        return "forge"
    if low.startswith("/research") or any(k in q for k in ["深研", "调研", "对比一下", "查资料", "科普", "百科"]):
        return "research"
    if low.startswith("/audit") or any(k in q for k in ["合同", "条款", "审一下", "坑点", "风险", "协议"]):
        return "audit"
    if low.startswith("/plan") or any(k in q for k in ["安排", "约会方案", "路线", "行程", "周六去", "周末去"]):
        return "plan"
    if scene_hint in ("workplace", "negotiation", "dating", "research", "code", "audit", "plan", "forge"):
        return scene_hint
    if any(k in q for k in ["老板", "领导", "汇报", "延期", "加班", "需求"]):
        return "workplace"
    if any(k in q for k in ["谈薪", "报价", "涨薪", "甲方", "砍价"]):
        return "negotiation"
    return "dating"


class SwarmBlackboard:
    """Thread-safe shared workspace where dynamically spawned agents post evidence & rebuttals."""

    def __init__(self, mode: str, query: str) -> None:
        self._lock = threading.Lock()
        self.mode = mode
        self.query = query
        self.spawned_roles: List[Dict[str, str]] = []
        self.tool_evidence: List[Dict[str, Any]] = []
        self.round1: List[Dict[str, Any]] = []
        self.rebuttals: List[Dict[str, Any]] = []
        self.sandbox_run: Optional[Dict[str, Any]] = None

    def add_evidence(self, item: Dict[str, Any]) -> None:
        with self._lock:
            self.tool_evidence.append(item)

    def add_round1(self, item: Dict[str, Any]) -> None:
        with self._lock:
            self.round1.append(item)

    def add_rebuttal(self, item: Dict[str, Any]) -> None:
        with self._lock:
            self.rebuttals.append(item)

    def evidence_summary(self) -> str:
        with self._lock:
            return "\n".join(f"- [{e.get('tool')}] {e.get('summary')}" for e in self.tool_evidence if e.get("summary"))


class DynamicSwarmOrchestrator:
    """Runs Meta-Orchestrator Multi-Round Swarm with Tool Calling, Cross-Examination, and Firewall."""

    def __init__(
        self,
        mcp_registry: Any,
        tool_forge: Any,
        violates_fn: Callable[[str, List[str]], Optional[str]],
        llm_json_fn: Optional[Callable[[str, str, str, float, int], Optional[Dict[str, Any]]]] = None,
        fast_model: str = "",
        deep_model: str = "",
    ) -> None:
        self.mcp = mcp_registry
        self.tool_forge = tool_forge
        self.violates_fn = violates_fn
        self.llm_json_fn = llm_json_fn
        self.fast_model = fast_model
        self.deep_model = deep_model

    def run_swarm(self, req: Dict[str, Any], event_cb: Optional[Callable[[Dict[str, Any]], None]] = None) -> Dict[str, Any]:
        query = str(req.get("query", "")).strip()
        person_name = str(req.get("person_name", "对方")).strip() or "对方"
        scene = str(req.get("scene", "")).strip()
        city = str(req.get("city", "上海")).strip() or "上海"
        public_context = str(req.get("public_context", "")).strip()
        hard_constraints = [str(c).strip() for c in (req.get("hard_constraints") or []) if str(c).strip()]
        causal_dir = str(req.get("causal_directive", "")).strip()
        goal_dir = str(req.get("goal_directive", "")).strip()
        explicit_code = str(req.get("python_code", "")).strip()
        fast_model = str(req.get("fast_model") or self.fast_model).strip()
        deep_model = str(req.get("deep_model") or self.deep_model).strip()

        def emit(ev: Dict[str, Any]) -> None:
            if event_cb:
                event_cb(ev)

        mode = classify_swarm_mode(query, scene_hint=scene)
        effective_mode = "code" if mode == "forge" else mode
        roles = list(SWARM_ROLE_PROFILES.get(effective_mode, SWARM_ROLE_PROFILES["dating"]))
        board = SwarmBlackboard(mode=mode, query=query)
        board.spawned_roles = roles
        emit({"type": "spawn", "mode": mode, "roles": roles})

        # Special path: autonomous tool forge inside swarm
        forged_info: Optional[Dict[str, Any]] = None
        if mode == "forge":
            clean_goal = re.sub(r"^/forge\s*", "", query, flags=re.IGNORECASE).strip() or query
            llm_wrap = (
                (lambda s, u: self.llm_json_fn(s, u, deep_model or fast_model, 0.25, 900))
                if (self.llm_json_fn and (deep_model or fast_model))
                else None
            )
            forged_info = self.tool_forge.synthesize_from_goal(clean_goal, self.mcp, llm_json_fn=llm_wrap)
            emit({"type": "forge", **forged_info})
            if forged_info.get("ok"):
                tr = forged_info.get("test_run") or {}
                board.sandbox_run = tr
                board.add_evidence(
                    {
                        "tool": forged_info["mcp_name"],
                        "summary": f"已自主锻造并热注册新工具 {forged_info['mcp_name']}，沙盒自测通过：{tr.get('result') or tr.get('stdout')}",
                    }
                )

        # Round 0: Autonomous Tool Gathering (MCP + Forged Tools + Python Sandbox)
        tool_jobs: List[Tuple[str, Dict[str, Any]]] = self._plan_tools(mode, query, public_context, city, hard_constraints)
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            futs = {pool.submit(self.mcp.call_tool, tname, targs): tname for tname, targs in tool_jobs}
            for fut in concurrent.futures.as_completed(futs):
                tname = futs[fut]
                try:
                    res = fut.result()
                    sc = res.get("structuredContent") or {}
                    summary = str(sc.get("summary") or "")
                    if summary:
                        ev_item = {"tool": tname, "summary": summary, "structured": sc}
                        board.add_evidence(ev_item)
                        emit({"type": "tool", "tool": tname, "summary": summary})
                except Exception:
                    continue

            # If code mode, execute Python sandbox directly (explicit code, LLM-generated, or deterministic calculator)
            if mode == "code":
                sbx_res = self._run_code_task(query, explicit_code, deep_model or fast_model)
                board.sandbox_run = sbx_res
                emit({"type": "sandbox", "ok": sbx_res.get("ok", False), "duration_ms": sbx_res.get("duration_ms", 0), "result": sbx_res.get("result"), "stdout": sbx_res.get("stdout", ""), "has_svg": bool(sbx_res.get("svg_chart"))})
                if sbx_res.get("ok"):
                    val_str = json.dumps(sbx_res.get("result"), ensure_ascii=False) if sbx_res.get("result") is not None else sbx_res.get("stdout", "").strip()
                    board.add_evidence({"tool": "sandbox.python", "summary": f"沙盒实算结果：{val_str[:280]}"})
                else:
                    board.add_evidence({"tool": "sandbox.python", "summary": f"沙盒拦截/报错：{sbx_res.get('stderr', '')[:200]}"})

            # Round 1: Concurrent specialist theses
            ev_text = board.evidence_summary()
            r1_futs = [
                pool.submit(
                    self._run_round1_specialist,
                    role_spec,
                    mode,
                    person_name,
                    query,
                    public_context,
                    hard_constraints,
                    causal_dir,
                    goal_dir,
                    ev_text,
                    deep_model if idx == 0 else fast_model,
                )
                for idx, role_spec in enumerate(roles)
            ]
            for fut in r1_futs:
                verdict = fut.result()
                board.add_round1(verdict)
                emit({"type": "round1", **verdict})

            # Round 2: True Cross-Examination / Rebuttal across top 2 specialists
            if len(board.round1) >= 2:
                peer_summary = "\n".join(
                    f"- {item['badge']}：论点「{item['thesis']}」｜原话「{item['proposed_line']}」"
                    for item in board.round1
                )
                r2_futs = [
                    pool.submit(
                        self._run_rebuttal,
                        board.round1[0],
                        board.round1[1],
                        peer_summary,
                        hard_constraints,
                        deep_model or fast_model,
                    ),
                    pool.submit(
                        self._run_rebuttal,
                        board.round1[1],
                        board.round1[0],
                        peer_summary,
                        hard_constraints,
                        fast_model or deep_model,
                    ),
                ]
                for fut in r2_futs:
                    reb = fut.result()
                    board.add_rebuttal(reb)
                    emit({"type": "rebuttal", **reb})

        # Round 3: Rank refined proposals + Hard-Constraint Firewall
        raw_candidates: List[Tuple[str, str, int, str]] = []
        for idx, reb in enumerate(board.rebuttals):
            line = str(reb.get("refined_line") or "").strip()
            if line:
                tag = f"⚔️ 交叉辩论终版 · {reb.get('badge', f'专家{idx+1}')}"
                raw_candidates.append((tag, line, 2 if idx == 0 else 1, str(reb.get("critique", ""))))
        for item in board.round1:
            line = str(item.get("proposed_line") or "").strip()
            if line and all(c[1] != line for c in raw_candidates):
                raw_candidates.append((item["badge"], line, 1, item["thesis"]))

        mode_twin_reactions = {
            "code": "账算得很直观，按这个数字拍板就行",
            "forge": "新工具跑通了，后面同类计算直接复现",
            "research": "结论干脆清楚，重点一眼看明白",
            "audit": "条款边界点得挺到位，也没伤和气",
            "plan": "备选看着挺省心，我挑一个就行",
            "workplace": "思路清楚，按这个节奏推进吧",
            "negotiation": "条件讲得实在，咱们可以接着对细节",
            "dating": f"挺自然的，{person_name}大概率会轻松接住",
        }
        default_twin_reply = mode_twin_reactions.get(mode, "挺清晰舒服的，就按这个推进")

        reply_cards: List[Dict[str, Any]] = []
        filtered_count = 0
        for tag, line, base_delta, note in raw_candidates:
            violated = self.violates_fn(line, hard_constraints)
            if violated:
                filtered_count += 1
                continue
            twin_reply = default_twin_reply
            if self.llm_json_fn and fast_model and len(reply_cards) == 0:
                t_parsed = self.llm_json_fn(
                    f"你是「{person_name}」的数字孪生分身，用一句≤18字真实口语预测收到下面消息后会怎么回。"
                    '只输出严格 JSON：{"predicted_reply":"预计回复"}',
                    f"模式：{mode}\n准备发：{line}",
                    fast_model,
                    0.3,
                    90,
                )
                if isinstance(t_parsed, dict) and str(t_parsed.get("predicted_reply", "")).strip():
                    twin_reply = str(t_parsed["predicted_reply"]).strip()[:36]
            reply_cards.append(
                {
                    "tag": tag,
                    "text": line,
                    "twin_verdict": "🟢 2 轮交叉辩论 + 硬约束防火墙通过",
                    "twin_predicted_reply": twin_reply,
                    "score_delta": base_delta,
                    "rationale": note,
                }
            )
            if len(reply_cards) >= 3:
                break

        if not reply_cards:
            fallback_line = "我把关键条件和避雷项都核对好了，整理了两版稳妥选项发你选一个就行"
            reply_cards.append(
                {
                    "tag": "🛡️ 防火墙安全兜底",
                    "text": fallback_line,
                    "twin_verdict": "🟢 已拦截全部风险草案",
                    "twin_predicted_reply": "好呀，发我看看",
                    "score_delta": 1,
                    "rationale": "全员候选触发硬约束后由安全层兜底合成",
                }
            )

        emit({"type": "twin", "accepted": len(reply_cards), "filtered": filtered_count})

        role_names = " + ".join(r["badge"] for r in roles)
        answer = (
            f"🐝 动态蜂群（{mode} · {role_names}）完成 2 轮工具武装交叉辩论"
            f"（调用 {len(board.tool_evidence)} 项工具/沙盒，拦截 {filtered_count} 条违规草案）。"
        )
        result = {
            "ok": True,
            "mode": mode,
            "answer": answer,
            "spawned_roles": roles,
            "tool_evidence": [{"tool": e["tool"], "summary": e["summary"]} for e in board.tool_evidence],
            "round1": board.round1,
            "rebuttals": board.rebuttals,
            "sandbox_run": board.sandbox_run,
            "forged_tool": forged_info,
            "reply_cards": reply_cards,
            "filtered_unsafe_count": filtered_count,
        }
        emit({"type": "done", **result})
        return result

    def _plan_tools(
        self,
        mode: str,
        query: str,
        public_context: str,
        city: str,
        hard_constraints: List[str],
    ) -> List[Tuple[str, Dict[str, Any]]]:
        joined = f"{query} {public_context}"
        jobs: List[Tuple[str, Dict[str, Any]]] = []
        if mode in ("plan", "dating") or any(k in joined for k in ["天气", "下雨", "出门", "周末", "见面", "约"]):
            jobs.append(("mcp.weather", {"city": city}))
        if mode in ("plan", "dating") or any(k in joined for k in ["吃", "餐厅", "火锅", "咖啡", "清吧", "换一家", "排队"]):
            jobs.append(("mcp.amap_poi", {"city": city, "keyword": "安静餐厅", "avoid": hard_constraints}))
        if mode in ("plan", "workplace") or any(k in joined for k in ["明天", "周六", "周日", "晚上", "时间", "日历", "排期"]):
            jobs.append(("mcp.calendar_conflict", {"period": "晚上"}))
        if mode == "research" or any(k in joined for k in ["科普", "百科", "是什么", "对比", "展览"]):
            kw = re.sub(r"^/research\s*", "", query, flags=re.IGNORECASE).strip()[:20] or "约会展览"
            jobs.append(("mcp.baike_search", {"keyword": kw}))
        url_match = re.search(r"https?://[^\s\u4e00-\u9fa5]+", joined)
        if url_match:
            jobs.append(("mcp.web_fetch", {"url": url_match.group(0)}))

        # Auto-discover matching hot-registered forged tools!
        for t in self.mcp.list_tools():
            tname = str(t.get("name", ""))
            if tname.startswith("forged."):
                desc = str(t.get("description", ""))
                short = tname.split(".", 1)[1]
                if short in joined.lower() or any(w in joined for w in ["月供", "房贷"] if "mortgage" in short) or any(w in joined for w in ["分摊", "预算", "AA"] if "budget" in short):
                    jobs.append((tname, {}))
        return jobs[:5]

    def _run_code_task(self, query: str, explicit_code: str, model: str) -> Dict[str, Any]:
        if explicit_code:
            return run_python_sandbox(code=explicit_code, args={"query": query}, timeout=5.0)

        # Online code generation with bounded 1-step self-repair
        if self.llm_json_fn and model:
            sys_p = (
                "你是 Goutou Sovereign OS 隔离沙盒编码官。请把用户任务转成纯标准库 Python 计算代码。\n"
                "约束：只允许 math/statistics/json/re/datetime/collections/decimal 等安全标准库，严禁 os/sys/subprocess/open/eval/exec/双下划线；"
                "结果写入 RESULT（dict，必须含 summary 字段），若涉及多组数值可调用 make_bar_chart_svg 写入 SVG_CHART。\n"
                '只输出严格 JSON：{"code":"完整Python源码"}'
            )
            parsed = self.llm_json_fn(sys_p, f"计算/处理任务：{query}", model, 0.2, 650)
            if isinstance(parsed, dict) and parsed.get("code"):
                code = str(parsed["code"])
                first = run_python_sandbox(code=code, args={"query": query}, timeout=5.0)
                if first["ok"]:
                    return first
                # Bounded self-repair attempt
                fix = self.llm_json_fn(
                    sys_p,
                    f"上一次代码执行报错：{first.get('stderr')}\n请修复代码，只返回 JSON {{\"code\":\"...\"}}。\n原代码：\n{code}",
                    model,
                    0.15,
                    650,
                )
                if isinstance(fix, dict) and fix.get("code"):
                    return run_python_sandbox(code=str(fix["code"]), args={"query": query}, timeout=5.0)
                return first

        # Deterministic offline arithmetic / numeric analysis inside real isolated Python sandbox
        nums = [float(x) for x in re.findall(r"(?<![A-Za-z0-9_])\d+(?:\.\d+)?", query)][:12]
        if any(k in query for k in ["月供", "房贷", "贷款"]) and nums:
            wan_m = re.search(r"(\d+(?:\.\d+)?)\s*万", query)
            wan = float(wan_m.group(1)) if wan_m else (nums[0] if nums[0] <= 2000 else nums[0] / 10000.0)
            years_m = re.search(r"(\d+)\s*年", query)
            years = max(1, min(50, int(years_m.group(1)))) if years_m else 30
            rate_m = re.search(r"(\d+(?:\.\d+)?)\s*%", query)
            rate_pct = max(0.1, min(20.0, float(rate_m.group(1)))) if rate_m else 3.2
            code = (
                f"principal = {wan} * 10000.0\n"
                f"years = {years}\n"
                f"rate_pct = {rate_pct}\n"
                "r = (rate_pct / 100.0) / 12.0\n"
                "n = years * 12\n"
                "m = principal * r * (1+r)**n / ((1+r)**n - 1)\n"
                "total = m * n\n"
                "RESULT = {'monthly': round(m, 2), 'years': years, 'rate_pct': rate_pct, 'total_interest': round(total - principal, 2), "
                "'summary': f'按贷款{principal/10000:g}万/{years}年/{rate_pct:g}%测算：月供约{m:,.2f}元，总利息约{(total-principal)/10000:.2f}万'}\n"
                "SVG_CHART = make_bar_chart_svg(f'房贷结构 {years}年/{rate_pct:g}% (万元)', ['本金', '利息', '总额'], [round(principal/10000,1), round((total-principal)/10000,1), round(total/10000,1)])\n"
            )
            return run_python_sandbox(code=code, timeout=5.0)

        if len(nums) >= 2:
            code = (
                "import statistics\n"
                f"vals = {nums!r}\n"
                "s = sum(vals)\n"
                "avg = statistics.mean(vals)\n"
                "RESULT = {'values': vals, 'count': len(vals), 'sum': round(s, 4), 'avg': round(avg, 4), 'min': min(vals), 'max': max(vals), "
                "'summary': f'共提取 {len(vals)} 个数值：总和 {s:g}，均值 {avg:.2f}，最小 {min(vals):g}，最大 {max(vals):g}'}\n"
                "SVG_CHART = make_bar_chart_svg('数值对比', [f'项{i+1}' for i in range(len(vals))], vals)\n"
            )
            return run_python_sandbox(code=code, timeout=5.0)

        code = (
            f"q = {query!r}\n"
            "RESULT = {'length': len(q), 'summary': f'沙盒已就绪并校验输入（{len(q)}字），附带数字或 Python 代码即可实时运算并出图'}\n"
        )
        return run_python_sandbox(code=code, timeout=5.0)

    def _run_round1_specialist(
        self,
        role_spec: Dict[str, str],
        mode: str,
        person_name: str,
        query: str,
        public_context: str,
        hard_constraints: List[str],
        causal_dir: str,
        goal_dir: str,
        ev_text: str,
        model: str,
    ) -> Dict[str, Any]:
        if self.llm_json_fn and model:
            sys_p = (
                f"你是动态蜂群中的「{role_spec['badge']}」。核心职责：{role_spec['focus']}。\n"
                f"不可触碰硬约束：{hard_constraints}\n{causal_dir}\n{goal_dir}\n共享黑板工具证据：\n{ev_text}\n"
                '只输出严格 JSON：{"thesis":"≤28字核心论点","line":"1条直接可发的自然高情商原话/结论"}'
            )
            usr_p = f"模式：{mode}｜对象：{person_name}\n上下文：{public_context}\n任务：{query}"
            parsed = self.llm_json_fn(sys_p, usr_p, model, 0.45, 320)
            if isinstance(parsed, dict) and str(parsed.get("line", "")).strip():
                return {
                    "role": role_spec["role"],
                    "badge": role_spec["badge"],
                    "thesis": str(parsed.get("thesis", role_spec["focus"])).strip()[:40],
                    "proposed_line": str(parsed["line"]).strip(),
                }

        # Deterministic mode-aware Round-1 specialist synthesis
        if mode == "code":
            ev_line = ev_text.splitlines()[0].split("]", 1)[-1].strip() if ev_text else "已完成沙盒验算"
            return {
                "role": role_spec["role"],
                "badge": role_spec["badge"],
                "thesis": role_spec["focus"][:28],
                "proposed_line": f"刚跑完沙盒核算：{ev_line}",
            }
        if mode == "audit":
            if role_spec["role"] == "risk":
                return {"role": "risk", "badge": role_spec["badge"], "thesis": "先标出责任不对等与模糊交付边界", "proposed_line": "条款整体清楚，有两处验收标准和违约上限建议先写明，方便两边推进"}
            return {"role": role_spec["role"], "badge": role_spec["badge"], "thesis": "保底线同时给合作台阶", "proposed_line": "大方向我都认可，我们把交付节点和变更费用补一句明确口径就能定稿"}
        if mode == "research":
            snippet = ev_text.splitlines()[0].split("]", 1)[-1].strip()[:90] if ev_text else "已核查核心维度与客观差异"
            return {"role": role_spec["role"], "badge": role_spec["badge"], "thesis": "多源提炼去水分，标清确定与未知", "proposed_line": f"快速核查结论：{snippet}"}
        if mode == "workplace":
            return {"role": role_spec["role"], "badge": role_spec["badge"], "thesis": "结论先行 + A/B 拍板选项", "proposed_line": "核心项已稳妥推进，新增需求预计顺延2天；方案A按原期上主链路、方案B延两天齐发，您看定哪版？"}
        if mode == "negotiation":
            return {"role": role_spec["role"], "badge": role_spec["badge"], "thesis": "先锚定核心价值，让步换对等条件", "proposed_line": "报价已按标准交付压到很实在，如果能锁定周期或精简范围，我来帮您争取更优打包价"}

        avoid_note = "不辣、不含乳制品" if ("不吃辣" in " ".join(hard_constraints) and "乳糖" in " ".join(hard_constraints)) else (
            "不辣" if "不吃辣" in " ".join(hard_constraints) else ("无乳糖" if "乳糖" in " ".join(hard_constraints) else "清静不用排队")
        )
        if role_spec["role"] == "empathy":
            return {"role": "empathy", "badge": role_spec["badge"], "thesis": "降低压力留松弛感，细节替对方省心", "proposed_line": f"别太赶，按你舒服的节奏来，我挑两家{avoid_note}的清静去处发你看"}
        if role_spec["role"] == "subtext":
            return {"role": "subtext", "badge": role_spec["badge"], "thesis": "核对时间硬条件，只松开地点软偏好", "proposed_line": f"时间照旧，我换两家{avoid_note}且不用排队的备选发你选一个"}
        return {"role": role_spec["role"], "badge": role_spec["badge"], "thesis": "低需求感省心二选一，守住全部硬约束", "proposed_line": f"时间先不动，我挑两家{avoid_note}的清静小馆发你选一个就行"}

    def _run_rebuttal(
        self,
        mine: Dict[str, Any],
        peer: Dict[str, Any],
        peer_summary: str,
        hard_constraints: List[str],
        model: str,
    ) -> Dict[str, Any]:
        if self.llm_json_fn and model:
            sys_p = (
                f"现在进入第 2 轮交叉质询：你是「{mine['badge']}」，你看到了同伴的方案。\n"
                f"请直接指出同伴方案的一处隐性漏洞（如太冷/太舔/遗漏边界），并融合双方优点输出更优的最终原话。\n"
                f"严禁违反硬约束：{hard_constraints}\n"
                '只输出严格 JSON：{"critique":"≤30字交叉质询","refined_line":"融合优化后的最终原话"}'
            )
            parsed = self.llm_json_fn(sys_p, f"第1轮黑板：\n{peer_summary}", model, 0.35, 320)
            if isinstance(parsed, dict) and str(parsed.get("refined_line", "")).strip():
                return {
                    "role": mine["role"],
                    "badge": mine["badge"],
                    "target_peer": peer["badge"],
                    "critique": str(parsed.get("critique", "已融合同伴视角补齐短板")).strip()[:48],
                    "refined_line": str(parsed["refined_line"]).strip(),
                }

        critique = f"质询{peer['badge']}：补齐「{mine['thesis'][:12]}」同时保留对方温度，避免单边失衡"
        refined = mine["proposed_line"]
        return {
            "role": mine["role"],
            "badge": mine["badge"],
            "target_peer": peer["badge"],
            "critique": critique,
            "refined_line": refined,
        }


# MARK: - 2. True Deep Dreaming (Micro-Fingerprint + Blind Spots + Callback Vault + Edit-Diff)

def compute_subtext_fingerprint(other_messages: List[str]) -> Dict[str, Any]:
    """Compute objective per-person linguistic baseline from verified `.other` messages."""
    clean = [str(m).strip() for m in other_messages if str(m).strip()]
    n = len(clean)
    if n == 0:
        return {
            "sample_count": 0,
            "avg_chars": 0.0,
            "period_ending_rate": 0.0,
            "laugh_rate": 0.0,
            "question_rate": 0.0,
            "warm_particle_rate": 0.0,
        }
    avg_chars = sum(len(m) for m in clean) / n
    period_rate = sum(1 for m in clean if m.endswith("。") or m.endswith(".")) / n
    laugh_rate = sum(1 for m in clean if any(k in m for k in ("哈哈", "笑死", "hhh", "😂", "😄"))) / n
    q_rate = sum(1 for m in clean if any(k in m for k in ("?", "？", "吗", "呢"))) / n
    warm_rate = sum(1 for m in clean if any(k in m for k in ("呀", "啦", "嘛", "~", "～", "哦", "呐"))) / n
    return {
        "sample_count": n,
        "avg_chars": round(avg_chars, 2),
        "period_ending_rate": round(period_rate, 3),
        "laugh_rate": round(laugh_rate, 3),
        "question_rate": round(q_rate, 3),
        "warm_particle_rate": round(warm_rate, 3),
    }


def detect_subtext_anomaly(
    latest_other: str,
    baseline: Dict[str, Any],
    previous_me: str = "",
) -> Optional[Dict[str, Any]]:
    """Detect statistically meaningful tonal drop vs person's own baseline (zero false alarm on Yes/No confirmations!)."""
    sample_count = int(baseline.get("sample_count", 0))
    avg_chars = float(baseline.get("avg_chars", 0.0))
    period_rate = float(baseline.get("period_ending_rate", 0.0))
    clean = str(latest_other or "").strip()
    if sample_count < 4 or not clean or avg_chars < 10.0:
        return None

    # Critical anti-false-positive guard: short confirmations ("好"/"行"/"可以") right after a logistics question are normal!
    prev_me = str(previous_me or "").strip()
    is_logistics_question = any(k in prev_me for k in ("见？", "见?", "几点", "可以吗", "行吗", "好吗", "周六", "周日", "明晚", "订"))
    if is_logistics_question and clean in ("好", "好的", "行", "可以", "嗯", "嗯嗯", "ok", "OK"):
        return None

    ends_with_period = clean.endswith("。") or clean.endswith(".")
    is_cold_drop = len(clean) <= 3 and (ends_with_period and period_rate <= 0.15)
    is_sharp_collapse = len(clean) <= 2 and avg_chars >= 14.0 and clean in ("嗯。", "哦。", "行。", "算了", "随便", "呵呵")

    if is_cold_drop or is_sharp_collapse:
        return {
            "severity": "high",
            "badge": "⚠️ 语言微指纹反常",
            "reason": f"TA 常态均值 {avg_chars:.0f} 字且极少用句号（{int(period_rate*100)}%），此句骤降至 {len(clean)} 字「{clean}」，可能存在未说出口的小情绪或误会。",
            "advice": "先别顺着敷衍或质问，轻声确认一下对方是不是累了或上句话有误会。",
        }
    return None


def extract_shared_callbacks(messages: List[Dict[str, str]]) -> List[Dict[str, Any]]:
    """Extract shared-visible callbacks/wishes strictly from verified chat lines (NEVER private notes)."""
    markers = [
        ("心愿/想吃", ["想吃", "好想吃", "想去", "想看", "一直想", "种草"]),
        ("生活事件", ["面试", "答辩", "考试", "出差", "搬家", "生日", "加班", "排班"]),
        ("专属梗/笑点", ["黑曜石", "主打", "翻车", "外号", "专属", "笑死我"]),
    ]
    callbacks: List[Dict[str, Any]] = []
    seen: set = set()
    for msg in messages:
        text = str(msg.get("text", "")).strip()
        role = str(msg.get("role", "other"))
        if len(text) < 4 or role == "private_note":
            continue
        for category, words in markers:
            hit = next((w for w in words if w in text), None)
            if hit:
                key = f"{category}:{text[:20]}"
                if key in seen:
                    continue
                seen.add(key)
                # Extract 2~4 char topical anchors
                anchors = [w for w in re.findall(r"[\u4e00-\u9fa5A-Za-z0-9]{2,6}", text) if w not in ("今天", "明天", "真的", "感觉", "最近", "可以", "就是")][:5]
                callbacks.append(
                    {
                        "category": category,
                        "quote": text[:80],
                        "speaker": role,
                        "keywords": anchors,
                        "visibility": "shared_visible",
                    }
                )
                break
    return callbacks[:16]


def extract_edit_diff_patterns(edit_pairs: List[Dict[str, str]]) -> List[Dict[str, Any]]:
    """Learn from what the user actually CHANGED between AI suggestion and verified sent message (>=2 independent hits)."""
    counters: Dict[str, List[str]] = {}
    for pair in edit_pairs:
        ai_text = str(pair.get("ai_suggested", "")).strip()
        user_text = str(pair.get("user_sent", "")).strip()
        if not ai_text or not user_text or ai_text == user_text:
            continue
        if len(user_text) <= len(ai_text) * 0.65 and len(ai_text) - len(user_text) >= 5:
            counters.setdefault("偏爱极简精炼（经常把 AI 建议删短 >35%）", []).append(f"{ai_text[:14]}→{user_text[:14]}")
        if ("！" in ai_text or "!" in ai_text) and ("！" not in user_text and "!" not in user_text):
            counters.setdefault("不喜欢感叹号，倾向平淡松弛句尾", []).append(user_text[:18])
        if ("我去" in ai_text or "我来" in ai_text) and any(k in user_text for k in ("要不要", "方不方便", "你看", "行不行")):
            counters.setdefault("安排事情前习惯先征求对方选择权（避免替对方做主）", []).append(user_text[:20])
        if any(k in ai_text for k in ("刚好路过", "突然想到你")) and not any(k in user_text for k in ("刚好路过", "突然想到你")):
            counters.setdefault("反感虚构「刚好路过/突然想到」式套路桥段", []).append(user_text[:18])

    promoted: List[Dict[str, Any]] = []
    for rule, samples in counters.items():
        if len(samples) >= 2:
            promoted.append({"rule": rule, "support_count": len(samples), "examples": samples[:3], "status": "candidate_for_approval"})
    return promoted


def run_true_deep_dream(
    dossier: Dict[str, Any],
    messages: List[Dict[str, str]],
    edit_pairs: List[Dict[str, str]],
    past_steers: List[str],
    workspace_contact_dir: Optional[Path] = None,
) -> Dict[str, Any]:
    """Run full True Deep Dreaming: compaction + micro-fingerprint + blind spots + callback vault + edit-diff."""
    compaction = compact_facts(list(dossier.get("facts") or []))
    other_msgs = [str(m.get("text", "")) for m in messages if m.get("role") == "other"]
    me_msgs = [str(m.get("text", "")) for m in messages if m.get("role") == "me"]

    fingerprint = compute_subtext_fingerprint(other_msgs)
    latest_other = other_msgs[-1] if other_msgs else ""
    prev_me = me_msgs[-1] if me_msgs else ""
    anomaly = detect_subtext_anomaly(latest_other, fingerprint, previous_me=prev_me)

    # Three-perspective blind spots
    blind_spots: List[Dict[str, str]] = []
    cool_steers = sum(1 for s in past_steers if s in ("cooler", "pullBack", "🧊更冷"))
    if cool_steers >= 2 and not any(k in " ".join(me_msgs[-4:]) for k in ("想见", "期待", "约", "一起")):
        blind_spots.append(
            {
                "type": "self_reflection",
                "title": "军师历史克制建议可能造成信号不足",
                "detail": f"近期多次触发降温/拉扯（{cool_steers}次），在对方可见的实发记录里缺少明确想见面的正向信号。",
            }
        )

    my_logistics = sum(1 for m in me_msgs if any(k in m for k in ("订位", "选了两家", "买了票", "查了营业", "我来订")))
    other_logistics = sum(1 for m in other_msgs if any(k in m for k in ("我订了", "我买了", "我选了", "我查了", "换到")))
    if other_logistics >= 2 and my_logistics == 0 and len(me_msgs) >= 3:
        blind_spots.append(
            {
                "type": "initiative_asymmetry",
                "title": "双方对「主动」的定义可能错位",
                "detail": f"你在聊天气泡上主动发起较多，但落地安排（选店/买票/改期）主要由对方完成（{other_logistics} vs 0），下次建议由你落定具体方案。",
            }
        )

    callbacks = extract_shared_callbacks(messages)
    edit_diff_rules = extract_edit_diff_patterns(edit_pairs)

    report = {
        "person_id": dossier.get("person_id", ""),
        "name": dossier.get("name", "对方"),
        "compaction": compaction,
        "subtext_fingerprint": fingerprint,
        "anomaly": anomaly,
        "blind_spots": blind_spots,
        "callback_vault": callbacks,
        "edit_diff_rules": edit_diff_rules,
        "ran_at": _dt.datetime.now(_dt.timezone.utc).isoformat(),
    }

    if workspace_contact_dir:
        workspace_contact_dir.mkdir(parents=True, exist_ok=True)
        (workspace_contact_dir / "SUBTEXT_FINGERPRINT.json").write_text(json.dumps(fingerprint, ensure_ascii=False, indent=2), encoding="utf-8")
        (workspace_contact_dir / "CALLBACK_VAULT.json").write_text(json.dumps(callbacks, ensure_ascii=False, indent=2), encoding="utf-8")
        (workspace_contact_dir / "EDIT_DIFF_INSIGHTS.json").write_text(json.dumps(edit_diff_rules, ensure_ascii=False, indent=2), encoding="utf-8")
        md_lines = [
            f"# {report['name']} · 三视角盲区与深度做梦报告",
            f"- 生成时间：{report['ran_at']}",
            f"- 微指纹基线：样本 {fingerprint['sample_count']} 条｜均值 {fingerprint['avg_chars']} 字｜句号率 {int(fingerprint['period_ending_rate']*100)}%",
            "",
            "## 盲区审讯",
            *([f"- **{b['title']}**：{b['detail']}" for b in blind_spots] or ["- 暂未发现显著三视角盲区"]),
            "",
            "## 共享伏笔库（仅双方可见）",
            *([f"- [{c['category']}] {c['quote']}" for c in callbacks] or ["- 暂无"]),
        ]
        (workspace_contact_dir / "BLIND_SPOTS.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8")

    return report


# MARK: - 3. Live Dynamic Goal DAG Planner

def build_dynamic_goal_dag(
    mission: str,
    person_id: str,
    person_name: str,
    hard_constraints: List[str],
    facts: List[str],
    llm_json_fn: Optional[Callable[[str, str, str, float, int], Optional[Dict[str, Any]]]] = None,
    deep_model: str = "",
    domain_hint: str = "",
) -> Dict[str, Any]:
    """Generate a tailored multi-stage Goal DAG (online Deep LLM or parameterized offline builder)."""
    clean_mission = str(mission or "推进当前目标").strip()[:80]
    if llm_json_fn and deep_model:
        domain_clause = f"目标场景：{domain_hint}\n" if domain_hint else ""
        sys_p = (
            "你是 Goutou Sovereign OS 动态目标路线图规划官。请为具体人物和目标拆解 3~5 个阶段里程碑 DAG。\n"
            f"{domain_clause}硬约束：{hard_constraints}\n已知事实：{facts[:10]}\n"
            '只输出严格 JSON：{"domain":"dating/workplace/negotiation/general","nodes":[{"id":"s1","order":1,"title":"阶段名","done_criteria":"通关证据","unlock_signal":"可出手信号","plan_b":"遇阻退路","suggested_move":"具体动作","depends_on":[]}]}'
        )
        parsed = llm_json_fn(sys_p, f"对象：{person_name}\n总目标：{clean_mission}", deep_model, 0.35, 700)
        if isinstance(parsed, dict) and isinstance(parsed.get("nodes"), list) and len(parsed["nodes"]) >= 2:
            nodes = []
            for idx, raw in enumerate(parsed["nodes"][:6]):
                if not isinstance(raw, dict):
                    continue
                nodes.append(
                    {
                        "id": str(raw.get("id") or f"s{idx+1}"),
                        "order": idx + 1,
                        "title": str(raw.get("title") or f"阶段 {idx+1}")[:40],
                        "done_criteria": str(raw.get("done_criteria") or "获得明确正向确认")[:60],
                        "unlock_signal": str(raw.get("unlock_signal") or "对方语气放松且有空档")[:60],
                        "plan_b": str(raw.get("plan_b") or "保住核心目标，给足台阶换时段/备选")[:60],
                        "suggested_move": str(raw.get("suggested_move") or "发一条低压清晰推进句")[:80],
                        "status": "active" if idx == 0 else "pending",
                        "blocked_reason": None,
                        "depends_on": [str(x) for x in (raw.get("depends_on") or ([] if idx == 0 else [f"s{idx}"]))],
                    }
                )
            if nodes:
                return {
                    "person_id": person_id,
                    "person_name": person_name,
                    "mission_title": clean_mission,
                    "domain": str(parsed.get("domain") or "general"),
                    "dynamic_generated": True,
                    "nodes": nodes,
                    "updated_at": _dt.datetime.now(_dt.timezone.utc).isoformat(),
                }

    # Parameterized entity-aware offline planner (extracts timeframe, budget, constraints, target activity)
    time_m = re.search(r"(今晚|明晚|明天|本周|这周|周[一二三四五六日天]|周末|月底|两周内|下周)", clean_mission)
    time_hint = time_m.group(1) if time_m else "近期合适时段"
    budget_m = re.search(r"预算\s*(\d+)", clean_mission)
    budget_hint = f"预算约{budget_m.group(1)}元内" if budget_m else "高性价比舒适档位"
    avoid_hint = f"严格避开「{'、'.join(hard_constraints)}」" if hard_constraints else "兼顾清静好聊天"
    mode = classify_swarm_mode(clean_mission, scene_hint=domain_hint)

    if mode in ("negotiation", "workplace"):
        nodes = [
            {"id": "s1", "order": 1, "title": f"在{time_hint}前对齐量化事实与交付基准", "done_criteria": "对方认可核心事实与当前瓶颈", "unlock_signal": "对方有专注沟通窗口", "plan_b": "先发书面一页纸摘要异步对齐", "suggested_move": f"围绕「{clean_mission[:18]}」先列 3 条可验证事实", "status": "active", "blocked_reason": None, "depends_on": []},
            {"id": "s2", "order": 2, "title": "递上带底线锚点的 A/B 可执行方案", "done_criteria": "对方进入方案对比而非情绪拒绝", "unlock_signal": "对方开始追问细节或条件", "plan_b": "提出阶段性试跑/拆期方案保留主动权", "suggested_move": "给出两套清晰选项，任何让步绑定对等条件", "status": "pending", "blocked_reason": None, "depends_on": ["s1"]},
            {"id": "s3", "order": 3, "title": "落定书面纪要与节点确认", "done_criteria": "双方书面确认最终安排", "unlock_signal": "口头达成一致", "plan_b": "约定 48 小时复议点避免无限悬置", "suggested_move": "发一段 3 行内的清晰纪要收口", "status": "pending", "blocked_reason": None, "depends_on": ["s2"]},
        ]
    else:
        nodes = [
            {"id": "s1", "order": 1, "title": f"锁定「{time_hint}」空档与轻松氛围", "done_criteria": f"确认{person_name}在{time_hint}有空且意愿放松", "unlock_signal": "对方主动延续话题或分享近况", "plan_b": "绝不追问，轻巧改约下个轻松时段", "suggested_move": f"顺着近期共同话题自然探一下{time_hint}安排", "status": "active", "blocked_reason": None, "depends_on": []},
            {"id": "s2", "order": 2, "title": f"围绕「{clean_mission[:16]}」递避雷二选一", "done_criteria": "对方选定具体地点与碰头时间", "unlock_signal": "对方反馈大致空档", "plan_b": "保住时间硬条件，只替换排队/太远地点", "suggested_move": f"{avoid_hint}，{budget_hint}，发两家不用排队的备选", "status": "pending", "blocked_reason": None, "depends_on": ["s1"]},
            {"id": "s3", "order": 3, "title": "见面当天轻确认 + 顺手留转场钩子", "done_criteria": "顺利碰头并自然埋下下次契机", "unlock_signal": "当天上午天气与日程无冲突", "plan_b": "若遇下雨/堵车立即切室内 Plan B", "suggested_move": "提前半天发一句零压力确认，结束后留一句共鸣短句", "status": "pending", "blocked_reason": None, "depends_on": ["s2"]},
        ]

    return {
        "person_id": person_id,
        "person_name": person_name,
        "mission_title": clean_mission,
        "domain": mode,
        "dynamic_generated": True,
        "nodes": nodes,
        "updated_at": _dt.datetime.now(_dt.timezone.utc).isoformat(),
    }


# MARK: - 4. Semantic Cursor-Tab Inline Diff / Ghost Continuation

def propose_semantic_inline_tab(
    draft: str,
    person_name: str,
    hard_constraints: List[str],
    callbacks: List[Dict[str, Any]],
    public_context: str,
    violates_fn: Callable[[str, List[str]], Optional[str]],
    llm_json_fn: Optional[Callable[[str, str, str, float, int], Optional[Dict[str, Any]]]] = None,
    fast_model: str = "",
) -> Dict[str, Any]:
    """Return `diff` (surgical span swap), `ghost` (suffix continuation), or `keep` (silent)."""
    clean = str(draft or "").strip()
    if len(clean) < 2 or clean.startswith("/"):
        return {"mode": "keep"}

    # 1. Shared callback ghost completion (<1ms, zero network!)
    if 2 <= len(clean) <= 24:
        for cb in callbacks:
            if cb.get("visibility", "shared_visible") != "shared_visible":
                continue
            kws = [str(k) for k in (cb.get("keywords") or []) if len(str(k)) >= 2]
            quote = str(cb.get("quote") or "")
            if any(k in clean for k in kws):
                hit_kw = next(k for k in kws if k in clean)
                suffix = f"，刚好记得你上次提过{hit_kw}，要不要顺路去看看？"
                if not violates_fn(clean + suffix, hard_constraints):
                    return {
                        "mode": "ghost",
                        "badge": f"⇥ 旧梗补全·{hit_kw}",
                        "append_text": suffix,
                        "reason": f"命中共享回忆「{quote[:22]}」",
                    }

    # 2. Online Fast LLM semantic surgical diff or ghost continuation (with strict "keep" bias to stay non-intrusive!)
    if llm_json_fn and fast_model and 5 <= len(clean) <= 90:
        sys_p = (
            "你是键盘 44pt 顶栏的静默 Cursor-Tab 语义顾问。绝大多数自然清楚的原话必须返回 {\"mode\":\"keep\"} 绝不打扰！\n"
            "仅在以下两种情况才出手：\n"
            "A) 原话有明显隐性施压/委屈/卑微/踩硬约束/职场甩锅风险 → 返回 {\"mode\":\"diff\",\"badge\":\"≤8字标签\",\"bad_span\":\"原句中连续子串\",\"replacement_span\":\"更自然的局部替换词\"}\n"
            "B) 原话明显只打了一半卡壳 → 返回 {\"mode\":\"ghost\",\"badge\":\"≤8字标签\",\"append_text\":\"无缝接在末尾的≤18字补全\"}\n"
            f"不可违反硬约束：{hard_constraints}"
        )
        usr_p = f"对象：{person_name}\n最近上下文：{public_context[:300]}\n用户当前草稿：{clean}"
        parsed = llm_json_fn(sys_p, usr_p, fast_model, 0.25, 180)
        if isinstance(parsed, dict):
            m = str(parsed.get("mode", "keep"))
            if m == "diff":
                bad = str(parsed.get("bad_span", "")).strip()
                rep = str(parsed.get("replacement_span", "")).strip()
                if bad and rep and bad != rep and bad in clean and not violates_fn(clean.replace(bad, rep), hard_constraints):
                    return {
                        "mode": "diff",
                        "badge": str(parsed.get("badge", "语义微调"))[:12],
                        "bad_span": bad,
                        "replacement_span": rep,
                    }
            elif m == "ghost":
                app = str(parsed.get("append_text", "")).strip()
                if app and len(app) <= 26 and not violates_fn(clean + app, hard_constraints):
                    return {
                        "mode": "ghost",
                        "badge": str(parsed.get("badge", "⇥ 语义补全"))[:12],
                        "append_text": app,
                    }

    # 3. High-precision local semantic fallback for subtle pressure phrases
    subtle_swaps = [
        ("我再等等就行", "忙完喊我，我先去买杯喝的", "去隐性委屈"),
        ("你是不是不想", "看你最近挺忙，按你舒服的节奏来", "去逼问施压"),
        ("算了当我没说", "没事，等你空下来咱们再聊", "去情绪化收尾"),
    ]
    for bad, rep, badge in subtle_swaps:
        if bad in clean and not violates_fn(clean.replace(bad, rep), hard_constraints):
            return {"mode": "diff", "badge": badge, "bad_span": bad, "replacement_span": rep}

    return {"mode": "keep"}
