"""Unit & integration tests for Goutou Sovereign Brain Server v5.0.8 (zero external deps)."""

from __future__ import annotations

import json
import tempfile
import unittest
import urllib.error
import urllib.request
from pathlib import Path

from server.goutou_brain_server import GoutouBrainServer, _strip_reasoning_blocks, violates_hard_constraints
from server.live_inbox import merge_incremental_messages
from server.wechat_companion import classify_bubble_role, convert_raw_uia_probe, parse_session_item_text


class GoutouBrainServerTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.data_dir = Path(self._tmp.name)
        self.token = "unit-test-secret-token"
        self.server = GoutouBrainServer(
            host="127.0.0.1",
            port=0,
            data_dir=self.data_dir,
            auth_token=self.token,
            fast_model="demo-fast",
            deep_model="demo-deep",
            vision_model="demo-vision",
            allow_network=False,
            enable_dream_daemon=False,
        )
        self.port = self.server.start_background()
        self.base = f"http://127.0.0.1:{self.port}"

    def tearDown(self) -> None:
        self.server.stop()
        self._tmp.cleanup()

    def _req(self, method: str, path: str, body=None, auth: bool = True):
        headers = {"Content-Type": "application/json"}
        if auth:
            headers["Authorization"] = f"Bearer {self.token}"
        data = json.dumps(body, ensure_ascii=False).encode("utf-8") if body is not None else None
        req = urllib.request.Request(f"{self.base}{path}", data=data, headers=headers, method=method)
        with urllib.request.urlopen(req, timeout=5.0) as resp:
            return resp.status, resp.headers.get("Content-Type", ""), resp.read().decode("utf-8")

    def test_01_health_and_bearer_auth_enforcement(self) -> None:
        # Missing Bearer token must be rejected with 401
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self._req("GET", "/v1/health", auth=False)
        self.assertEqual(ctx.exception.code, 401)

        status, _, raw = self._req("GET", "/v1/health", auth=True)
        self.assertEqual(status, 200)
        data = json.loads(raw)
        self.assertTrue(data["ok"])
        self.assertEqual(data["version"], "5.0.16")
        self.assertIn("live_inbox", data["capabilities"])
        self.assertGreaterEqual(data["mcp_tool_count"], 6)
        self.assertIn("python_sandbox", data["capabilities"])
        self.assertIn("tool_forge", data["capabilities"])
        self.assertIn("swarm_2round", data["capabilities"])
        self.assertEqual(data["models"], ["demo-fast", "demo-deep", "demo-vision"])

    def test_02_web_console_html_served(self) -> None:
        status, ctype, raw = self._req("GET", "/", auth=False)
        self.assertEqual(status, 200)
        self.assertIn("text/html", ctype)
        self.assertIn("Goutou OS Ultra", raw)
        self.assertIn("/v1/agent/stream", raw)

    def test_03_mcp_jsonrpc_list_call_and_error(self) -> None:
        # Initialize + tools/list
        _, _, init_raw = self._req("POST", "/v1/mcp/rpc", {"jsonrpc": "2.0", "id": 1, "method": "initialize"})
        self.assertEqual(json.loads(init_raw)["result"]["serverInfo"]["name"], "goutou-brain-mcp")

        _, _, list_raw = self._req("POST", "/v1/mcp/rpc", {"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
        tools = json.loads(list_raw)["result"]["tools"]
        tool_names = {t["name"] for t in tools}
        self.assertTrue({"mcp.weather", "mcp.baike_search", "mcp.amap_poi", "mcp.web_fetch", "mcp.calendar_conflict"}.issubset(tool_names))

        # Seed a local calendar conflict and verify mcp.calendar_conflict detects it
        (self.data_dir / "calendar.json").write_text(
            json.dumps([{"date": "2026-12-31", "period": "晚上", "title": "项目封版评审"}], ensure_ascii=False),
            encoding="utf-8",
        )
        _, _, call_raw = self._req(
            "POST",
            "/v1/mcp/rpc",
            {
                "jsonrpc": "2.0",
                "id": 3,
                "method": "tools/call",
                "params": {"name": "mcp.calendar_conflict", "arguments": {"date": "2026-12-31", "period": "晚上"}},
            },
        )
        call_res = json.loads(call_raw)["result"]
        self.assertFalse(call_res["isError"])
        self.assertTrue(call_res["structuredContent"]["has_conflict"])
        self.assertIn("项目封版评审", call_res["structuredContent"]["summary"])

        # SSRF guard on mcp.web_fetch
        _, _, ssrf_raw = self._req(
            "POST",
            "/v1/mcp/rpc",
            {
                "jsonrpc": "2.0",
                "id": 4,
                "method": "tools/call",
                "params": {"name": "mcp.web_fetch", "arguments": {"url": "http://127.0.0.1:8080/secret"}},
            },
        )
        self.assertIn("拦截", json.loads(ssrf_raw)["result"]["structuredContent"]["error"])

        # Unknown RPC method returns JSON-RPC error -32601
        _, _, err_raw = self._req("POST", "/v1/mcp/rpc", {"jsonrpc": "2.0", "id": 5, "method": "unknown/method"})
        self.assertEqual(json.loads(err_raw)["error"]["code"], -32601)

    def test_04_parallel_debate_and_hard_constraint_firewall(self) -> None:
        self.assertEqual(violates_hard_constraints("今晚去吃重庆麻辣火锅", ["不吃辣"]), "不吃辣")
        self.assertIsNone(violates_hard_constraints("挑家清汤不辣的小馆子", ["不吃辣"]))
        self.assertEqual(violates_hard_constraints("请你喝芝士奶茶呀", ["乳糖不耐受"]), "乳糖不耐受")
        self.assertIsNone(violates_hard_constraints("我点杯无乳糖燕麦奶给你", ["乳糖不耐受"]))
        self.assertEqual(violates_hard_constraints("请你吃花生酱吐司", ["对花生过敏"]), "对花生过敏")

        status, _, raw = self._req(
            "POST",
            "/v1/agent/debate",
            {
                "query": "她说那家火锅人太多不想排队，帮我查上海天气并换个地方",
                "person_name": "林夏",
                "scene": "dating",
                "city": "上海",
                "hard_constraints": ["不吃辣", "乳糖不耐受"],
                "public_context": "她说人太多不想排队",
            },
        )
        self.assertEqual(status, 200)
        res = json.loads(raw)
        self.assertEqual(len(res["specialists"]), 4)
        roles = [s["role"] for s in res["specialists"]]
        self.assertEqual(roles, ["strategist", "empathy", "twinCritic", "voiceSynthesizer"])
        self.assertGreaterEqual(len(res["reply_cards"]), 1)
        self.assertGreaterEqual(len(res["mcp_evidence"]), 2)
        for card in res["reply_cards"]:
            self.assertIsNone(violates_hard_constraints(card["text"], ["不吃辣", "乳糖不耐受"]))

    def test_05_sse_streaming_endpoint(self) -> None:
        status, ctype, raw = self._req(
            "POST",
            "/v1/agent/stream",
            {
                "query": "老板临时加需求要延期怎么汇报",
                "person_name": "王总",
                "scene": "workplace",
                "hard_constraints": [],
            },
        )
        self.assertEqual(status, 200)
        self.assertIn("text/event-stream", ctype)
        self.assertIn("event: specialist", raw)
        self.assertIn("event: done", raw)
        self.assertIn("方案A", raw)

    def test_06_sync_push_pull_dream_compaction_and_warroom(self) -> None:
        pid = "person-demo-001"
        push_body = {
            "dossiers": [
                {
                    "person_id": pid,
                    "name": "林夏",
                    "scene": "dating",
                    "facts": [
                        "刚搬到静安区上班更近",
                        "喜欢独立胶片展",
                        "喜欢独立胶片展",
                        "之前住在浦东张江",
                        "不吃辣也不喝咖啡",
                        "周三晚上通常上瑜伽课",
                        "养了一只布偶猫",
                    ],
                    "hard_constraints": ["不吃辣"],
                    "goal_dag": {
                        "mission_title": "本周敲定周六看展晚饭",
                        "nodes": [
                            {"id": "s1", "order": 1, "title": "探口风", "status": "completed"},
                            {"id": "s2", "order": 2, "title": "省心二选一", "status": "blocked", "blocked_reason": "原店排队太久"},
                        ],
                    },
                }
            ],
            "open_loops": [
                {
                    "id": "loop-1",
                    "person_id": pid,
                    "person_name": "林夏",
                    "title": "确认周六下午两点看展",
                    "suggested_line": "周六两点展馆门口见？",
                    "trigger_at": "2020-01-01T00:00:00Z",
                    "reason": "已到黄金确认窗口",
                }
            ],
            "causal_stats": [
                {"person_id": pid, "tactic_tag": "具体二选一", "wins": 4, "neutrals": 1, "losses": 0, "last_evidence": "爽快选了A"}
            ],
            "taste_rules": ["6~14字自然短句"],
        }
        status, _, raw = self._req("POST", "/v1/sync/push", push_body)
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(raw)["synced_dossiers"], 1)

        # Verify Markdown mirror written to GoutouOS/CONTACTS/<pid>/DOSSIER.md
        md_file = self.data_dir / "GoutouOS" / "CONTACTS" / pid / "DOSSIER.md"
        self.assertTrue(md_file.exists())
        self.assertIn("刚搬到静安区", md_file.read_text(encoding="utf-8"))

        # Run Dream compaction -> removes duplicate + supersedes old 住在浦东 with 刚搬到静安 + saves undo snapshot
        status, _, cmp_raw = self._req("POST", "/v1/dream/compact", {"person_id": pid})
        self.assertEqual(status, 200)
        cmp_data = json.loads(cmp_raw)
        self.assertEqual(cmp_data["compacted_contacts"], 1)
        rep = cmp_data["reports"][0]
        self.assertEqual(rep["removed_duplicates"], 1)
        self.assertEqual(len(rep["resolved_contradictions"]), 1)
        self.assertIn("居住地已更新", rep["resolved_contradictions"][0])

        # Verify pull reflects compacted facts + preserved undo snapshot
        _, _, pull_raw = self._req("GET", "/v1/sync/pull")
        pull = json.loads(pull_raw)
        dossier = pull["dossiers"][0]
        self.assertIn("刚搬到静安区上班更近", dossier["facts"])
        self.assertNotIn("之前住在浦东张江", dossier["facts"])
        self.assertEqual(len(dossier["snapshots"]), 1)
        self.assertEqual(pull["taste_rules"], ["6~14字自然短句"])

        # Verify War-Room radar ranks urgent due open loop (3) before blocked DAG (2)
        _, _, wr_raw = self._req("GET", "/v1/warroom/overview")
        wr = json.loads(wr_raw)
        self.assertGreaterEqual(len(wr["radar"]), 2)
        self.assertEqual(wr["radar"][0]["priority"], 3)
        self.assertEqual(wr["radar"][1]["priority"], 2)
        self.assertEqual(wr["causal_stats"][0]["win_rate"], 80)

    def test_07_python_sandbox_execution_svg_and_security_blocks(self) -> None:
        # 1. Valid computation + SVG bar chart generation + zero-secret env isolation
        code = (
            "import math, statistics\n"
            "vals = [float(x) for x in ARGS['nums']]\n"
            "RESULT = {'sum': sum(vals), 'mean': round(statistics.mean(vals), 2), 'sqrt_max': round(math.sqrt(max(vals)), 2)}\n"
            "SVG_CHART = make_bar_chart_svg('测试对比', ['A', 'B', 'C'], vals)\n"
        )
        status, _, raw = self._req("POST", "/v1/sandbox/run", {"code": code, "args": {"nums": [9, 16, 25]}})
        self.assertEqual(status, 200)
        res = json.loads(raw)
        self.assertTrue(res["ok"])
        self.assertFalse(res["blocked"])
        self.assertEqual(res["result"]["sum"], 50.0)
        self.assertEqual(res["result"]["sqrt_max"], 5.0)
        self.assertIn("<svg", res["svg_chart"])

        # 2. Static AST gate MUST block os/subprocess/open/eval/dunder escapes
        malicious_snippets = [
            "import os\nRESULT = os.listdir('.')",
            "from subprocess import Popen\nRESULT = 1",
            "RESULT = open('/etc/passwd').read()",
            "RESULT = eval('1+1')",
            "RESULT = ().__class__.__bases__[0].__subclasses__()",
            "import importlib\nRESULT = importlib.import_module('os')",
        ]
        for snippet in malicious_snippets:
            status, _, raw = self._req("POST", "/v1/sandbox/run", {"code": snippet})
            self.assertEqual(status, 200)
            blk = json.loads(raw)
            self.assertFalse(blk["ok"], f"Failed to block: {snippet}")
            self.assertTrue(blk["blocked"], f"Must be statically blocked: {snippet}")
            self.assertGreaterEqual(len(blk["violations"]), 1)

        # 3. Hard timeout enforcement on infinite loop
        status, _, raw = self._req("POST", "/v1/sandbox/run", {"code": "while True:\n    pass", "timeout": 0.6})
        self.assertEqual(status, 200)
        to_res = json.loads(raw)
        self.assertFalse(to_res["ok"])
        self.assertEqual(to_res["exit_code"], 124)

    def test_08_tool_forge_hot_register_mcp_call_and_delete(self) -> None:
        # Forge a real mortgage tool from natural language goal
        status, _, raw = self._req("POST", "/v1/forge/create", {"goal": "帮我造一个房贷月供与利息对比图工具"})
        self.assertEqual(status, 200)
        forged = json.loads(raw)
        self.assertTrue(forged["ok"])
        self.assertEqual(forged["mcp_name"], "forged.mortgage_calc")
        self.assertIn("<svg", forged["test_run"]["svg_chart"])

        # Verify persisted + listed + hot-registered in live MCP JSON-RPC 2.0 tools/list
        _, _, list_raw = self._req("POST", "/v1/mcp/rpc", {"jsonrpc": "2.0", "id": 10, "method": "tools/list"})
        names = {t["name"] for t in json.loads(list_raw)["result"]["tools"]}
        self.assertIn("forged.mortgage_calc", names)
        self.assertIn("sandbox.python", names)

        # Call forged tool through standard MCP tools/call
        _, _, call_raw = self._req(
            "POST",
            "/v1/mcp/rpc",
            {
                "jsonrpc": "2.0",
                "id": 11,
                "method": "tools/call",
                "params": {"name": "forged.mortgage_calc", "arguments": {"principal": 2000000, "annual_rate": 0.03, "years": 30}},
            },
        )
        sc = json.loads(call_raw)["result"]["structuredContent"]
        self.assertTrue(sc["ok"])
        self.assertAlmostEqual(sc["result"]["monthly"], 8432.08, delta=2.0)

        # Reject unsafe forged tool code with 400
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self._req("POST", "/v1/forge/create", {"name": "evil_tool", "description": "bad", "code": "import os\nRESULT=os.environ"})
        self.assertEqual(ctx.exception.code, 400)

        # Delete forged tool and confirm unregistration
        _, _, del_raw = self._req("POST", "/v1/forge/delete", {"name": "mortgage_calc"})
        self.assertTrue(json.loads(del_raw)["removed"])
        _, _, list2_raw = self._req("POST", "/v1/mcp/rpc", {"jsonrpc": "2.0", "id": 12, "method": "tools/list"})
        names2 = {t["name"] for t in json.loads(list2_raw)["result"]["tools"]}
        self.assertNotIn("forged.mortgage_calc", names2)

    def test_09_dynamic_swarm_2round_rebuttal_code_and_sse(self) -> None:
        # 1. Code mode swarm runs real sandbox math + 2-round cross-examination
        status, _, raw = self._req(
            "POST",
            "/v1/agent/swarm",
            {"query": "/code 算一下贷款100万30年房贷月供", "person_name": "林夏", "hard_constraints": ["不吃辣"]},
        )
        self.assertEqual(status, 200)
        res = json.loads(raw)
        self.assertEqual(res["mode"], "code")
        self.assertTrue(res["sandbox_run"]["ok"])
        self.assertGreaterEqual(len(res["rebuttals"]), 2)
        self.assertGreaterEqual(len(res["reply_cards"]), 1)

        # 2. Dating/plan SSE stream emits spawn, tool, round1, rebuttal, twin, done
        status, ctype, sse_raw = self._req(
            "POST",
            "/v1/agent/swarm/stream",
            {
                "query": "/plan 周六约她静安看展并吃晚饭，避开火锅和奶茶",
                "person_name": "林夏",
                "city": "上海",
                "hard_constraints": ["不吃辣", "乳糖不耐受"],
            },
        )
        self.assertEqual(status, 200)
        self.assertIn("text/event-stream", ctype)
        for ev_name in ("event: spawn", "event: tool", "event: round1", "event: rebuttal", "event: twin", "event: done"):
            self.assertIn(ev_name, sse_raw)

    def test_10_true_deep_dream_fingerprint_anti_false_alarm_and_callbacks(self) -> None:
        # Baseline: warm chatty speaker (>= 14 chars, 0% period rate)
        warm_history = [
            {"role": "other", "text": "哈哈哈今天下班去逛了静安胶片展超好看呀"},
            {"role": "me", "text": "我也想看，周末有空吗"},
            {"role": "other", "text": "最近老加班好想吃一顿热乎乎的寿喜烧呀~"},
            {"role": "other", "text": "你之前烤焦的吐司真的像黑曜石笑死我了"},
            {"role": "other", "text": "周六下午两点我应该刚好可以出门呀"},
            {"role": "private_note", "text": "私密备注：她好想吃那家秘密甜品绝不能泄密"},
        ]
        # Case A: Logistics Yes/No question followed by "好" MUST NOT trigger cold anomaly!
        status, _, raw_ok = self._req(
            "POST",
            "/v1/dream/deep",
            {
                "person_id": "p-dream-1",
                "person_name": "林夏",
                "messages": warm_history + [{"role": "me", "text": "周六晚上七点见？"}, {"role": "other", "text": "好"}],
                "edit_pairs": [
                    {"ai_suggested": "我去接你吧！今天一定准时到！", "user_sent": "要不要我去接你"},
                    {"ai_suggested": "我来帮你订位置吧！马上安排！", "user_sent": "方不方便我来订位"},
                ],
                "past_steers": ["cooler", "cooler"],
            },
        )
        self.assertEqual(status, 200)
        d1 = json.loads(raw_ok)
        self.assertIsNone(d1["anomaly"])  # Zero false alarm on logistics confirmation!
        self.assertGreaterEqual(len(d1["callback_vault"]), 2)
        # Strict epistemic isolation: private_note MUST NEVER leak into callback_vault!
        self.assertFalse(any("私密备注" in cb["quote"] for cb in d1["callback_vault"]))
        # Edit-diff promotes repeated patterns (>=2 independent edits)
        self.assertGreaterEqual(len(d1["edit_diff_rules"]), 2)
        # Blind spots catches assistant over-steering
        self.assertTrue(any(b["type"] == "self_reflection" for b in d1["blind_spots"]))

        # Case B: Sudden cold period drop ("嗯。") after non-logistics message MUST fire anomaly!
        _, _, raw_cold = self._req(
            "POST",
            "/v1/dream/deep",
            {
                "person_id": "p-dream-1",
                "person_name": "林夏",
                "messages": warm_history + [{"role": "me", "text": "今天过得怎么样"}, {"role": "other", "text": "嗯。"}],
            },
        )
        d2 = json.loads(raw_cold)
        self.assertIsNotNone(d2["anomaly"])
        self.assertIn("微指纹", d2["anomaly"]["badge"])

    def test_11_dynamic_dag_and_semantic_inline_tab(self) -> None:
        # Live parameterized DAG extracts timeframe, budget, and constraints
        status, _, raw = self._req(
            "POST",
            "/v1/dag/plan",
            {
                "person_id": "p-dag-1",
                "person_name": "林夏",
                "mission": "周六约她静安看展吃晚饭，预算600",
                "hard_constraints": ["不吃辣", "乳糖不耐受"],
            },
        )
        self.assertEqual(status, 200)
        dag = json.loads(raw)["goal_dag"]
        self.assertTrue(dag["dynamic_generated"])
        self.assertGreaterEqual(len(dag["nodes"]), 3)
        joined_moves = " ".join(n["title"] + n["suggested_move"] for n in dag["nodes"])
        self.assertIn("周六", joined_moves)
        self.assertIn("600", joined_moves)
        self.assertIn("不吃辣", joined_moves)

        # Semantic inline tab: shared callback triggers ghost completion; subtle pressure triggers surgical diff
        _, _, ghost_raw = self._req(
            "POST",
            "/v1/agent/inline-tab",
            {
                "draft": "周五下班去吃寿喜烧",
                "person_name": "林夏",
                "hard_constraints": ["不吃辣"],
                "callbacks": [{"visibility": "shared_visible", "quote": "最近老加班好想吃寿喜烧", "keywords": ["寿喜烧"]}],
            },
        )
        g = json.loads(ghost_raw)
        self.assertEqual(g["mode"], "ghost")
        self.assertIn("寿喜烧", g["append_text"])

        _, _, diff_raw = self._req(
            "POST",
            "/v1/agent/inline-tab",
            {
                "draft": "没事你先忙，我再等等就行",
                "person_name": "林夏",
                "hard_constraints": ["不吃辣"],
                "callbacks": [],
            },
        )
        df = json.loads(diff_raw)
        self.assertEqual(df["mode"], "diff")
        self.assertEqual(df["bad_span"], "我再等等就行")
        self.assertIn("忙完喊我", df["replacement_span"])

    def test_12_v509_security_hardening_and_persistence(self) -> None:
        # 1. Sandbox MUST block str.format / format_map & frame attribute escape attempts
        escape_snippets = [
            "RESULT = '{0.__class__}'.format(())",
            "RESULT = '{a.__class__}'.format_map({'a': ()})",
            "g = (x for x in [1])\nRESULT = g.gi_frame",
        ]
        for snippet in escape_snippets:
            status, _, raw = self._req("POST", "/v1/sandbox/run", {"code": snippet})
            self.assertEqual(status, 200)
            blk = json.loads(raw)
            self.assertFalse(blk["ok"], f"Failed to block escape: {snippet}")
            self.assertTrue(blk["blocked"], f"Must be statically blocked: {snippet}")

        # 2. SSRF guard MUST block RFC1918 private, IPv6-mapped loopback, and integer-encoded loopback
        ssrf_urls = [
            "http://10.0.0.1/admin",
            "http://192.168.1.1/router",
            "http://172.16.0.5/internal",
            "http://[::ffff:127.0.0.1]:8080/secret",
            "http://2130706433/secret",
            "http://metadata.google.internal/computeMetadata/v1/",
        ]
        for bad_url in ssrf_urls:
            _, _, ssrf_raw = self._req(
                "POST",
                "/v1/mcp/rpc",
                {
                    "jsonrpc": "2.0",
                    "id": 99,
                    "method": "tools/call",
                    "params": {"name": "mcp.web_fetch", "arguments": {"url": bad_url}},
                },
            )
            sc = json.loads(ssrf_raw)["result"]["structuredContent"]
            self.assertIn("拦截", sc.get("error", ""), f"SSRF must block {bad_url}: {sc}")

        # 3. Reasoning <think> block stripping before JSON extraction
        stripped = _strip_reasoning_blocks('<think>internal {not:json}</think>\n{"ok": true, "line": "hello"}')
        self.assertEqual(json.loads(stripped)["line"], "hello")

        # 4. /v1/dag/plan auto-persists dossier even when contact was not pre-seeded
        _, _, dag_raw = self._req(
            "POST",
            "/v1/dag/plan",
            {
                "person_id": "p-brand-new",
                "person_name": "新朋友",
                "mission": "下周谈薪涨 20%",
                "domain_hint": "negotiation",
            },
        )
        self.assertTrue(json.loads(dag_raw)["ok"])
        persisted = self.server.store.get_dossier("p-brand-new")
        self.assertIsNotNone(persisted)
        self.assertEqual(persisted["goal_dag"]["domain"], "negotiation")

        # 5. Non-loopback bind without token auto-generates strong Bearer token
        lan_srv = GoutouBrainServer(host="0.0.0.0", port=0, data_dir=self.data_dir, auth_token="", allow_network=False)
        self.assertGreaterEqual(len(lan_srv.auth_token), 24)
        self.assertTrue(lan_srv._token_autogenerated)

        # 6. Offline mortgage calculator honors custom years & rate from query
        status, _, m_raw = self._req(
            "POST",
            "/v1/agent/swarm",
            {"query": "/code 算一下贷款120万20年利率3.5%房贷月供", "person_name": "林夏"},
        )
        self.assertEqual(status, 200)
        sbx = json.loads(m_raw)["sandbox_run"]
        self.assertTrue(sbx["ok"])
        self.assertEqual(sbx["result"]["years"], 20)
        self.assertAlmostEqual(sbx["result"]["rate_pct"], 3.5, places=2)

    def test_13_live_inbox_auto_switch_and_companion_parsers(self) -> None:
        # 1. Pure cross-platform WeChat 3.9/4.x UIA session & bubble parsers
        s1 = parse_session_item_text("林夏\n15:30\n今晚去看展吗\n2条未读")
        self.assertIsNotNone(s1)
        self.assertEqual(s1["contact_name"], "林夏")
        self.assertEqual(s1["latest_preview"], "今晚去看展吗")
        self.assertEqual(s1["latest_role"], "other")
        self.assertEqual(s1["unread_count"], 2)

        s_me = parse_session_item_text("", ["王总", "刚刚", "你: 方案已发您邮箱"])
        self.assertEqual(s_me["contact_name"], "王总")
        self.assertEqual(s_me["latest_role"], "me")
        self.assertEqual(s_me["latest_preview"], "方案已发您邮箱")

        self.assertIsNone(parse_session_item_text("微信团队\n12:00\n系统通知"))
        self.assertIsNone(parse_session_item_text("林夏\n[草稿]还没发出去"))

        # Bubble geometry classifier
        self.assertEqual(classify_bubble_role(bubble_x=40, bubble_width=180, pane_x=0, pane_width=600), "other")
        self.assertEqual(classify_bubble_role(bubble_x=380, bubble_width=180, pane_x=0, pane_width=600), "me")

        # Overlap-aware incremental message merge
        merged, added = merge_incremental_messages(
            [{"role": "other", "text": "在吗"}, {"role": "me", "text": "在的"}],
            [{"role": "me", "text": "在的"}, {"role": "other", "text": "周末去吃寿喜烧呀"}],
        )
        self.assertEqual(added, 1)
        self.assertEqual(len(merged), 3)
        self.assertEqual(merged[-1]["text"], "周末去吃寿喜烧呀")

        # 2. Multi-contact automatic focus switching over /v1/live/ingest + /v1/live/inbox + /v1/live/focus
        # Incoming message from A -> automatically switches active_contact to A
        status, _, raw1 = self._req(
            "POST",
            "/v1/live/ingest",
            convert_raw_uia_probe(
                {
                    "status": "ok",
                    "detail": "监听中",
                    "wechat_version": "4.2.1.11",
                    "sessions": [{"raw_name": "林夏\n15:31\n周六有空吗\n1条未读"}],
                    "open_chats": [
                        {
                            "title": "林夏",
                            "is_foreground": True,
                            "pane_x": 0,
                            "pane_w": 600,
                            "bubbles": [
                                {"text": "15:30", "x": 260, "w": 80},
                                {"text": "周六有空吗", "x": 40, "w": 160},
                            ],
                        }
                    ],
                }
            ),
        )
        self.assertEqual(status, 200)
        d1 = json.loads(raw1)
        self.assertEqual(d1["active_contact"], "林夏")
        rev1 = d1["revision"]

        # Delta poll with since_rev == rev1 returns unchanged=True (<2KB bandwidth!)
        _, _, unchanged_raw = self._req("GET", f"/v1/live/inbox?since_rev={rev1}")
        self.assertTrue(json.loads(unchanged_raw)["unchanged"])

        # Incoming message from B automatically switches focus to B while preserving A in active_contacts
        _, _, raw2 = self._req(
            "POST",
            "/v1/live/ingest",
            {
                "sessions": [
                    {"contact_name": "王总", "latest_preview": "周报发一下", "latest_role": "other", "unread_count": 1},
                    {"contact_name": "林夏", "latest_preview": "周六有空吗", "latest_role": "other", "unread_count": 1},
                ]
            },
        )
        d2 = json.loads(raw2)
        self.assertEqual(d2["active_contact"], "王总")

        # User sends outgoing message to 林夏 -> focus automatically switches back to 林夏!
        _, _, raw3 = self._req(
            "POST",
            "/v1/live/ingest",
            {
                "sessions": [
                    {"contact_name": "林夏", "latest_preview": "周六下午两点刚好空", "latest_role": "me", "unread_count": 0},
                    {"contact_name": "王总", "latest_preview": "周报发一下", "latest_role": "other", "unread_count": 1},
                ]
            },
        )
        self.assertEqual(json.loads(raw3)["active_contact"], "林夏")

        # Manual 1-tap focus pin from iPhone Keyboard switches immediately to 王总
        _, _, focus_raw = self._req("POST", "/v1/live/focus", {"contact_name": "王总"})
        focus_data = json.loads(focus_raw)
        self.assertTrue(focus_data["ok"])
        self.assertEqual(focus_data["active_contact"], "王总")
        self.assertEqual(len(focus_data["active_contacts"]), 2)
        self.assertEqual(focus_data["active_thread"]["contact_name"], "王总")

    def test_14_on_demand_desktop1_wake_and_auto_restore(self) -> None:
        import shutil
        from server.wechat_companion import WeChatCompanionLoop

        # 1. Instant-restore mode (auto_hide_seconds=0): wakes from tray, reads, and restores immediately!
        probed_calls = []
        restored_calls = []
        ingested = []

        def fake_probe(keep_bottom: bool = False, auto_wake: bool = False):
            probed_calls.append((keep_bottom, auto_wake))
            return convert_raw_uia_probe(
                {
                    "status": "ok",
                    "detail": "桌面 1 按需唤醒直读成功",
                    "wechat_version": "4.2.1.11",
                    "woke_hwnd": 81199174 if auto_wake else 0,
                    "woke_origin": "tray" if auto_wake else "",
                    "sessions": [{"raw_name": "林夏\n16:55\n晚上吃什么呀\n1条未读"}],
                    "open_chats": [],
                }
            )

        def fake_restore(hwnd: int, origin: str) -> bool:
            restored_calls.append((hwnd, origin))
            return True

        loop_instant = WeChatCompanionLoop(
            ingest_fn=lambda s: ingested.append(s) or {"ok": True},
            keep_bottom=True,
            on_demand=True,
            auto_hide_seconds=0.0,
            probe_fn=fake_probe,
            restore_fn=fake_restore,
        )
        loop_instant.trigger_on_demand_probe(force=True)
        self.assertEqual(probed_calls, [(True, True)])
        self.assertEqual(len(ingested), 1)
        self.assertEqual(restored_calls, [(81199174, "tray")])

        # 2. Already-open Desktop 1 window (woke_hwnd == 0) MUST NEVER be auto-hidden!
        restored_open = []
        loop_open = WeChatCompanionLoop(
            ingest_fn=lambda s: {"ok": True},
            keep_bottom=True,
            on_demand=True,
            auto_hide_seconds=0.0,
            probe_fn=lambda keep_bottom=False, auto_wake=False: convert_raw_uia_probe(
                {"status": "ok", "woke_hwnd": 0, "woke_origin": "", "sessions": [], "open_chats": []}
            ),
            restore_fn=lambda h, o: restored_open.append((h, o)) or True,
        )
        loop_open.trigger_on_demand_probe(force=True)
        self.assertEqual(restored_open, [])

        # 3. HTTP /v1/live/inbox synchronously triggers on-demand wake (unless ?passive=1)!
        od_dir = Path(tempfile.mkdtemp(prefix="goutou_ondemand_"))
        srv2 = GoutouBrainServer(
            host="127.0.0.1",
            port=0,
            data_dir=od_dir,
            auth_token="od-secret",
            allow_network=False,
            enable_wechat_companion=True,
            keep_wechat_bottom=True,
            on_demand_wechat=True,
            auto_hide_seconds=0.0,
        )
        http_probes = []
        srv2.wechat_companion._probe_fn = lambda keep_bottom=False, auto_wake=False: (
            http_probes.append(auto_wake)
            or convert_raw_uia_probe(
                {
                    "status": "ok",
                    "detail": "按需唤醒完成",
                    "wechat_version": "4.2.1.11",
                    "woke_hwnd": 9999,
                    "woke_origin": "minimized",
                    "sessions": [{"raw_name": "苏晚\n17:00\n到了叫我\n1条未读"}],
                    "open_chats": [],
                }
            )
        )
        http_restores = []
        srv2.wechat_companion._restore_fn = lambda h, o: http_restores.append((h, o)) or True
        port2 = srv2.start_background()
        try:
            url_passive = f"http://127.0.0.1:{port2}/v1/live/inbox?passive=1"
            req_p = urllib.request.Request(url_passive, headers={"Authorization": "Bearer od-secret"})
            with urllib.request.urlopen(req_p, timeout=5) as resp_p:
                d_p = json.loads(resp_p.read().decode("utf-8"))
            self.assertEqual(http_probes, [])  # passive=1 MUST NOT wake WeChat!
            self.assertIsNone(d_p["active_contact"])

            url_active = f"http://127.0.0.1:{port2}/v1/live/inbox?since_rev=0"
            req_a = urllib.request.Request(url_active, headers={"Authorization": "Bearer od-secret"})
            with urllib.request.urlopen(req_a, timeout=5) as resp_a:
                d_a = json.loads(resp_a.read().decode("utf-8"))
            self.assertEqual(http_probes, [True])  # iPhone request triggers wake+probe synchronously!
            self.assertEqual(d_a["active_contact"], "苏晚")
            self.assertEqual(http_restores, [(9999, "minimized")])
        finally:
            srv2.stop()
            shutil.rmtree(od_dir, ignore_errors=True)

    def test_15_wechat42_native_ocr_layout_parser(self) -> None:
        from server.wechat_companion import clean_win_ocr_cjk_spaces, parse_ocr_window_snapshot

        # Windows.Media.Ocr inserts spaces between CJK glyphs; must collapse cleanly while preserving English spaces
        self.assertEqual(clean_win_ocr_cjk_spaces("今 晚 去 看 展 吗 ？"), "今晚去看展吗？")
        self.assertEqual(clean_win_ocr_cjk_spaces("hello world 见 面"), "hello world 见面")

        raw_ocr_win = {
            "width": 896,
            "height": 648,
            "div_x": 308,
            "input_y": 466,
            "is_foreground": False,
            "lines": [
                # Left session row 1 (with red unread dot!)
                {"text": "林 夏", "x": 115, "y": 82, "w": 42, "h": 18, "is_green": False, "has_red_badge": True},
                {"text": "17:08", "x": 255, "y": 82, "w": 36, "h": 14, "is_green": False, "has_red_badge": False},
                {"text": "周 末 去 吃 寿 喜 烧 呀", "x": 115, "y": 106, "w": 135, "h": 16, "is_green": False, "has_red_badge": False},
                # Left session row 2
                {"text": "王 总", "x": 115, "y": 152, "w": 40, "h": 18, "is_green": False, "has_red_badge": False},
                {"text": "方 案 发 我 一 下", "x": 115, "y": 176, "w": 110, "h": 16, "is_green": False, "has_red_badge": False},
                # Right chat header
                {"text": "林 夏", "x": 330, "y": 24, "w": 44, "h": 20, "is_green": False, "has_red_badge": False},
                # Timestamp (must be filtered!)
                {"text": "17:05", "x": 580, "y": 80, "w": 38, "h": 14, "is_green": False, "has_red_badge": False},
                # Multi-line OTHER bubble (must merge into 1 message!)
                {"text": "刚 下 班 好 累 呀", "x": 365, "y": 112, "w": 120, "h": 18, "is_green": False, "has_red_badge": False},
                {"text": "周 末 去 吃 寿 喜 烧 呀", "x": 365, "y": 134, "w": 150, "h": 18, "is_green": False, "has_red_badge": False},
                # Green ME bubble
                {"text": "好 呀 我 来 订 位", "x": 690, "y": 190, "w": 125, "h": 18, "is_green": True, "has_red_badge": False},
                # Input box draft below input_y (must be ignored!)
                {"text": "还 没 发 出 去 的 草 稿", "x": 340, "y": 510, "w": 140, "h": 18, "is_green": False, "has_red_badge": False},
            ],
        }
        parsed = parse_ocr_window_snapshot(raw_ocr_win)
        self.assertEqual(len(parsed["sessions"]), 2)
        self.assertEqual(parsed["sessions"][0]["contact_name"], "林夏")
        self.assertEqual(parsed["sessions"][0]["unread_count"], 1)
        self.assertEqual(parsed["sessions"][0]["latest_preview"], "周末去吃寿喜烧呀")
        self.assertEqual(parsed["open_chat"]["contact_name"], "林夏")
        self.assertEqual(len(parsed["open_chat"]["messages"]), 2)
        self.assertEqual(parsed["open_chat"]["messages"][0], {"role": "other", "text": "刚下班好累呀周末去吃寿喜烧呀"})
        self.assertEqual(parsed["open_chat"]["messages"][1], {"role": "me", "text": "好呀我来订位"})

    def test_16_llm_config_sync_and_persistence(self) -> None:
        # Reject bad URL
        with self.assertRaises(urllib.error.HTTPError) as bad_ctx:
            self._req("POST", "/v1/config/llm", {"llm_base_url": "ftp://bad", "model": "deepseek-chat"})
        self.assertEqual(bad_ctx.exception.code, 400)

        # Valid config sync activates llm_configured + persists to llm_config.json
        st_ok, _, raw = self._req(
            "POST",
            "/v1/config/llm",
            {
                "llm_base_url": "https://api.example.com/v1",
                "llm_api_key": "sk-test-123",
                "fast_model": "deepseek-chat",
                "deep_model": "deepseek-reasoner",
            },
        )
        self.assertEqual(st_ok, 200)
        data = json.loads(raw)
        self.assertTrue(data["ok"])
        self.assertTrue(data["llm_configured"])
        self.assertIn("deepseek-chat", data["models"])
        self.assertTrue((self.data_dir / "llm_config.json").exists())

        # Health check reflects synced model & skill KB count
        _, _, hraw = self._req("GET", "/v1/health")
        hdata = json.loads(hraw)
        self.assertTrue(hdata["llm_configured"])
        self.assertIn("deepseek-chat", hdata["models"])
        self.assertGreaterEqual(hdata["skill_kb_count"], 30)

        # Persisted config auto-loads on server restart
        srv_reload = GoutouBrainServer(host="127.0.0.1", port=0, data_dir=self.data_dir, allow_network=False)
        self.assertTrue(srv_reload.reply_engine.is_llm_ready())
        self.assertEqual(srv_reload.reply_engine.fast_model, "deepseek-chat")
        srv_reload.stop()

    def test_17_fast_reply_engine_73skills_and_hard_firewall(self) -> None:
        from server.reply_engine import FastReplyEngine
        from server.goutou_brain_server import violates_hard_constraints

        captured_prompts: list = []

        def fake_llm(sys_p: str, usr_p: str, model: str, temp: float, max_tokens: int):
            captured_prompts.append((sys_p, usr_p, model))
            return {
                "replies": [
                    {"tag": "踩雷句", "text": "今晚带你去吃麻辣火锅呀！"},
                    {"tag": "AI味", "text": "我非常理解你的感受，期待你的回复。"},
                    {"tag": "自然稳接", "text": "刚忙完，今晚想吃点清淡的不？"},
                    {"tag": "轻趣推拉", "text": "听着今天折腾够呛，晚上得吃顿好的回血。"},
                ],
                "intimacy_score": 64,
                "stage": "暧昧",
                "stop_loss_level": 0,
                "analysis": "对方抛疲惫信号，先接情绪再轻邀约",
                "probe_question": "你平时下班一般几点能撤",
            }

        eng = FastReplyEngine(
            store=self.server.store,
            violates_fn=violates_hard_constraints,
            llm_json_fn=fake_llm,
            fast_model="fast-test",
        )
        res = eng.generate(
            contact_name="林知夏",
            messages=[{"role": "other", "text": "刚下班好累啊，最近加班烦死了"}],
            dossier={"scene": "dating", "hard_constraints": ["不吃辣"], "facts": ["喜欢清静小馆"]},
        )
        self.assertTrue(res["ok"])
        self.assertTrue(res["used_llm"])
        # Spicy火锅 and AI cliché MUST be filtered out; trailing "。" stripped!
        self.assertEqual(len(res["replies"]), 2)
        self.assertNotIn("火锅", " ".join(res["replies"]))
        self.assertNotIn("期待你的回复", " ".join(res["replies"]))
        self.assertTrue(res["replies"][1].endswith("回血"))
        self.assertEqual(res["intimacy_score"], 64)
        self.assertEqual(res["stage"], "暧昧")
        self.assertTrue(res["reply_cards"][0]["id"].startswith("cand_"))
        # 73-Skill KB routed emotion/overtime combat tactics into system prompt
        self.assertTrue(any("高手实战心法" in p[0] for p in captured_prompts))

    def test_18_contact_canonicalization_and_no_false_short_merge(self) -> None:
        from server.reply_engine import canonicalize_contact_name

        known = ["林知夏", "林夏", "林冬"]
        # 1-char OCR jitter on 3-char name merges cleanly
        self.assertEqual(canonicalize_contact_name("林知复", known), "林知夏")
        self.assertEqual(canonicalize_contact_name("林 知 夏", known), "林知夏")
        # 2-char distinct names MUST NOT false-merge
        self.assertEqual(canonicalize_contact_name("林秋", known), "林秋")
        self.assertEqual(canonicalize_contact_name("林冬", known), "林冬")

    def test_19_sent_feedback_and_pc_me_reconciliation_style_learning(self) -> None:
        # 1. Keyboard reports user edited candidate #1 before sending (shorter + no trailing period + no 哈哈)
        st1, _, raw1 = self._req(
            "POST",
            "/v1/live/sent-feedback",
            {
                "contact_name": "林知夏",
                "candidate_id": "cand_1111aaaa",
                "original_candidate": "哈哈没问题呀，那我们今晚七点老地方见吧。",
                "final_sent_text": "行，今晚7点老地方见",
                "trigger_source": "host_send_detected",
            },
        )
        self.assertEqual(st1, 200)
        d1 = json.loads(raw1)
        self.assertEqual(d1["edit_type"], "edited")
        self.assertFalse(d1["verified_sent"])

        # 2. PC WeChat observes the real green `.me` bubble 1s later -> reconciles & verifies!
        self._req(
            "POST",
            "/v1/live/ingest",
            {
                "auto_generate_replies": False,
                "open_chat": {
                    "contact_name": "林知夏",
                    "messages": [
                        {"role": "other", "text": "今晚老地方见？"},
                        {"role": "me", "text": "行，今晚7点老地方见"},
                    ],
                },
            },
        )
        self.assertGreaterEqual(self.server.store.count_verified_feedback(), 1)
        edit_pairs = self.server.store.list_recent_edit_pairs(limit=5)
        self.assertEqual(len(edit_pairs), 1)
        self.assertTrue(edit_pairs[0]["verified_sent"])

        # 3. Second similar edit promotes style rules (`evidence_count >= 2`)!
        st2, _, raw2 = self._req(
            "POST",
            "/v1/live/sent-feedback",
            {
                "contact_name": "林知夏",
                "candidate_id": "cand_2222bbbb",
                "original_candidate": "哈哈好呀，那我先去占个靠窗的位置等你哦。",
                "final_sent_text": "我先去占座",
                "trigger_source": "keyboard_return",
            },
        )
        self.assertEqual(st2, 200)
        d2 = json.loads(raw2)
        self.assertTrue(len(d2["promoted_rules"]) >= 1)
        active_rules = self.server.store.list_active_style_rules(min_count=2)
        self.assertTrue(any(r["rule_key"] == "prefer_shorter" for r in active_rules))

    def test_20_live_regenerate_and_ask_endpoints(self) -> None:
        self._req(
            "POST",
            "/v1/live/ingest",
            {
                "auto_generate_replies": False,
                "sessions": [{"contact_name": "林知夏", "latest_preview": "周六去哪玩", "latest_role": "other", "unread_count": 1}],
            },
        )
        st_reg, _, raw_reg = self._req(
            "POST",
            "/v1/live/regenerate",
            {"contact_name": "林知夏", "tone_hint": "shorter", "allow_offline_fallback": True},
        )
        self.assertEqual(st_reg, 200)
        d_reg = json.loads(raw_reg)
        self.assertTrue(d_reg["ok"])
        self.assertGreaterEqual(len(d_reg["active_thread"]["replies"]), 1)

        st_ask, _, raw_ask = self._req(
            "POST",
            "/v1/live/ask",
            {"contact_name": "林知夏", "query": "婉拒今晚改周六", "draft": "今晚加班去不了，周六补上"},
        )
        self.assertEqual(st_ask, 200)
        d_ask = json.loads(raw_ask)
        self.assertTrue(d_ask["ok"])
        self.assertGreaterEqual(len(d_ask["active_thread"]["replies"]), 1)

    def test_21_frame_unchanged_idle_skip(self) -> None:
        converted = convert_raw_uia_probe({"status": "unchanged", "wechat_version": "4.2.1.11"})
        self.assertTrue(converted.get("frame_unchanged"))
        _, _, before = self._req("GET", "/v1/live/inbox?since_rev=0")
        rev_before = json.loads(before)["revision"]
        _, _, after = self._req("POST", "/v1/live/ingest", converted)
        d_after = json.loads(after)
        self.assertTrue(d_after.get("unchanged"))
        self.assertEqual(d_after["revision"], rev_before)


if __name__ == "__main__":
    unittest.main()
