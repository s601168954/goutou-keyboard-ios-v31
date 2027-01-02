"""Unit & integration tests for Goutou Sovereign Brain Server v5.0.8 (zero external deps)."""

from __future__ import annotations

import json
import os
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
            enable_lab=True,
        )
        self.port = self.server.start_background()
        self.base = f"http://127.0.0.1:{self.port}"

    def tearDown(self) -> None:
        self.server.stop()
        self._tmp.cleanup()

    def _use_fake_debate_llm(self, line_a: str, line_b: str):
        """Route the debate orchestrator through a deterministic fake model (never a hardcoded fallback)."""
        from unittest import mock

        import server.goutou_brain_server as gbs

        def fake(base, key, model, sys_p, usr_p, **_kw):
            return {"thesis": "测试策略", "line": line_b if "共情" in sys_p else line_a}

        self.server.orchestrator.llm_base_url = "http://fake.local/v1"
        patcher = mock.patch.object(gbs, "_call_openai_json", side_effect=fake)
        patcher.start()
        self.addCleanup(patcher.stop)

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
        self.assertEqual(data["version"], "5.0.28")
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
        # 提到雷区是为了推掉：不算踩雷
        for text, rule in (("火锅我吃不了 换一家", "不吃辣"), ("奶茶喝不了", "乳糖不耐受"), ("花生我过敏", "对花生过敏"), ("酒吧就算了", "不喝酒"), ("别点生蚝", "海鲜过敏")):
            self.assertIsNone(violates_hard_constraints(text, [rule]), text)
        for text, rule in (("火锅走起", "不吃辣"), ("奶茶 走", "乳糖不耐受"), ("生蚝安排上", "海鲜过敏"), ("酒吧见", "不喝酒")):
            self.assertEqual(violates_hard_constraints(text, [rule]), rule, text)

        # One safe line + one line that trips a hard constraint: the firewall must drop only the latter
        self._use_fake_debate_llm("那就换一家不用排队的，你想吃清淡点的吗", "那去吃麻辣火锅吧")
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
        self.assertEqual([c["text"] for c in res["reply_cards"]], ["那就换一家不用排队的，你想吃清淡点的吗"])
        self.assertEqual(res["filtered_unsafe_count"], 1)
        self.assertGreaterEqual(len(res["mcp_evidence"]), 2)
        for card in res["reply_cards"]:
            self.assertIsNone(violates_hard_constraints(card["text"], ["不吃辣", "乳糖不耐受"]))

    def test_05_sse_streaming_endpoint(self) -> None:
        self._use_fake_debate_llm("新需求我先估下工期再跟您说", "明白这个急，我先看看影响多大")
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
        self.assertIn("新需求我先估下工期再跟您说", raw)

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
        # v5.0.20 (1.5): auto-focus only switches on new messages from followed contacts (dossier or user_focused)
        self._req(
            "POST",
            "/v1/sync/push",
            {
                "dossiers": [
                    {"person_id": "p-t13-a", "name": "林夏", "scene": "dating", "facts": [], "hard_constraints": []},
                    {"person_id": "p-t13-b", "name": "王总", "scene": "workplace", "facts": [], "hard_constraints": []},
                ]
            },
        )
        # Incoming message from followed contact A -> automatically switches active_contact to A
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
                # Left session row 2 (v5.0.20 1.1: >=2 left sessions with time labels required for chat view gate)
                {"text": "王 总", "x": 115, "y": 152, "w": 40, "h": 18, "is_green": False, "has_red_badge": False},
                {"text": "16:40", "x": 255, "y": 152, "w": 36, "h": 14, "is_green": False, "has_red_badge": False},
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
        self.assertEqual(parsed["open_chat"]["messages"][0], {"role": "other", "text": "刚下班好累呀周末去吃寿喜烧呀", "time_label": "17:05"})
        self.assertEqual(parsed["open_chat"]["messages"][1], {"role": "me", "text": "好呀我来订位", "time_label": "17:05"})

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
        self.assertTrue(any("这种情况的思路" in p[0] for p in captured_prompts))

    def test_18_contact_canonicalization_and_no_false_short_merge(self) -> None:
        from server.reply_engine import canonicalize_contact_name

        known = ["林知夏", "林夏", "林冬"]
        # 1-char OCR jitter on 3-char name merges cleanly
        self.assertEqual(canonicalize_contact_name("林知复", known), "林知夏")
        self.assertEqual(canonicalize_contact_name("林 知 夏", known), "林知夏")
        # 2-char distinct names MUST NOT false-merge
        self.assertEqual(canonicalize_contact_name("林秋", known), "林秋")
        self.assertEqual(canonicalize_contact_name("林冬", known), "林冬")
        # 只差一个字的两个真名：绝不能当成识字误差合并
        self.assertEqual(canonicalize_contact_name("李小红", ["李小明", "林知夏"]), "李小红")
        self.assertEqual(canonicalize_contact_name("计算机学院2班通知", ["计算机学院1班通知"]), "计算机学院2班通知")
        self.assertEqual(canonicalize_contact_name("计算机学院一班通知", ["计算机学院二班通知"]), "计算机学院一班通知")
        # 长名字抖一个标点：还是同一个；但两个同时出现在屏幕上就一定是两个
        long_a, long_b = "周末一起爬山·小分队", "周末一起爬山.小分队"
        self.assertEqual(canonicalize_contact_name(long_b, [long_a]), long_a)
        self.assertEqual(canonicalize_contact_name(long_b, [long_a], on_screen=[long_a, long_b]), long_b)
        self.assertEqual(canonicalize_contact_name("林知复", known, {"林知复": "林知夏"}, on_screen=["林知复", "林知夏"]), "林知复")
        live = self.server.live_inbox
        live.ingest_snapshot({"auto_generate_replies": False, "sessions": [
            {"contact_name": n, "latest_preview": t, "latest_role": "other", "unread_count": 1}
            for n, t in (("李小明", "报表呢"), ("李小红", "晚上见"), ("林知夏", "在吗"), ("林知复", "你好"))
        ]})
        self.assertEqual(set(live._threads), {"李小明", "李小红", "林知夏", "林知复"})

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
        self.server.reply_engine.configure_llm(
            lambda s, u, m, t, mt: {
                "replies": [
                    {"tag": "问想法", "text": "你有没有特别想去的地方"},
                    {"tag": "看天气", "text": "先看看周六天气咱再定"},
                    {"tag": "留余地", "text": "我都行，主要看你想动还是想歇"},
                ],
                "analysis": "对方在等提议",
            },
            fast_model="fast-test",
        )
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

    def test_22_v5020_repro_abcd_inbox_invariants(self) -> None:
        import time as _time
        from server.goutou_brain_server import BrainStore
        from server.live_inbox import LiveInboxManager
        from server.reply_engine import FeedbackReconciler

        msgs_w = [
            {"role": "me", "text": "昨天那家店怎么样"},
            {"role": "other", "text": "还不错就是有点远"},
            {"role": "me", "text": "那下次换个近点的地方吧"},
            {"role": "other", "text": "好呀你定时间我这周末两天都有空的"},
        ]

        def mk_mgr(reply_gen=None):
            d = Path(tempfile.mkdtemp(prefix="goutou_repro_"))
            st = BrainStore(d)
            mgr = LiveInboxManager(st, reply_generator=reply_gen, feedback_reconciler=FeedbackReconciler(st))
            return d, st, mgr

        import shutil

        # Repro A: 4 messages + truncated left preview fed 5 frames -> stays 4 msgs, 4 DB rows, revision stops rising
        d_a, st_a, m_a = mk_mgr()
        try:
            snap_a = {
                "open_chat": {"contact_name": "林夏夏", "messages": list(msgs_w), "is_foreground": True},
                "sessions": [
                    {
                        "contact_name": "林夏夏",
                        "latest_preview": "好呀你定时间我这周末两..",
                        "latest_role": "other",
                        "unread_count": 0,
                    }
                ],
            }
            revs = []
            for _ in range(5):
                r = m_a.ingest_snapshot(snap_a)
                revs.append(r["revision"])
            self.assertEqual(len(m_a._threads["林夏夏"]["messages"]), 4)
            self.assertEqual(len(st_a.list_recent_messages("林夏夏", limit=99)), 4)
            self.assertEqual(revs[0], revs[-1])
        finally:
            shutil.rmtree(d_a, ignore_errors=True)

        # Repro B: 1-char OCR jitter across 4 frames -> stays 4 msgs, 0 sent_feedback
        d_b, st_b, m_b = mk_mgr()
        try:
            for variant in [
                "还不错就是有点远",
                "还不错就是有点远 ",
                "还不错,就是有点远",
                "还不错就是有点運",
            ]:
                w_var = [dict(x) for x in msgs_w]
                w_var[1]["text"] = variant
                m_b.ingest_snapshot({"open_chat": {"contact_name": "林夏夏", "messages": w_var}})
            self.assertEqual(len(m_b._threads["林夏夏"]["messages"]), 4)
            self.assertEqual(len(st_b.list_recent_messages("林夏夏", limit=99)), 4)
            self.assertEqual(len(st_b.list_recent_feedback("林夏夏", limit=99)), 0)
            self.assertEqual(st_b.count_verified_feedback(), 0)
        finally:
            shutil.rmtree(d_b, ignore_errors=True)

        # Repro C: manually pinned contact must NOT be stolen by group or another contact message
        d_c, st_c, m_c = mk_mgr()
        try:
            st_c.upsert_dossier({"person_id": "p-c1", "name": "林夏夏", "scene": "dating", "facts": [], "hard_constraints": []})
            st_c.upsert_dossier({"person_id": "p-c2", "name": "陈知遥", "scene": "dating", "facts": [], "hard_constraints": []})
            m_c.ingest_snapshot(
                {"sessions": [{"contact_name": "林夏夏", "latest_preview": "在吗", "latest_role": "other", "unread_count": 1}]}
            )
            m_c.set_focus("林夏夏")
            m_c.ingest_snapshot(
                {"sessions": [{"contact_name": "游戏开黑群", "latest_preview": "张三:来不来", "latest_role": "other", "unread_count": 5}]}
            )
            self.assertEqual(m_c._active_contact, "林夏夏")
            self.assertEqual(m_c._threads["游戏开黑群"]["unread_count"], 5)
            # Even another followed person coming in during lock only increments unread, does not switch focus
            m_c.ingest_snapshot(
                {"sessions": [{"contact_name": "陈知遥", "latest_preview": "晚上吃饭吗", "latest_role": "other", "unread_count": 2}]}
            )
            self.assertEqual(m_c._active_contact, "林夏夏")
            self.assertEqual(m_c._threads["陈知遥"]["unread_count"], 2)
        finally:
            shutil.rmtree(d_c, ignore_errors=True)

        # Repro D: stale candidate fingerprint returns empty replies + reply_state states + discard & reschedule
        d_d, st_d, m_d = mk_mgr()
        try:
            m_d.ingest_snapshot({"open_chat": {"contact_name": "林夏夏", "messages": list(msgs_w)}})
            m_d._apply_generation_result("林夏夏", "oldfp", {"reply_cards": [{"id": "1", "text": "周六下午三点行不"}]}, None)
            m_d.ingest_snapshot(
                {"open_chat": {"contact_name": "林夏夏", "messages": list(msgs_w) + [{"role": "other", "text": "算了我周末要加班"}]}}
            )
            inbox_d = m_d.get_inbox()
            self.assertEqual(inbox_d["active_thread"]["replies"], [])
            self.assertEqual(inbox_d["active_thread"]["reply_state"], "no_llm")

            # Last message from me -> not_needed
            m_d.ingest_snapshot(
                {
                    "open_chat": {
                        "contact_name": "林夏夏",
                        "messages": list(msgs_w)
                        + [{"role": "other", "text": "算了我周末要加班"}, {"role": "me", "text": "辛苦啦下周再约"}],
                    }
                }
            )
            self.assertEqual(m_d.get_inbox()["active_thread"]["reply_state"], "not_needed")
        finally:
            shutil.rmtree(d_d, ignore_errors=True)

        # Verify error state + discard-and-reschedule when message changes mid-generation
        calls = []

        def flaky_gen(req):
            calls.append(list(req["messages"]))
            if len(calls) == 1:
                # Simulate a new message arriving while LLM call #1 is in flight
                m_e.ingest_snapshot(
                    {
                        "auto_generate_replies": False,
                        "open_chat": {
                            "contact_name": "林夏夏",
                            "messages": list(msgs_w) + [{"role": "other", "text": "算了我周末要加班"}],
                        },
                    }
                )
                return {"ok": True, "reply_cards": [{"id": "stale", "text": "周六下午三点行不"}]}
            return {"ok": True, "reply_cards": [{"id": "fresh", "text": "辛苦啦，那你先忙完这阵"}]}

        d_e, st_e, m_e = mk_mgr(reply_gen=flaky_gen)
        try:
            st_e.upsert_dossier({"person_id": "p-e1", "name": "林夏夏", "scene": "dating", "facts": [], "hard_constraints": []})
            m_e.ingest_snapshot(
                {"sync_generate_replies": True, "open_chat": {"contact_name": "林夏夏", "messages": list(msgs_w)}}
            )
            deadline = _time.time() + 3.0
            while len(calls) < 2 and _time.time() < deadline:
                _time.sleep(0.05)
            inbox_e = m_e.get_inbox()
            self.assertEqual(len(calls), 2)
            self.assertEqual(inbox_e["active_thread"]["replies"], ["辛苦啦，那你先忙完这阵"])
            self.assertEqual(inbox_e["active_thread"]["reply_state"], "ready")
        finally:
            shutil.rmtree(d_e, ignore_errors=True)

        # Verify error reply_state with brief reason
        def err_gen(req):
            return {"ok": False, "reason": "llm_call_failed", "error": "模型请求超时", "reply_cards": []}

        d_f, st_f, m_f = mk_mgr(reply_gen=err_gen)
        try:
            st_f.upsert_dossier({"person_id": "p-f1", "name": "林夏夏", "scene": "dating", "facts": [], "hard_constraints": []})
            m_f.ingest_snapshot(
                {"sync_generate_replies": True, "open_chat": {"contact_name": "林夏夏", "messages": list(msgs_w)}}
            )
            inbox_f = m_f.get_inbox()
            self.assertEqual(inbox_f["active_thread"]["reply_state"], "error")
            self.assertTrue(bool(inbox_f["active_thread"].get("reply_error")))
        finally:
            shutil.rmtree(d_f, ignore_errors=True)

    def test_23_v5020_merge_scrollback_and_consecutive_duplicates(self) -> None:
        # 1. Scrollback landing in middle of history MUST NOT append
        history = [
            {"role": "other", "text": "第一句"},
            {"role": "me", "text": "第二句"},
            {"role": "other", "text": "第三句"},
            {"role": "me", "text": "第四句"},
            {"role": "other", "text": "第五句"},
        ]
        merged_mid, added_mid = merge_incremental_messages(
            history,
            [
                {"role": "me", "text": "第二句"},
                {"role": "other", "text": "第三句"},
                {"role": "me", "text": "第四句"},
            ],
        )
        self.assertEqual(added_mid, 0)
        self.assertEqual(len(merged_mid), 5)

        # Scrollback showing earlier history + overlapping middle MUST NOT append at tail
        merged_earlier, added_earlier = merge_incremental_messages(
            history,
            [
                {"role": "other", "text": "更早的第零句"},
                {"role": "other", "text": "第一句"},
                {"role": "me", "text": "第二句"},
                {"role": "other", "text": "第三句"},
            ],
        )
        self.assertEqual(added_earlier, 0)
        self.assertEqual(len(merged_earlier), 5)

        # 2. Genuine consecutive duplicate messages ("哈哈", "哈哈") MUST preserve both
        m1, a1 = merge_incremental_messages([], [{"role": "other", "text": "哈哈"}])
        self.assertEqual((len(m1), a1), (1, 1))
        m2, a2 = merge_incremental_messages(m1, [{"role": "other", "text": "哈哈"}, {"role": "other", "text": "哈哈"}])
        self.assertEqual((len(m2), a2), (2, 1))
        # Feeding the exact same 2-"哈哈" screen again must NOT become 3
        m3, a3 = merge_incremental_messages(m2, [{"role": "other", "text": "哈哈"}, {"role": "other", "text": "哈哈"}])
        self.assertEqual((len(m3), a3), (2, 0))

        # 3. Fuzzy alignment (>=0.85) keeps the longer / more complete text
        m_long, a_long = merge_incremental_messages(
            [{"role": "other", "text": "今天天气还不错"}],
            [{"role": "other", "text": "今天天气还不错呀"}],
        )
        self.assertEqual(a_long, 0)
        self.assertEqual(m_long[0]["text"], "今天天气还不错呀")

    def test_24_v5020_contact_kind_truncation_and_auto_gen_gate(self) -> None:
        import shutil
        from server.goutou_brain_server import BrainStore
        from server.live_inbox import LiveInboxManager, normalize_contact_name
        from server.reply_engine import canonicalize_contact_name
        from server.wechat_companion import classify_contact_kind

        # 1. Kind classification BEFORE stripping (count)
        self.assertEqual(classify_contact_kind("周末出游(8)", "周六出发"), "group")
        self.assertEqual(classify_contact_kind("项目沟通群（12）", ""), "group")
        self.assertEqual(classify_contact_kind("开发小分队", "张三:晚上发版"), "group")
        self.assertEqual(classify_contact_kind("服务通知", "支付成功"), "service")
        self.assertEqual(classify_contact_kind("星辰官方客服", "您好"), "service")
        self.assertEqual(classify_contact_kind("https://example.com/a", "ok"), "unknown")
        self.assertEqual(classify_contact_kind("林夏夏", "今晚吃啥"), "person")

        # 2. Trailing ellipsis and timestamps stripped; truncated name merges uniquely, NOT when ambiguous
        self.assertEqual(normalize_contact_name("陈知遥…… 15:30"), "陈知遥")
        self.assertEqual(normalize_contact_name("陈知遥...昨天"), "陈知遥")
        self.assertEqual(canonicalize_contact_name("陈知遥…", ["陈知遥同学", "林夏夏"]), "陈知遥同学")
        # Ambiguous prefix -> MUST NOT merge
        self.assertEqual(canonicalize_contact_name("陈知遥…", ["陈知遥同学", "陈知遥学姐"]), "陈知遥")

        # 3. Auto-generation gate: ONLY person AND (has dossier OR user_focused persisted)
        gen_contacts = []

        def spy_gen(req):
            gen_contacts.append(req["person_name"])
            return {"ok": True, "reply_cards": [{"id": "c1", "text": "好呀晚上见"}]}

        d = Path(tempfile.mkdtemp(prefix="goutou_gate_"))
        try:
            st = BrainStore(d)
            st.upsert_dossier({"person_id": "p1", "name": "林夏夏", "scene": "dating", "facts": [], "hard_constraints": []})
            mgr = LiveInboxManager(st, reply_generator=spy_gen)
            mgr.ingest_snapshot(
                {
                    "sync_generate_replies": True,
                    "sessions": [
                        {"contact_name": "游戏开黑群(5)", "latest_preview": "张三:来打一把", "latest_role": "other", "unread_count": 1},
                        {"contact_name": "星辰官方客服", "latest_preview": "您的订单已发货", "latest_role": "other", "unread_count": 1},
                        {"contact_name": "路人甲", "latest_preview": "你好请问在吗", "latest_role": "other", "unread_count": 1},
                        {"contact_name": "林夏夏", "latest_preview": "今晚看展吗", "latest_role": "other", "unread_count": 1},
                    ],
                }
            )
            self.assertEqual(gen_contacts, ["林夏夏"])
            self.assertEqual(mgr._threads["游戏开黑群"]["kind"], "group")
            self.assertEqual(mgr._threads["星辰官方客服"]["kind"], "service")
            self.assertEqual(mgr._threads["路人甲"]["kind"], "person")
            self.assertEqual(mgr._threads["林夏夏"]["kind"], "person")

            # Manual set_focus on un-dossiered person enables generation AND persists user_focused across restart
            mgr.set_focus("路人甲", wait_for_replies=True)
            self.assertIn("路人甲", gen_contacts)

            # Manual set_focus on group also allows explicit generation, but group still won't auto-gen on later background msgs
            gen_contacts.clear()
            mgr.set_focus("游戏开黑群", wait_for_replies=True)
            self.assertEqual(gen_contacts, ["游戏开黑群"])

            # Restart LiveInboxManager -> 路人甲 remains persisted as user_focused and auto-generates on new message
            gen_contacts.clear()
            mgr2 = LiveInboxManager(st, reply_generator=spy_gen)
            mgr2.ingest_snapshot(
                {
                    "sync_generate_replies": True,
                    "sessions": [
                        {"contact_name": "路人甲", "latest_preview": "周六方便吗", "latest_role": "other", "unread_count": 2},
                        {"contact_name": "游戏开黑群(5)", "latest_preview": "李四:开冲", "latest_role": "other", "unread_count": 2},
                    ],
                }
            )
            self.assertEqual(gen_contacts, ["路人甲"])
        finally:
            shutil.rmtree(d, ignore_errors=True)

    def test_25_v5020_verified_sent_count_and_30day_retention(self) -> None:
        import datetime as _dt
        import shutil
        from server.goutou_brain_server import BrainStore
        from server.reply_engine import FeedbackReconciler

        d = Path(tempfile.mkdtemp(prefix="goutou_ret_"))
        try:
            st = BrainStore(d)
            rec = FeedbackReconciler(st)
            # PC observed manual `.me` message with NO keyboard adoption MUST NOT write sent_feedback
            res = rec.reconcile_pc_me_message("林夏夏", "我自己手打的消息")
            self.assertFalse(res["matched"])
            self.assertEqual(len(st.list_recent_feedback("林夏夏", limit=10)), 0)
            self.assertEqual(st.count_verified_feedback(), 0)

            # Manual sent_feedback row even if verified_sent=1 must NOT inflate verified_sent_count
            st.insert_sent_feedback("林夏夏", "", "", "纯手打", "manual", "keyboard", verified_sent=True)
            self.assertEqual(st.count_verified_feedback(), 0)

            # Adopted candidate verified by PC `.me` DOES count
            rec.record_keyboard_feedback(
                contact_name="林夏夏",
                final_sent_text="晚上七点见",
                candidate_id="cand_abc",
                original_candidate="晚上七点老地方见呀",
            )
            res2 = rec.reconcile_pc_me_message("林夏夏", "晚上七点见")
            self.assertTrue(res2["matched"])
            self.assertEqual(st.count_verified_feedback(), 1)

            # 30-day retention cleanup removes old rows and keeps recent rows
            old_ts = (_dt.datetime.now(_dt.timezone.utc) - _dt.timedelta(days=35)).isoformat()
            fresh_ts = _dt.datetime.now(_dt.timezone.utc).isoformat()
            with st._connect() as conn:
                conn.execute(
                    "INSERT INTO chat_messages (contact_name, role, text, text_hash, source, created_at) VALUES (?, ?, ?, ?, ?, ?)",
                    ("林夏夏", "other", "35天前的旧消息", "other:35天前的旧消息", "pc_window", old_ts),
                )
                conn.execute(
                    "INSERT INTO chat_messages (contact_name, role, text, text_hash, source, created_at) VALUES (?, ?, ?, ?, ?, ?)",
                    ("林夏夏", "other", "今天的新消息", "other:今天的新消息", "pc_window", fresh_ts),
                )
            purged = st.purge_old_chat_messages(retention_days=30)
            self.assertEqual(purged, 1)
            remain = st.list_recent_messages("林夏夏", limit=20)
            self.assertEqual([m["text"] for m in remain], ["今天的新消息"])
        finally:
            shutil.rmtree(d, ignore_errors=True)

    def test_26_v5020_window_filter_and_non_chat_layout_gate(self) -> None:
        import base64
        import io
        import os
        import subprocess
        from server.wechat_companion import (
            _PS_UIA_WORKER_SCRIPT,
            parse_ocr_window_snapshot,
            run_rapidocr_on_raw_window,
        )

        # 1. OCR layout gate rejects non-chat windows (missing >=2 timed left session rows)
        code_ide_ocr = {
            "width": 1200,
            "height": 800,
            "div_x": 360,
            "input_y": 600,
            "is_foreground": True,
            "lines": [
                {"text": "EXPLORER", "x": 80, "y": 90, "w": 90, "h": 16, "is_green": False, "has_red_badge": False},
                {"text": "server", "x": 90, "y": 120, "w": 60, "h": 16, "is_green": False, "has_red_badge": False},
                {"text": "live_inbox.py", "x": 100, "y": 150, "w": 110, "h": 16, "is_green": False, "has_red_badge": False},
                {"text": "def ingest_snapshot(self, payload):", "x": 420, "y": 140, "w": 300, "h": 18, "is_green": False, "has_red_badge": False},
                {"text": "return snapshot_summary", "x": 440, "y": 180, "w": 220, "h": 18, "is_green": False, "has_red_badge": False},
            ],
        }
        parsed_code = parse_ocr_window_snapshot(code_ide_ocr)
        self.assertFalse(parsed_code.get("valid_chat_view", True))
        self.assertEqual(parsed_code.get("sessions"), [])
        self.assertIsNone(parsed_code.get("open_chat"))

        conv_non_chat = convert_raw_uia_probe({"status": "ok", "wechat_version": "4.2.2.16", "ocr_windows": [code_ide_ocr]})
        self.assertEqual(conv_non_chat["companion_status"]["state"], "not_chat_view")
        self.assertEqual(conv_non_chat["sessions"], [])
        self.assertEqual(conv_non_chat["open_chats"], [])

        # 2. Synthetic PNG end-to-end test (full-screen code UI + built-in web page) when PIL + RapidOCR installed
        try:
            from PIL import Image, ImageDraw, ImageFont
            from server.wechat_companion import _get_rapidocr

            if _get_rapidocr() is not None:
                try:
                    font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 16)
                except Exception:
                    font = ImageFont.load_default()
                for label, lines_to_draw in [
                    (
                        "code_ui",
                        [
                            (70, 80, "资源管理器 EXPLORER"),
                            (80, 120, "live_inbox.py"),
                            (80, 160, "wechat_companion.py"),
                            (400, 100, "class DemoWorker:"),
                            (420, 140, "def run(self): return 42"),
                        ],
                    ),
                    (
                        "builtin_web",
                        [
                            (70, 35, "https://news.example.com/article"),
                            (100, 120, "今日科技资讯精选头条"),
                            (100, 180, "点击订阅每周深度技术周刊"),
                            (420, 240, "版权所有 2027 Example Corp"),
                        ],
                    ),
                ]:
                    img = Image.new("RGB", (1100, 760), (30, 30, 30) if label == "code_ui" else (255, 255, 255))
                    draw = ImageDraw.Draw(img)
                    fg = (220, 220, 220) if label == "code_ui" else (30, 30, 30)
                    for tx, ty, txt in lines_to_draw:
                        draw.text((tx, ty), txt, fill=fg, font=font)
                    buf = io.BytesIO()
                    img.save(buf, format="PNG")
                    raw_win = {
                        "hwnd": 999,
                        "width": 1100,
                        "height": 760,
                        "div_x": 340,
                        "input_y": 560,
                        "is_foreground": True,
                        "png_b64": base64.b64encode(buf.getvalue()).decode("ascii"),
                    }
                    ocr_out = run_rapidocr_on_raw_window(raw_win)
                    self.assertIsNotNone(ocr_out)
                    self.assertGreater(len(ocr_out["lines"]), 0, f"{label} OCR should detect text lines")
                    conv = convert_raw_uia_probe({"status": "ok", "wechat_version": "4.2.2.16", "raw_windows": [raw_win]})
                    self.assertEqual(conv["companion_status"]["state"], "not_chat_view", f"{label} must be dropped")
                    self.assertEqual(conv["sessions"], [])
                    self.assertEqual(conv["open_chats"], [])
                    # Also confirm ingest_snapshot writes 0 contacts and 0 messages
                    d_tmp = Path(tempfile.mkdtemp(prefix="goutou_nonchat_"))
                    try:
                        import shutil
                        from server.goutou_brain_server import BrainStore
                        from server.live_inbox import LiveInboxManager

                        st_nc = BrainStore(d_tmp)
                        m_nc = LiveInboxManager(st_nc)
                        ing = m_nc.ingest_snapshot(conv)
                        self.assertTrue(ing.get("dropped"))
                        self.assertEqual(len(m_nc._threads), 0)
                        with st_nc._connect() as conn:
                            cnt = conn.execute("SELECT COUNT(*) FROM chat_messages").fetchone()[0]
                        self.assertEqual(cnt, 0)
                    finally:
                        shutil.rmtree(d_tmp, ignore_errors=True)
        except ImportError:
            pass

        # 3. Windows real C# GoutouWinHelper.IsWeChatMainWindowCandidate verification
        if os.name == "nt":
            m = _PS_UIA_WORKER_SCRIPT.find('Add-Type -ReferencedAssemblies System.Drawing @"')
            end_m = _PS_UIA_WORKER_SCRIPT.find('"@', m + 40)
            self.assertGreater(m, 0)
            cs_block = _PS_UIA_WORKER_SCRIPT[m : end_m + 2]
            ps_test = (
                "Add-Type -AssemblyName System.Drawing\n"
                + cs_block
                + "\n"
                + r'''
$r = ""
$cases = @(
    @("Qt51514QWindowIcon", "微信", 980, 720, 0x14CF0000, 1920, 1080, $true),
    @("Qt51514QWindowToolSaveBits", "Weixin", 980, 720, 0x14000000, 1920, 1080, $false),
    @("Qt51514QWindowIcon", "微信", 1920, 1080, -2147483648, 1920, 1080, $false),
    @("Qt51514QWindowIcon", "图片查看", 980, 720, 0x14CF0000, 1920, 1080, $false),
    @("ChatWnd", "林夏夏", 700, 600, 0x14CF0000, 1920, 1080, $false),
    @("WeChatMainWndForPC", "微信", 980, 720, 0x14CF0000, 1920, 1080, $true)
)
$fails = @()
foreach ($c in $cases) {
    $reason = ""
    $ok = [GoutouWinHelper]::IsWeChatMainWindowCandidate($c[0], $c[1], [int]$c[2], [int]$c[3], [int]$c[4], [int]$c[5], [int]$c[6], [ref]$reason)
    if ($ok -ne $c[7]) { $fails += "$($c[0])/$($c[1]) expected=$($c[7]) got=$ok reason=$reason" }
}
if ($fails.Count -gt 0) { Write-Output ("FAIL:" + ($fails -join "; ")); exit 1 }
Write-Output "OK"
'''
            )
            proc = subprocess.run(
                ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", ps_test],
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(proc.returncode, 0, f"C# window filter failed: {proc.stdout}\n{proc.stderr}")
            self.assertIn("OK", proc.stdout)

    def test_27_v5020_frame_hash_zero_miss_and_commit_on_success(self) -> None:
        import os
        import subprocess
        from server.wechat_companion import WeChatCompanionLoop, _PS_UIA_WORKER_SCRIPT

        # 1. Cross-platform: frame hashes are ONLY committed after ingest succeeds, and tracked per-hwnd
        sent_hashes = []
        fail_first = [True]

        def fake_probe(keep_bottom=False, auto_wake=False, last_frame_hashes=None):
            sent_hashes.append(dict(last_frame_hashes or {}))
            return {
                "companion_status": {"running": True, "state": "ok", "detail": "", "wechat_version": "4.2.2.16"},
                "woke_hwnd": 0,
                "woke_origin": "",
                "frame_hashes": {1001: "aaa111", 2002: "bbb222"},
                "sessions": [],
                "open_chats": [],
            }

        def fake_ingest(snap):
            if fail_first[0]:
                fail_first[0] = False
                raise RuntimeError("transient db error")
            return {"ok": True}

        loop = WeChatCompanionLoop(
            ingest_fn=fake_ingest,
            on_demand=True,
            auto_hide_seconds=0.0,
            probe_fn=fake_probe,
        )
        loop.trigger_on_demand_probe(force=True)
        # First ingest failed -> second probe MUST still see empty committed hashes (retry!)
        loop.trigger_on_demand_probe(force=True)
        # Second ingest succeeded -> third probe MUST see per-hwnd committed hashes!
        loop.trigger_on_demand_probe(force=True)
        self.assertEqual(sent_hashes[0], {})
        self.assertEqual(sent_hashes[1], {})
        self.assertEqual(sent_hashes[2], {1001: "aaa111", 2002: "bbb222"})

        # 2. Windows real C# GoutouWinHelper.ComputeFrameHash: 3 backgrounds x 400 cases = 1200 cases, 0 misses!
        if os.name != "nt":
            return
        m = _PS_UIA_WORKER_SCRIPT.find('Add-Type -ReferencedAssemblies System.Drawing @"')
        end_m = _PS_UIA_WORKER_SCRIPT.find('"@', m + 40)
        self.assertGreater(m, 0)
        cs_block = _PS_UIA_WORKER_SCRIPT[m : end_m + 2]
        ps_hash_test = (
            "Add-Type -AssemblyName System.Drawing\n"
            + cs_block
            + "\n"
            + r'''
$rng = New-Object System.Random(1)
$chars = "好的在吗嗯哈你吃饭了没到家"
$font = New-Object System.Drawing.Font("Microsoft YaHei", 10)
$bgs = @(
    @([System.Drawing.Color]::FromArgb(245,245,245), [System.Drawing.Color]::FromArgb(255,255,255), [System.Drawing.Color]::FromArgb(20,20,20), "bg245"),
    @([System.Drawing.Color]::FromArgb(237,237,237), [System.Drawing.Color]::FromArgb(255,255,255), [System.Drawing.Color]::FromArgb(20,20,20), "bg237"),
    @([System.Drawing.Color]::FromArgb(25,25,25),    [System.Drawing.Color]::FromArgb(44,44,44),    [System.Drawing.Color]::FromArgb(230,230,230), "dark")
)
$divX = 333
$inputY = 518
$results = @()
foreach ($cfg in $bgs) {
    $bgCol = $cfg[0]; $bubCol = $cfg[1]; $txtCol = $cfg[2]; $tag = $cfg[3]
    $baseBmp = New-Object System.Drawing.Bitmap(980, 720, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g0 = [System.Drawing.Graphics]::FromImage($baseBmp)
    $g0.Clear($bgCol)
    $g0.Dispose()
    $baseHash = [GoutouWinHelper]::ComputeFrameHash($baseBmp, $divX, $inputY)

    # Verify input box cursor blink below inputY is IGNORED
    $curBmp = $baseBmp.Clone()
    $gc = [System.Drawing.Graphics]::FromImage($curBmp)
    $pen = New-Object System.Drawing.Pen($txtCol, 2)
    $gc.DrawLine($pen, 400, 560, 400, 590)
    $pen.Dispose(); $gc.Dispose()
    $curHash = [GoutouWinHelper]::ComputeFrameHash($curBmp, $divX, $inputY)
    $curBmp.Dispose()
    if ($curHash -ne $baseHash) { Write-Output "FAIL:input_area_not_excluded_$tag"; exit 1 }

    # 400 synthetic 1..8 char bubbles in chat region
    $miss = 0
    $bubBrush = New-Object System.Drawing.SolidBrush($bubCol)
    $txtBrush = New-Object System.Drawing.SolidBrush($txtCol)
    for ($i = 0; $i -lt 400; $i++) {
        $bmp = $baseBmp.Clone()
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $x = 360 + $rng.Next(0, 21)
        $y = $rng.Next(80, 460)
        $n = $rng.Next(1, 9)
        $sb = New-Object System.Text.StringBuilder
        for ($j = 0; $j -lt $n; $j++) { [void]$sb.Append($chars[$rng.Next(0, $chars.Length)]) }
        $g.FillRectangle($bubBrush, $x, $y, 20 + 14 * $n, 36)
        $g.DrawString($sb.ToString(), $font, $txtBrush, [float]($x + 8), [float]($y + 8))
        $g.Dispose()
        $h = [GoutouWinHelper]::ComputeFrameHash($bmp, $divX, $inputY)
        $bmp.Dispose()
        if ($h -eq $baseHash) { $miss++ }
    }
    $bubBrush.Dispose(); $txtBrush.Dispose(); $baseBmp.Dispose()
    $results += "$tag=$miss"
    if ($miss -gt 0) { Write-Output ("FAIL:" + ($results -join ",")); exit 1 }
}
$font.Dispose()
Write-Output ("OK:" + ($results -join ","))
'''
        )
        proc = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", ps_hash_test],
            capture_output=True,
            text=True,
            timeout=60,
        )
        self.assertEqual(proc.returncode, 0, f"C# frame hash test failed: {proc.stdout}\n{proc.stderr}")
        self.assertIn("OK:bg245=0,bg237=0,dark=0", proc.stdout)

    def test_28_muted_group_preview_count_prefix_is_group(self):
        """免打扰会话预览带 `[N条]` 前缀：不得遮住群发言人判断，也不得进入消息正文。"""
        try:
            from server.wechat_companion import classify_contact_kind, parse_session_item_text
        except ImportError:
            from wechat_companion import classify_contact_kind, parse_session_item_text

        for preview in (
            "[99条] ab小明同学: 晚上发版",
            "[132条] 小明:收到",
            "[2条] 一号楼-小明: [图片]",
            "小明 [@所有人] :[链接]",
            "Li Ming: 明天见",
        ):
            self.assertEqual(classify_contact_kind("开发小分队", preview), "group", preview)
        for preview in ("[3条] 晚上一起吃饭吗", "[动画表情]", "地址：人民路一号", "你看，时间: 周六", ""):
            self.assertEqual(classify_contact_kind("小明", preview), "person", preview)

        item = parse_session_item_text("", ["开发小分队", "[12条] 小明: 晚上发版", "16:40"])
        self.assertEqual(item["kind"], "group")
        self.assertEqual(item["latest_preview"], "小明: 晚上发版")
        self.assertEqual(item["unread_count"], 12)
        mine = parse_session_item_text("", ["小红", "[2条] 我: 马上到", "16:41"])
        self.assertEqual((mine["latest_role"], mine["latest_preview"]), ("me", "马上到"))
        scarf = parse_session_item_text("", ["小红", "3条围巾都好看", "16:42"])
        self.assertEqual((scarf["latest_preview"], scarf["unread_count"]), ("3条围巾都好看", 0))

        try:
            from server.live_inbox import _merge_contact_kind
        except ImportError:
            from live_inbox import _merge_contact_kind
        self.assertEqual(_merge_contact_kind("person", "group", True, "小红"), "person")
        self.assertEqual(_merge_contact_kind("group", "group", True, "小红"), "person")
        self.assertEqual(_merge_contact_kind("person", "group", True, "周末出游(8)"), "group")
        self.assertEqual(_merge_contact_kind("person", "group", False, "开发小分队"), "group")


    def test_29_reply_llm_output_cap_leaves_room_for_reasoning(self) -> None:
        """思考型模型先消耗输出额度：出句上限过小会把 JSON 截断成空候选。"""
        import inspect
        from server.goutou_brain_server import BrainStore, _call_openai_json
        from server.reply_engine import FastReplyEngine

        self.assertGreaterEqual(inspect.signature(_call_openai_json).parameters["max_tokens"].default, 4096)
        seen = []
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            engine = FastReplyEngine(
                BrainStore(Path(tmp)), violates_hard_constraints,
                llm_json_fn=lambda s, u, m, temp, cap: seen.append(cap), fast_model="m", deep_model="m",
            )
            engine.generate_for_inbox({"person_name": "小红", "messages": [{"role": "other", "text": "周六有空吗"}]})
        self.assertTrue(seen and min(seen) >= 4096, seen)

    def test_30_3_2_no_fake_offline_fallback_and_exact_error_reasons(self) -> None:
        """3.2: 无模型/失败绝不用写死句冒充 AI，返回「没生成出来 · 点重试（原因）」，并识别截断/密钥错/额度不足/超时。"""
        from server.goutou_brain_server import BrainStore, _call_openai_json_detailed
        from server.reply_engine import FastReplyEngine

        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            eng = FastReplyEngine(BrainStore(Path(tmp)), violates_hard_constraints, llm_json_fn=None)
            res = eng.generate(
                contact_name="周明远",
                messages=[{"role": "other", "text": "报表几点能发我"}],
                dossier={"scene": "workplace", "relationship": "同事"},
                allow_offline_fallback=True,
            )
            self.assertFalse(res["ok"])
            self.assertEqual(res["reply_cards"], [])
            self.assertEqual(res["replies"], [])
            self.assertIn("没生成出来", res["error"])
            self.assertIn("没配模型", res["error"])

        # Fake local HTTP server returning finish_reason="length" (truncated), 401 (bad key), 429 (quota)
        import http.server
        import threading

        mode = {"case": "length"}

        class MockLLM(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                _ = self.rfile.read(int(self.headers.get("Content-Length") or "0"))
                if mode["case"] == "length":
                    body = json.dumps({"choices": [{"finish_reason": "length", "message": {"content": '{"replies": ["半截'}}]}).encode()
                    self.send_response(200)
                elif mode["case"] == "401":
                    body = json.dumps({"error": {"message": "invalid api key"}}).encode()
                    self.send_response(401)
                else:
                    body = json.dumps({"error": {"message": "insufficient_quota"}}).encode()
                    self.send_response(429)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), MockLLM)
        port = httpd.server_address[1]
        t = threading.Thread(target=httpd.serve_forever, daemon=True)
        t.start()
        try:
            url = f"http://127.0.0.1:{port}/v1"
            parsed, code, human = _call_openai_json_detailed(url, "k", "m", "sys", "usr", timeout=3.0)
            self.assertIsNone(parsed)
            self.assertEqual(code, "truncated")
            self.assertEqual(human, "截断")

            mode["case"] = "401"
            parsed, code, human = _call_openai_json_detailed(url, "k", "m", "sys", "usr", timeout=3.0)
            self.assertIsNone(parsed)
            self.assertEqual(code, "invalid_api_key")
            self.assertEqual(human, "密钥错")

            mode["case"] = "429"
            parsed, code, human = _call_openai_json_detailed(url, "k", "m", "sys", "usr", timeout=3.0)
            self.assertIsNone(parsed)
            self.assertEqual(code, "quota_exceeded")
            self.assertEqual(human, "额度不足")
        finally:
            httpd.shutdown()
            httpd.server_close()

    def test_31_3_3_neutral_default_relationship_and_8_relations(self) -> None:
        """3.3: 未知/缺省关系必须默认普通熟人(scene=general)，严禁默认 dating；恋爱关系保留原有体验。"""
        from server.goutou_brain_server import BrainStore
        from server.reply_engine import FastReplyEngine
        from server.swarm_engine import classify_swarm_mode

        self.assertEqual(classify_swarm_mode("你好在吗"), "general")
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            store = BrainStore(Path(tmp))
            saved = store.upsert_dossier({"person_id": "p-neutral", "name": "方景明", "facts": []})
            self.assertEqual(saved["scene"], "general")
            self.assertEqual(saved["relationship"], "普通熟人")

            prompts = []

            def cap_llm(s, u, m, t, mt):
                prompts.append(s)
                return {
                    "replies": [
                        {"tag": "礼貌回应", "text": "你好，请多指教"},
                        {"tag": "顺势交流", "text": "刚看到消息，平时多交流"},
                        {"tag": "简短招呼", "text": "你好呀，以后多联系"},
                    ],
                    "analysis": "普通新熟人礼貌破冰",
                }

            eng = FastReplyEngine(store, violates_hard_constraints, llm_json_fn=cap_llm, fast_model="m")
            eng.generate("方景明", [{"role": "other", "text": "你好，群里加的你"}], dossier={})
            self.assertIn("严禁暧昧", prompts[-1])
            self.assertIn("严禁", prompts[-1])
            self.assertNotIn("dating", prompts[-1])

            eng.generate("夏小悠", [{"role": "other", "text": "想你啦"}], dossier={"scene": "dating", "relationship": "恋爱"})
            self.assertIn("恋爱", prompts[-1])

    def test_32_3_5_dynamic_tags_and_similar_retry_and_anti_fabrication(self) -> None:
        """3.5: 去掉固定标签，三条重复/不足时自动重出 1 次，且提示词含严禁编造时间地点金额规则。"""
        from server.goutou_brain_server import BrainStore
        from server.reply_engine import FastReplyEngine

        calls = {"n": 0}
        seen_sys = []

        def llm_dup_then_good(s, u, m, t, mt):
            calls["n"] += 1
            seen_sys.append(s)
            if calls["n"] == 1:
                return {
                    "replies": [
                        {"tag": "先核对", "text": "我看下再回你"},
                        {"tag": "再确认", "text": "我看下再回复你"},
                        {"tag": "稍等", "text": "我先看下再回你"},
                    ],
                    "analysis": "重复测试",
                }
            return {
                "replies": [
                    {"tag": "先核对", "text": "我核对完最后两列立刻发你"},
                    {"tag": "给预期", "text": "还在对口径，弄好第一时间同步你"},
                    {"tag": "反问急缓", "text": "总监那边特别急吗，我优先先把这两列核完"},
                ],
                "analysis": "核对口径不乱承诺时间",
            }

        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            eng = FastReplyEngine(BrainStore(Path(tmp)), violates_hard_constraints, llm_json_fn=llm_dup_then_good, fast_model="m")
            res = eng.generate(
                "周明远",
                [{"role": "other", "text": "报表大概几点能发我"}],
                dossier={"scene": "workplace", "relationship": "同事"},
            )
            self.assertEqual(calls["n"], 2, "三条雷同时必须触发重出 1 次")
            self.assertTrue(res["ok"])
            self.assertEqual(len(res["reply_cards"]), 3)
            self.assertNotIn("最稳杀招", seen_sys[0])
            self.assertNotIn("轻撩升温", seen_sys[0])
            self.assertIn("编造", seen_sys[0])

    def test_33_3_6_request_id_deduplication(self) -> None:
        """3.6: 相同 request_id 重复请求 /v1/live/regenerate 必须去重，只调 1 次模型。"""
        self._req(
            "POST",
            "/v1/live/ingest",
            {
                "auto_generate_replies": False,
                "open_chat": {"contact_name": "周明远", "messages": [{"role": "other", "text": "报表几点发我"}]},
            },
        )
        call_count = {"n": 0}

        def fake_llm(s, u, m, t, mt):
            call_count["n"] += 1
            return {
                "replies": [
                    {"tag": "先核对", "text": "我核对完发你"},
                    {"tag": "同步进度", "text": "在看最后两列，好了立刻发"},
                    {"tag": "反问节点", "text": "那边最晚什么时候要呀"},
                ],
                "analysis": "不乱承诺时间",
            }

        self.server.reply_engine.configure_llm(fake_llm, fast_model="m", deep_model="m")
        self.server.live_inbox.reply_generator = self.server.reply_engine.generate_for_inbox

        rid = "req-dedup-test-001"
        st1, _, r1 = self._req("POST", "/v1/live/regenerate", {"contact_name": "周明远", "request_id": rid})
        st2, _, r2 = self._req("POST", "/v1/live/regenerate", {"contact_name": "周明远", "request_id": rid})
        self.assertEqual(st1, 200)
        self.assertEqual(st2, 200)
        self.assertEqual(call_count["n"], 1, "相同 request_id 不得触发两次模型调用")
        self.assertEqual(json.loads(r1)["active_thread"]["replies"], json.loads(r2)["active_thread"]["replies"])

    def test_34_3_7_regenerate_excludes_old_candidates(self) -> None:
        """3.7: 换一批传入 exclude_replies 时不得重复返回旧候选。"""
        from server.goutou_brain_server import BrainStore
        from server.reply_engine import FastReplyEngine

        seen_usr = []

        def fake_llm(s, u, m, t, mt):
            seen_usr.append(u)
            return {
                "replies": [
                    {"tag": "旧句", "text": "旧候选句子一"},
                    {"tag": "新角度1", "text": "换个角度直接问清楚"},
                    {"tag": "新角度2", "text": "先确认手头安排再定"},
                    {"tag": "新角度3", "text": "你先说说大概方向"},
                ],
                "analysis": "换一批",
            }

        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            eng = FastReplyEngine(BrainStore(Path(tmp)), violates_hard_constraints, llm_json_fn=fake_llm, fast_model="m")
            res = eng.generate(
                "周明远",
                [{"role": "other", "text": "这周什么时候碰一下"}],
                dossier={"relationship": "同事", "scene": "workplace"},
                exclude_replies=["旧候选句子一"],
            )
            self.assertTrue(res["ok"])
            self.assertNotIn("旧候选句子一", res["replies"])
            self.assertIn("旧候选句子一", seen_usr[0])

    def test_35_3_8_skill_router_relationship_filter_and_empty_on_miss(self) -> None:
        """3.8: 秘籍先按关系过滤、匹配最近几轮、没命中返回空数组绝不硬塞。"""
        from server.reply_engine import SkillKBRouter

        router = SkillKBRouter()
        # Non-romantic client saying "哦哦最近财务在忙" MUST NOT match dating "去洗澡了" skill!
        client_skills = router.route(
            last_other="哦哦最近财务在忙月底结账，可能还要再缓一阵子",
            context_text="我: 验收单签完了问下尾款进度\n对方: 哦哦最近财务在忙月底结账，可能还要再缓一阵子",
            relationship="客户",
            scene="negotiation",
            top_k=2,
        )
        for sk in client_skills:
            self.assertNotIn("洗澡", sk["title"])
            self.assertNotIn("恋爱", sk["title"])
            self.assertNotIn("约会", sk["title"])

        # Completely unmatched routine message MUST return [] (no forced default injection!)
        miss = router.route(
            last_other="明天上午九点半带身份证去大厅盖章",
            context_text="对方: 明天上午九点半带身份证去大厅盖章",
            relationship="普通熟人",
            scene="general",
            top_k=2,
        )
        self.assertEqual(miss, [], f"未命中时不得硬塞默认秘籍，实际={miss}")

    def test_36_3_9_lab_disabled_by_default_cors_exact_and_hmac(self) -> None:
        """3.9: 沙盒/造工具/蜂群/MCP 默认关闭返回 404；CORS 精确匹配拒绝伪造后缀域名；令牌使用 hmac.compare_digest。"""
        import inspect

        # Check hmac.compare_digest is used in server source
        import server.goutou_brain_server as srv_mod
        src = inspect.getsource(srv_mod)
        self.assertIn("hmac.compare_digest", src)

        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            default_srv = GoutouBrainServer(
                host="127.0.0.1",
                port=0,
                data_dir=Path(tmp),
                auth_token="lab-sec-tok",
                allow_network=False,
                enable_dream_daemon=False,
            )
            port = default_srv.start_background()
            base = f"http://127.0.0.1:{port}"
            try:
                def raw_call(method: str, path: str, body=None, origin: str = ""):
                    headers = {"Content-Type": "application/json", "Authorization": "Bearer lab-sec-tok"}
                    if origin:
                        headers["Origin"] = origin
                    data = json.dumps(body).encode("utf-8") if body is not None else None
                    req = urllib.request.Request(f"{base}{path}", data=data, headers=headers, method=method)
                    try:
                        with urllib.request.urlopen(req, timeout=5.0) as resp:
                            return resp.status, dict(resp.headers), resp.read().decode("utf-8")
                    except urllib.error.HTTPError as he:
                        return he.code, dict(he.headers), he.read().decode("utf-8", errors="replace")

                # Health reports lab_enabled=False
                st, hdrs, raw = raw_call("GET", "/v1/health", origin="http://127.0.0.1.evil.com")
                self.assertEqual(st, 200)
                hdata = json.loads(raw)
                self.assertFalse(hdata.get("lab_enabled"))
                self.assertNotIn("python_sandbox", hdata.get("capabilities", []))
                self.assertNotIn("tool_forge", hdata.get("capabilities", []))
                self.assertNotIn("swarm_2round", hdata.get("capabilities", []))
                # Evil CORS origin MUST NOT be reflected!
                acao = hdrs.get("Access-Control-Allow-Origin", "")
                self.assertNotEqual(acao, "http://127.0.0.1.evil.com")

                # Exact loopback origin IS allowed
                _, hdrs_ok, _ = raw_call("GET", "/v1/health", origin=f"http://127.0.0.1:{port}")
                self.assertEqual(hdrs_ok.get("Access-Control-Allow-Origin"), f"http://127.0.0.1:{port}")

                # All lab endpoints MUST return 404 when enable_lab is not set
                for m, p, b in [
                    ("POST", "/v1/sandbox/run", {"code": "RESULT={'a':1}"}),
                    ("GET", "/v1/forge/list", None),
                    ("POST", "/v1/forge/create", {"goal": "calc"}),
                    ("POST", "/v1/forge/delete", {"name": "x"}),
                    ("POST", "/v1/agent/swarm", {"query": "hi"}),
                    ("POST", "/v1/agent/swarm/stream", {"query": "hi"}),
                    ("POST", "/v1/mcp/rpc", {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}),
                ]:
                    code, _, _ = raw_call(m, p, b)
                    self.assertEqual(code, 404, f"Lab endpoint {m} {p} must return 404 by default, got {code}")
            finally:
                default_srv.stop()

    def test_37_4_1_live_inbox_long_poll(self) -> None:
        import socket as _socket
        import threading
        import time as _time

        def push(text: str) -> None:
            self._req("POST", "/v1/live/ingest", {
                "auto_generate_replies": False,
                "sessions": [{"contact_name": "林知夏", "latest_preview": text, "latest_role": "other", "unread_count": 1}],
            })

        push("在吗")
        rev = json.loads(self._req("GET", "/v1/live/inbox?since_rev=0")[2])["revision"]
        self.assertGreater(rev, 0)

        # 1. 没有新消息：等满 wait 才返回 unchanged
        t0 = _time.monotonic()
        d = json.loads(self._req("GET", f"/v1/live/inbox?since_rev={rev}&wait=0.6&passive=1")[2])
        self.assertTrue(d["unchanged"])
        self.assertGreaterEqual(_time.monotonic() - t0, 0.55)
        # 锁定某人时同样能挂起（带 contact 也要返回 unchanged，否则手机会空转）
        name = urllib.parse.quote("林知夏")
        d = json.loads(self._req("GET", f"/v1/live/inbox?since_rev={rev}&wait=0.3&passive=1&contact={name}")[2])
        self.assertTrue(d["unchanged"])
        # 手机手里的版本比电脑还新（电脑数据重置过）：必须给全量，不能永远 unchanged
        d = json.loads(self._req("GET", f"/v1/live/inbox?since_rev={rev + 50}&wait=3&passive=1")[2])
        self.assertFalse(d["unchanged"])

        # 2. 等待期间来了新消息：立刻返回，不等满
        timer = threading.Timer(0.4, push, args=("周六有空吗",))
        timer.start()
        t0 = _time.monotonic()
        d = json.loads(self._req("GET", f"/v1/live/inbox?since_rev={rev}&wait=4&passive=1")[2])
        self.assertLess(_time.monotonic() - t0, 2.5)
        self.assertFalse(d.get("unchanged"))
        self.assertGreater(d["revision"], rev)
        timer.join()

        # 3. 手机断开后，等待线程很快退出，不再占着
        rev = d["revision"]
        gone = threading.Event()
        orig = self.server.live_inbox.wait_for_change

        def spy(*a, **k):
            try:
                return orig(*a, **k)
            finally:
                gone.set()

        self.server.live_inbox.wait_for_change = spy
        sk = _socket.create_connection(("127.0.0.1", self.port), timeout=3)
        sk.sendall(
            f"GET /v1/live/inbox?since_rev={rev}&wait=15&passive=1 HTTP/1.1\r\nHost: x\r\n"
            f"Authorization: Bearer {self.token}\r\n\r\n".encode()
        )
        _time.sleep(0.3)
        sk.close()
        self.assertTrue(gone.wait(2.0), "client disconnect must end the long poll promptly")

    def _capture_llm(self, replies, **extra):
        """Fake model: records every prompt, returns queued reply sets in order (last one repeats)."""
        seen = []

        def fake(sys_p, usr_p, *_a):
            texts = replies[min(len(seen), len(replies) - 1)]
            seen.append((sys_p, usr_p))
            return {"replies": [t if isinstance(t, dict) else {"tag": "接话", "text": t} for t in texts], "analysis": "局势", **extra}

        self.server.reply_engine.configure_llm(fake, fast_model="fast-test")
        return seen

    def test_38_advisor_knows_whose_turn_time_gap_and_own_voice(self) -> None:
        store = self.server.store
        store.append_chat_messages("林知夏", [{"role": "me", "text": "得嘞马上到"}, {"role": "me", "text": "这句是军师写的"}])
        store.insert_sent_feedback("林知夏", "c1", "这句是军师写的", "这句是军师写的", "verbatim", "keyboard", True)
        store.append_chat_messages("陈姐", [{"role": "me", "text": "陈姐您先忙"}])
        seen = self._capture_llm([["周六我来安排", "你想吃啥跟我说", "那我先看看店"]])
        gen = self.server.reply_engine.generate

        # 最后一句是我说的：再补一句，不当成对方刚说话；中间隔了 5 小时要看得见
        gen("林知夏", [
            {"role": "other", "text": "周六去吃饭吧", "created_at": "2026-12-01T02:00:00+00:00"},
            {"role": "me", "text": "好啊", "created_at": "2026-12-01T07:10:00+00:00"},
        ])
        sys_p, usr_p = seen[-1]
        self.assertIn("隔了 5 小时", usr_p)
        self.assertIn("再补一句", usr_p)
        self.assertNotIn("对方最新一句", usr_p)
        self.assertIn("得嘞马上到", sys_p)
        self.assertNotIn("这句是军师写的", sys_p)
        self.assertNotIn("陈姐您先忙", sys_p)

        # 看得到最近 20 条，不是 12 条
        gen("林知夏", [{"role": "other", "text": f"第{i}件事"} for i in range(30)])
        self.assertIn("第10件事", seen[-1][1])
        self.assertNotIn("第9件事", seen[-1][1])
        self.assertIn("对方刚连着发了 8 条", seen[-1][1])  # 一口气发的当一口气接
        self.assertIn("8. 第29件事", seen[-1][1])

    def test_39_learning_stays_within_person_or_relationship(self) -> None:
        store = self.server.store
        for pid, name, rel in (("p1", "林知夏", "恋人"), ("p2", "陈姐", "同事"), ("p3", "老周", "同事")):
            store.upsert_dossier({"person_id": pid, "name": name, "relationship": rel, "scene": "general"})
        for i in range(8):
            store.insert_sent_feedback("陈姐", f"c{i}", f"哈哈好的呀我这边晚点再跟你确认一下哦{i}", f"收到{i}", "edited", "keyboard", True)
        seen = self._capture_llm([["我看下再回你", "你先定我配合", "要不换一天"]])
        gen = self.server.reply_engine.generate
        msgs = [{"role": "other", "text": "明天碰一下？"}]

        gen("老周", msgs, dossier=store.get_dossier("p3"))
        self.assertIn("收到7", seen[-1][0])
        self.assertIn("整句重写成", seen[-1][0])
        self.assertIn("用户真实口癖规则", seen[-1][0])
        gen("林知夏", msgs, dossier=store.get_dossier("p1"))
        self.assertNotIn("收到7", seen[-1][0])
        self.assertNotIn("用户真实口癖规则", seen[-1][0])

    def test_40_fabricated_claims_are_dropped_and_retried(self) -> None:
        from server.reply_engine import find_fabrication

        known = "对方: 明天下午3点开会，预算500块"
        for bad in ("我4点半到", "已经订好了", "给你打8折", "那就两小时后见"):
            self.assertIsNotNone(find_fabrication(bad, known), bad)
        for ok in ("下午3点我准时到", "4点半行吗？", "500块没问题", "有点忙晚点说", "早点休息", "我看下再回你", "一点都不麻烦"):
            self.assertIsNone(find_fabrication(ok, known), ok)

        seen = self._capture_llm([["已经订好了", "我4点半到", "你想吃啥"], ["你想吃啥", "我来挑家店", "要不你定地方"]])
        res = self.server.reply_engine.generate("林知夏", [{"role": "other", "text": "周六吃饭？"}])
        self.assertEqual(len(seen), 2)
        self.assertEqual({c["text"] for c in res["reply_cards"]}, {"你想吃啥", "我来挑家店", "要不你定地方"})

    def test_41_ask_returns_a_real_answer_and_auto_replies_clear_it(self) -> None:
        long_answer = "这话是在试探你有没有空。" * 8
        seen = self._capture_llm([["周六有空呀", "你想去哪", "我都可以"]], answer=long_answer)
        self._req("POST", "/v1/live/ingest", {
            "auto_generate_replies": False,
            "sessions": [{"contact_name": "林知夏", "latest_preview": "周六忙吗", "latest_role": "other", "unread_count": 1}],
        })
        d = json.loads(self._req("POST", "/v1/live/ask", {"contact_name": "林知夏", "query": "她这话什么意思"})[2])
        self.assertEqual(d["active_thread"]["answer"], long_answer)
        self.assertIn('"answer"', seen[-1][0])
        d = json.loads(self._req("POST", "/v1/live/regenerate", {"contact_name": "林知夏"})[2])
        self.assertEqual(d["active_thread"]["answer"], "")
        self.assertNotIn('"answer"', seen[-1][0])

    def test_42_one_rewrite_counts_once(self) -> None:
        rec = self.server.feedback_reconciler
        rec.record_keyboard_feedback("林知夏", "我先去占座", "c1", "哈哈好呀，那我先去占个靠窗的位置等你哦。")
        rec.reconcile_pc_me_message("林知夏", "我先去占座")
        self.assertEqual(self.server.store.list_active_style_rules(min_count=2), [])
        self.assertTrue(self.server.store.list_active_style_rules(min_count=1))

    def test_43_first_card_is_streamed_and_bad_params_degrade(self) -> None:
        import http.server
        import threading
        import time as _time

        from server.goutou_brain_server import _call_openai_json_detailed

        release = threading.Event()
        bodies = []
        chunks = [
            '<think>{"replies":[{"tag":"x","text":"思考里的别显示"}]}</think>',
            '{"replies":[{"tag":"答应","text":"有',
            '空呀"},',
            '{"tag":"问","text":"你想去哪"},{"tag":"留","text":"我来挑家店"}],"analysis":"约饭"}',
        ]

        class SSE(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                bodies.append(body)
                if body["model"] == "picky" and "temperature" in body:
                    self.send_response(400)
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                if not body.get("stream"):
                    out = json.dumps({"choices": [{"message": {"content": '{"ok": 1}'}}]}).encode()
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(out)))
                    self.end_headers()
                    self.wfile.write(out)
                    return
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                for i, c in enumerate(chunks):
                    if i == 3:
                        release.wait(5)
                    self.wfile.write(("data: " + json.dumps({"choices": [{"delta": {"content": c}}]}) + "\n\n").encode())
                    self.wfile.flush()
                self.wfile.write(b"data: [DONE]\n\n")

        httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), SSE)
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        self.addCleanup(httpd.server_close)
        self.addCleanup(httpd.shutdown)
        self.addCleanup(release.set)
        url = f"http://127.0.0.1:{httpd.server_address[1]}/v1"

        # 接口不认 temperature：只带必填项再试一次
        parsed, code, _ = _call_openai_json_detailed(url, "", "picky", "s", "u", timeout=3.0)
        self.assertEqual((parsed, code), ({"ok": 1}, ""))
        self.assertEqual(set(bodies[-1]), {"model", "messages"})

        # 第一条写完就能在手机收件箱里看到，状态仍是生成中；其余到齐后第一条不换位置
        self.server.update_llm_config(url, "", fast_model="m", persist=False)
        self._req("POST", "/v1/live/ingest", {
            "sessions": [{"contact_name": "林知夏", "latest_preview": "周六吃饭？", "latest_role": "other", "unread_count": 1}],
        })
        self._req("POST", "/v1/live/focus", {"contact_name": "林知夏"})

        def wait_thread(pred):
            end = _time.monotonic() + 4
            while _time.monotonic() < end:
                th = json.loads(self._req("GET", "/v1/live/inbox?since_rev=0")[2]).get("active_thread") or {}
                if pred(th):
                    return th
                _time.sleep(0.02)
            self.fail(f"inbox never reached the expected state: {th}")

        th = wait_thread(lambda t: t.get("replies"))
        self.assertEqual(th["replies"], ["有空呀"])
        self.assertEqual(th["reply_state"], "generating")
        release.set()
        th = wait_thread(lambda t: t.get("reply_state") == "ready")
        self.assertEqual(th["replies"], ["有空呀", "我来挑家店", "你想去哪"])  # TA 在问你，光反问的那句往后放

    def test_44_half_sentence_continuation_keeps_typed_text(self) -> None:
        from server.reply_engine import find_fabrication
        from server.swarm_engine import propose_semantic_inline_tab

        def ask(append: str, draft: str = "周六我去接你", ctx: str = "对方: 周六见"):
            return propose_semantic_inline_tab(
                draft, "林知夏", [], [], ctx, violates_hard_constraints,
                lambda *_a: {"mode": "ghost", "append_text": append}, "m",
                own_phrases=["得嘞"], fabrication_fn=find_fabrication,
            )

        self.assertEqual(ask("，你在家等我")["append_text"], "，你在家等我")
        self.assertEqual(ask("接你，你在家等我")["append_text"], "，你在家等我")  # 抄了一遍结尾，只留新的
        self.assertEqual(ask("，已经订好了")["mode"], "keep")
        self.assertEqual(ask("，4点半到")["mode"], "keep")

    def test_45_forget_person_and_clear_chats(self) -> None:
        store, inbox = self.server.store, self.server.live_inbox
        for name, pid in (("林知夏", "p1"), ("沈见微", "p2")):
            store.upsert_dossier({"person_id": pid, "name": name, "facts": ["爱吃辣"]})
            inbox.ingest_snapshot({"open_chat": {"contact_name": name, "messages": [{"role": "other", "text": f"{name}说周末见"}]}})
            store.insert_sent_feedback(name, "", "好呀", "好", "light_edit")
        def post(path, body):
            st, _, raw = self._req("POST", path, body)
            return st, json.loads(raw)

        with self.assertRaises(urllib.error.HTTPError) as bad:
            post("/v1/data/forget", {})
        self.assertEqual(bad.exception.code, 400)
        status, res = post("/v1/data/forget", {"contact_name": "林知夏", "person_id": "p1"})
        self.assertEqual((status, res["deleted_messages"]), (200, 1))
        self.assertIsNone(store.get_dossier("p1"))
        self.assertEqual(store.list_recent_messages("林知夏"), [])
        self.assertEqual(store.list_recent_feedback("林知夏"), [])
        self.assertNotIn("林知夏", json.dumps(store.get_meta("live_inbox_v1"), ensure_ascii=False))
        self.assertIsNotNone(store.get_dossier("p2"))
        self.assertEqual(len(store.list_recent_messages("沈见微")), 1)
        status, res = post("/v1/data/forget", {"all_chats": True})
        self.assertEqual((status, res["deleted_messages"]), (200, 1))
        self.assertEqual(inbox.get_status()["tracked_contacts"], 0)
        self.assertIsNotNone(store.get_dossier("p2"))  # 手机推来的档案不算聊天记录

    def test_45b_see_and_drop_what_the_computer_remembers(self) -> None:
        import datetime as _dt

        store = self.server.store
        post = lambda body: json.loads(self._req("POST", "/v1/live/memories", body)[2])
        with self.assertRaises(urllib.error.HTTPError) as bad:
            post({})
        self.assertEqual(bad.exception.code, 400)
        ago = (_dt.datetime.now(_dt.timezone.utc) - _dt.timedelta(days=3)).isoformat()
        store.add_memory("测试甲", "养了只猫叫团子", "我家猫团子又把杯子推下去了", ago)
        store.add_memory("测试甲", "从小怕打雷", "我从小就怕打雷", ago)
        seen = post({"contact_name": "测试甲"})
        self.assertEqual([(m["text"], m["when"]) for m in seen["memories"]], [("从小怕打雷", "3 天前说的"), ("养了只猫叫团子", "3 天前说的")])
        self.assertEqual(seen["likes"], "")
        left = post({"contact_name": "测试甲", "drop_id": seen["memories"][0]["id"]})
        self.assertEqual([m["text"] for m in left["memories"]], ["养了只猫叫团子"])
        self.assertEqual(post({"contact_name": "测试乙"})["memories"], [])

    def test_46_model_key_is_sealed_on_disk(self) -> None:
        secret = "unit-test-model-key"
        self.server.update_llm_config("http://127.0.0.1:9/v1", secret, "m")
        raw = self.server.llm_config_path.read_text(encoding="utf-8")
        if os.name == "nt":
            self.assertNotIn(secret, raw)
        self.assertEqual(self.server._load_persisted_llm_config()["llm_api_key"], secret)
        # 旧版明文文件：读到就换成加密的
        self.server.llm_config_path.write_text(json.dumps({"llm_base_url": "http://x/v1", "llm_api_key": secret}), encoding="utf-8")
        self.assertEqual(self.server._load_persisted_llm_config()["llm_api_key"], secret)
        if os.name == "nt":
            self.assertNotIn(secret, self.server.llm_config_path.read_text(encoding="utf-8"))


    def test_47_pairing_code_is_one_time_and_burns_after_wrong_tries(self) -> None:
        def claim(code):
            try:
                st, _, raw = self._req("POST", "/v1/pair/claim", {"code": code}, auth=False)
                return st, json.loads(raw)
            except urllib.error.HTTPError as exc:
                return exc.code, {}

        with self.assertRaises(urllib.error.HTTPError) as denied:
            self._req("POST", "/v1/pair/new", {}, auth=False)  # 隧道进来的请求也显示为本机地址，所以必须带密码
        self.assertEqual(denied.exception.code, 401)

        def new():
            return json.loads(self._req("POST", "/v1/pair/new", {})[2])

        code = new()["code"]
        self.assertEqual(claim("wrong")[0], 403)
        status, res = claim(code)
        self.assertEqual((status, res["token"]), (200, self.token))
        self.assertEqual(claim(code)[0], 403)  # 只能用一次

        code = new()["code"]
        for _ in range(5):
            claim("wrong")
        self.assertEqual(claim(code)[0], 403)  # 错 5 次作废

        code = new()["code"]
        self.server.pairing._expires = 0
        self.assertEqual(claim(code)[0], 403)  # 过期

        self.server.remember_public_host("127.0.0.1:8765")
        self.assertEqual(self.server.public_url(), "")
        self.server.remember_public_host("demo.example:5000")
        self.assertEqual(new()["public_url"], "https://demo.example:5000")
        self.server.remember_public_host("192.168.1.8:8765")
        self.assertEqual(self.server.public_url(), "http://192.168.1.8:8765")

    def test_48_qr_codes_decode(self) -> None:
        from server.pairing import qr_matrix, qr_svg, qr_terminal
        try:
            import cv2
            import numpy as np
        except ImportError:
            self.skipTest("OpenCV not installed")
        for size in (12, 60, 110, 200):
            text = ("goutouinput://pair?u=https%3A%2F%2Fdemo.example%3A5000&c=" + "aZ9_-" * 40)[:size]
            m = qr_matrix(text)
            img = np.pad(np.where(np.array(m), 0, 255).astype(np.uint8), 4, constant_values=255)
            img = cv2.resize(img, None, fx=10, fy=10, interpolation=cv2.INTER_NEAREST)
            self.assertEqual(cv2.QRCodeDetector().detectAndDecode(img)[0], text)
            self.assertIn("<svg", qr_svg(m))
            self.assertGreater(len(qr_terminal(m).splitlines()), 10)

    def test_49_refused_replies_do_not_come_back(self) -> None:
        store = self.server.store
        store.remember_refused("测试甲", ["周末一起去看展吧", "好呀"])
        self.assertEqual(store.list_refused("测试甲"), ["周末一起去看展吧"])  # 短句不记
        seen = []

        def fake(system, user, *_a, **_k):
            seen.append(system + user)
            return {"replies": [{"text": "周末一起去看展吧"}, {"text": "你定时间，我来订票"}, {"text": "这周有点累，下周行不"}]}

        engine = self.server.reply_engine.__class__(store, lambda *_: None, llm_json_fn=fake, fast_model="m")
        msgs = [{"role": "other", "text": "周末干嘛"}]
        texts = lambda who: engine.generate(who, msgs)["replies"]
        self.assertNotIn("周末一起去看展吧", texts("测试甲"))
        self.assertNotIn("周末一起去看展吧", seen[0])
        self.assertIn("周末一起去看展吧", texts("测试乙"))  # 只对这个人生效
        store.forget_contact("测试甲")
        self.assertEqual(store.list_refused("测试甲"), [])

    def test_50_model_falls_back_and_comes_back(self) -> None:
        import http.server
        import threading
        from server import goutou_brain_server as gbs
        calls, down = [], {"a"}

        class Mock(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_a):
                pass

            def do_POST(self):
                model = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["model"]
                calls.append(model)
                bad = model in down
                out = {"error": "account is held signed out"} if bad else {"choices": [{"message": {"content": json.dumps({"by": model})}}]}
                raw = json.dumps(out).encode()
                self.send_response(401 if bad else 200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

        httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Mock)
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        try:
            base = f"http://127.0.0.1:{httpd.server_port}/v1"
            ask = lambda: gbs._call_openai_json_detailed(base, "", "a, b,c", "s", "u")
            self.assertEqual(ask()[0], {"by": "b"})
            self.assertEqual(ask()[0], {"by": "b"})
            self.assertEqual(calls, ["a", "b", "b"])  # 掉登录的那个先歇着，不用每次都撞一遍
            down.clear()
            gbs._model_rest_until.clear()
            self.assertEqual(ask()[0], {"by": "a"})  # 歇够了就回到首选
            down.update("abc")
            self.assertEqual(ask()[1], "account_signed_out")  # 全不行才报错
        finally:
            httpd.shutdown()
            httpd.server_close()

    def test_51_asks_who_when_not_sure(self) -> None:
        import time as _time

        def push(*people, **extra):
            self._req("POST", "/v1/live/ingest", {"auto_generate_replies": False, "sessions": [
                {"contact_name": n, "latest_preview": t, "latest_role": r, "unread_count": u} for n, t, r, u in people
            ], **extra})

        inbox = lambda q="": json.loads(self._req("GET", f"/v1/live/inbox?since_rev=0&passive=1{q}")[2])
        live = self.server.live_inbox
        for name in ("测试甲", "测试乙"):
            self.server.store.upsert_dossier({"person_id": name, "name": name})
        # 只有一个人在等回复：直接认定
        push(("测试甲", "在吗", "other", 1))
        d = inbox()
        self.assertEqual((d["active_contact"], d["contact_certain"], d["suggested_contacts"]), ("测试甲", True, []))
        # 群聊再热闹也不影响判断
        push(("测试甲", "在吗", "other", 1), ("测试群(12)", "哈哈", "other", 9))
        self.assertTrue(inbox()["contact_certain"])
        # 两个人都在等：不猜，给名单，群不进名单
        push(("测试乙", "报表呢", "other", 1), ("测试甲", "在吗", "other", 1))
        d = inbox()
        self.assertFalse(d["contact_certain"])
        self.assertEqual(set(d["suggested_contacts"]), {"测试甲", "测试乙"})
        # 手机已经说了是谁：不再问
        self.assertTrue(inbox("&contact=" + urllib.parse.quote("测试甲"))["contact_certain"])
        # 锁过甲，但乙还在等：换个输入框仍然要问
        live.set_focus("测试甲")
        self.assertFalse(inbox()["contact_certain"])
        # 乙回过了，甲的消息是很久以前看过没回的：拿不准，名单里有甲
        with live._lock:
            live._pinned_contact = None
            live._threads["测试乙"]["latest_role"] = "me"
            live._threads["测试甲"].update(unread_count=0, last_activity_ts=_time.time() - 7200)
            live._active_contact = "测试甲"
        d = inbox()
        self.assertFalse(d["contact_certain"])
        self.assertEqual(d["suggested_contacts"][0], "测试甲")
        # 没人在等：不打扰
        with live._lock:
            live._threads["测试甲"]["latest_role"] = "me"
        self.assertEqual(inbox()["suggested_contacts"], [])

    def test_53_learns_who_from_what_actually_happened(self) -> None:
        import time as _time

        live = self.server.live_inbox
        for name in ("测试甲", "测试乙"):
            self.server.store.upsert_dossier({"person_id": name, "name": name})

        def push(a, b):
            """每项是 (预览, 未读数)"""
            self._req("POST", "/v1/live/ingest", {"auto_generate_replies": False, "companion_status": {"state": "ok"}, "sessions": [
                {"contact_name": n, "latest_preview": t, "latest_role": "other", "unread_count": u}
                for n, (t, u) in (("测试甲", a), ("测试乙", b))
            ]})

        inbox = lambda: json.loads(self._req("GET", "/v1/live/inbox?since_rev=0&passive=1")[2])
        row = lambda name: next(c for c in inbox()["active_contacts"] if c["contact_name"] == name)

        push(("在吗", 1), ("报表呢", 1))
        d = inbox()
        self.assertFalse(d["contact_certain"])
        self.assertEqual([t["contact_name"] for t in d["suggested_threads"]], d["suggested_contacts"])

        # 手机在本地认出「乙最新那句是我发的」：只传名字和版本号，没有原文
        push(("在吗", 1), ("马上发你", 0))
        self.assertEqual(row("测试乙")["latest_role"], "other")  # 列表里分不清是谁说的
        self._req("POST", "/v1/live/answered", {"contact_name": "测试乙", "revision": row("测试乙")["revision"]})
        self.assertEqual(row("测试乙")["latest_role"], "me")
        self.assertEqual(live._threads["测试乙"]["messages"][-1]["role"], "me")
        self.assertEqual(self.server.store.list_recent_messages("测试乙", role="me")[-1]["text"], "马上发你")
        # 乙已经回过，只剩甲在等；版本对不上时绝不乱改
        self.assertEqual(live._threads["测试甲"]["messages"][-1]["role"], "other")
        self._req("POST", "/v1/live/answered", {"contact_name": "测试甲", "revision": 9999})
        self.assertEqual(live._threads["测试甲"]["messages"][-1]["role"], "other")

        # 采用候选发出去的：电脑列表里出现时直接认成你说的
        self._req("POST", "/v1/live/sent-feedback", {
            "contact_name": "测试甲", "final_sent_text": "周六可以呀", "original_candidate": "周六可以", "candidate_id": "c1",
        })
        push(("周六可以呀", 0), ("马上发你", 0))
        self.assertEqual(row("测试甲")["latest_role"], "me")

        # 红点信号：没验证过不采用；对上 3 次才采用；错多了自动停用
        live._read_on_phone = None
        live._read_signal_score = {"hit": 0, "miss": 0}
        for i in range(3):
            self.assertFalse(live._is_read_signal_trusted())
            push((f"第{i}件事", 1), (f"第{i}个表", 1))
            push((f"第{i}件事", 0), (f"第{i}个表", 1))
            self.assertEqual(live._read_on_phone[0], "测试甲")
            d = inbox()
            self.assertFalse(d["contact_certain"])
            self.assertEqual(d["suggested_contacts"][0], "测试甲")  # 先排第一，不擅自认定
            live.set_focus("测试甲")
            live._pinned_contact = None
        push(("最后一件事", 1), ("最后一个表", 1))
        self.assertFalse(inbox()["contact_certain"])
        push(("最后一件事", 1), ("最后一个表", 0))
        d = inbox()
        self.assertTrue(d["contact_certain"])
        self.assertEqual((d["active_contact"], d["active_thread"]["contact_name"]), ("测试乙", "测试乙"))
        self.assertEqual(self.server.store.get_meta("read_signal_v1"), {"hit": 3, "miss": 0})
        live._read_signal_score = {"hit": 3, "miss": 1}
        self.assertFalse(live._is_read_signal_trusted())
        # 两个人的红点同时没了，或者刚从托盘里展开：说明不了是谁
        live._read_on_phone = None
        push(("又来一件", 1), ("又来一个", 1))
        push(("又来一件", 0), ("又来一个", 0))
        self.assertIsNone(live._read_on_phone)
        push(("再来一件", 1), ("又来一个", 0))
        live._last_watch_ts = _time.time() - 60
        push(("再来一件", 0), ("又来一个", 0))
        self.assertIsNone(live._read_on_phone)

    def test_56_ai_flavour_is_filtered_and_human_lines_pass(self) -> None:
        from server import voice

        for text, last, group in (
            ("卖相惨点没事，味道不惨就行", "卖相有点惨", "dating"),
            ("嘴硬归嘴硬，笑可是藏不住的", "谁要你管", "dating"),
            ("先别急着复盘，缓过来再说吧", "人麻了", "dating"),
            ("辛苦了 早点休息", "刚加完班", "dating"),
            ("吃完就躺 小心长胖", "吃了", "dating"),
        ):
            self.assertGreaterEqual(voice.smell(text, last, group)[0], 3, text)
        for stock in ("这句我记下了", "这顿记你账上", "你负责好看", "罚我 我认", "别憋着"):  # 私聊里的套路话；同事之间「记下了」很正常
            self.assertGreaterEqual(voice.smell(stock, "你真好", "dating")[0], voice.TOO_AI, stock)
        self.assertEqual(voice.smell("好 记下了", "周五前给我", "workplace")[0], 0)
        for blank in ("我叫XX 你呢", "我叫【你名字】", "[地点]见", "叫我某某就行"):  # 留着空让人填的绝不能给
            self.assertGreaterEqual(voice.smell(blank, "怎么称呼", "fresh")[0], voice.TOO_AI, blank)
        for text, last, group in (
            ("分人", "你对谁都这么好吗", "dating"), ("没事 你陪阿姨", "我妈突然要来", "dating"), ("我在公司", "你在哪", "dating"),
            ("我陪你去", "没人陪我", "dating"), ("你也是", "晚安", "dating"), ("周六还是周日", "约个时间", "friendship"), ("早点睡", "还在收拾", "family"),
            ("辛苦了 我看下", "改好了", "workplace"), ("好了 这就发你", "弄好了没", "workplace"),
        ):
            self.assertEqual(voice.smell(text, last, group)[0], 0, text)
        # 备注名是你自己起的：聊天里没这么叫过，就别替你叫出来
        named = {"replies": [{"tag": "收", "text": "晚安 小雨滴"}, {"tag": "收", "text": "晚安"}, {"tag": "接", "text": "明天见"}]}
        caller = self.server.reply_engine.__class__(self.server.store, lambda *_: None, llm_json_fn=lambda *_a, **_k: named, fast_model="m")
        say = lambda text, rel: caller.generate("小雨滴", [{"role": "other", "text": text}], dossier={"relationship": rel})["replies"]
        self.assertNotIn("晚安 小雨滴", say("睡啦", "暧昧"))
        self.assertIn("晚安 小雨滴", say("小雨滴要睡啦", "暧昧"))
        # 范例自己必须过关
        for group, shots in voice._SHOTS.items():
            for lines, replies, _, _ in shots:
                for r in replies:
                    self.assertEqual(voice.smell(r[1], lines[-1], group)[0], 0, (group, r[1]))

        self.assertEqual(voice.polish("没事，你陪阿姨。"), "没事，你陪阿姨")  # 逗号空格照它写的留着，句号去掉
        self.assertEqual(voice.polish("行 你先忙！！"), "行 你先忙！")
        # 攒够用户自己的话，就按他的习惯打标点、用词；样本不够不乱猜
        self.assertEqual(voice.dress("行 那你几点到", voice.typing_habits(["好，我等会到"] * 5)), "行 那你几点到")
        neat = voice.typing_habits(["好，我等会到", "嗯，知道了"] * 3 + ["吃什么？", "几点？", "为什么？"] * 3)
        self.assertEqual([voice.dress(t, neat) for t in ("行 那你几点到", "啥时候||我等会来", "咋了")], ["行，那你几点到？", "什么时候？||我等会来", "咋了？"])
        loose = voice.typing_habits(["好 我等会到", "嗯 知道了"] * 3 + ["吃啥", "几点", "为啥"] * 3)
        self.assertEqual([voice.dress(t, loose) for t in ("行，那你几点到？", "什么时候？")], ["行 那你几点到", "啥时候"])
        self.assertEqual(voice.polish("老三也来？那这局人挺齐啊，我先看下周六的安排"), "老三也来？那这局人挺齐啊||我先看下周六的安排")

        def pick(rows, last, group="dating", **kw):
            return [c["text"] for c in voice.choose([{"tag": t, "text": x} for t, x in rows], last, group, **kw)]

        # 照模型写的先后来：头一句最准，不按长短、常不常见重新排
        shoes = [("接", "不隆重 刚好"), ("接", "不会啊"), ("问", "穿哪双鞋"), ("接", "放心穿")]
        self.assertEqual(pick(shoes, "感觉太隆重了"), ["不隆重 刚好", "不会啊", "穿哪双鞋"])
        self.assertEqual(pick(shoes, "会不会太隆重"), ["不隆重 刚好", "不会啊", "放心穿"])  # 只有 TA 在问你时，光反问的才让位
        # 换个说法讲同一件事，等于没给选择
        allergic = [("直说", "我海鲜过敏"), ("直说", "海鲜我过敏 换一家吧"), ("直说", "我海鲜过敏 吃不了这个"), ("换", "吃别的行吗"), ("问", "有别的没")]
        self.assertEqual(sum("过敏" in t for t in pick(allergic, "晚上吃生蚝不", "friendship")), 1)
        self.assertEqual(pick([("接", "藏蓝"), ("接", "藏蓝 我常戴这种"), ("接", "卡其吧")], "你喜欢哪个色"), ["藏蓝", "卡其吧", "藏蓝 我常戴这种"])  # 凑不满才补
        # TA 难受时不开玩笑，TA 在敷衍时不追问：都往后挪
        self.assertEqual(pick([("逗", "又来了哈哈"), ("问", "吃药没"), ("问", "烧不烧"), ("接", "我给你买药"), ("接", "等着")], "头好痛")[0], "吃药没")
        self.assertEqual(pick([("问", "在忙啥"), ("收", "行 你先忙"), ("收", "好"), ("收", "那晚点说")], "在忙")[0], "行 你先忙")
        # 像人的不够就少给，绝不拿 AI 腔凑数；字段里不带内部记号
        self.assertEqual(pick([("逗", "走"), ("接", "辛苦了 抱抱"), ("接", "一切都会好起来的")], "累"), ["走"])
        self.assertEqual(set(voice.choose([{"id": "1", "tag": "逗", "text": "走", "_order": 0}], "", "dating")[0]), {"id", "tag", "text"})
        # 已经连着问了两句，就别再把问句放前面
        ask = [("问", "猫咋样了"), ("接", "猫比你忙")]
        self.assertEqual(pick(ask, "在家", ask_streak=0)[0], "猫咋样了")
        self.assertEqual(pick(ask, "在家", ask_streak=2)[0], "猫比你忙")
        # 头一句先上屏：有一点 AI 腔就等写齐
        self.assertTrue(voice.good_enough_first({"tag": "接", "text": "快眯会儿"}, "好困", "fresh"))
        self.assertFalse(voice.good_enough_first({"tag": "接", "text": "辛苦了 抱抱"}, "好困", "fresh"))

        # 平时怎么打字：样本够才说，且只说长相不带内容
        self.assertEqual(voice.habit_line(["好"] * 10), "")
        line = voice.habit_line(["哈哈好的", "来了", "几点", "行吧哈哈"] * 5)
        self.assertIn("爱用「哈哈」", line)
        self.assertIn("几点", line)  # 短口头禅可以带，长句的内容不带
        self.assertNotIn("大修厂", voice.habit_line(["昨天去了城西那个大修厂"] * 16))
        # 对对象说的「老婆」绝不能带进给别人的回复
        store = self.server.store
        store.append_chat_messages("测试对象", [{"role": "me", "text": t} for t in [f"今天第{i}件小事" for i in range(14)]])
        with store._lock, store._connect() as conn:
            conn.executemany("INSERT INTO chat_messages (contact_name, role, text, text_hash, source, created_at) VALUES ('测试对象','me','老婆','x','t','2027')", [()] * 6)
        prompts = []

        def fake(system, user, *_a, **_k):
            prompts.append(system + user)
            return {"replies": [{"tag": "答应", "text": "好"}, {"tag": "问", "text": "几点"}, {"tag": "逗", "text": "又来"}]}

        engine = self.server.reply_engine.__class__(store, lambda *_: None, llm_json_fn=fake, fast_model="m")
        engine.generate("测试别人", [{"role": "other", "text": "在吗"}], dossier={"relationship": "朋友"})
        engine.generate("测试对象", [{"role": "other", "text": "在吗"}], dossier={"relationship": "恋爱"})
        self.assertIn("用户平时", prompts[0])
        self.assertNotIn("老婆", prompts[0])
        self.assertIn("老婆", prompts[1])
        engine.llm_json_fn = lambda *_a, **_k: {"replies": [{"tag": "答应", "text": "好"}], "answer": "先答应 || 再问几点"}
        self.assertEqual(engine.generate("测试别人", [{"role": "other", "text": "在吗"}], user_query="咋回")["answer"], "先答应\n再问几点")

    def test_57_examples_are_sent_as_chat_turns(self) -> None:
        import http.server
        import threading
        from server import goutou_brain_server as gbs, voice

        seen = []

        class Mock(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_a):
                pass

            def do_POST(self):
                seen.append({**json.loads(self.rfile.read(int(self.headers["Content-Length"]))), "session": self.headers.get("X-Magpie-Session")})
                raw = json.dumps({"choices": [{"message": {"content": "{}"}}]}).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

        httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Mock)
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        try:
            base = f"http://127.0.0.1:{httpd.server_port}/v1"
            gbs._call_openai_json_detailed(base, "", "m", voice.Prompt("规矩", voice.shot_turns("dating")), "这次的聊天")
            gbs._call_openai_json_detailed(base, "", "m", "普通提示词", "你好")
        finally:
            httpd.shutdown()
            httpd.server_close()
        roles = [m["role"] for m in seen[0]["messages"]]
        self.assertEqual(roles, ["system"] + ["user", "assistant"] * len(voice._SHOTS["dating"]) + ["user"])
        self.assertEqual(seen[0]["messages"][-1]["content"], "这次的聊天")
        self.assertEqual(set(json.loads(seen[0]["messages"][2]["content"])["replies"][0]), {"tag", "text"})
        self.assertEqual([m["role"] for m in seen[1]["messages"]], ["system", "user"])
        self.assertTrue(seen[0]["session"].startswith("goutou-2"))
        self.assertEqual(seen[0]["session"], seen[1]["session"])  # 一天的请求算同一场对话，认准一个账号用

        # 恋爱的范例绝不能拿去教怎么回同事
        captured = []

        def fake(system, user, *_a, **_k):
            captured.append(system)
            return {"replies": [{"tag": "答应", "text": "好"}, {"tag": "问", "text": "几点"}, {"tag": "答应", "text": "收到 我看下"}]}

        engine = self.server.reply_engine.__class__(self.server.store, lambda *_: None, llm_json_fn=fake, fast_model="m")
        engine.generate("测试同事", [{"role": "other", "text": "会议改到下午了"}], dossier={"relationship": "同事"})
        self.assertEqual(captured[0].shots, voice.shot_turns("workplace"))
        engine.generate("测试甲", [{"role": "other", "text": "在干嘛"}], dossier={"relationship": "暧昧"})
        self.assertEqual(captured[1].shots, voice.shot_turns("dating"))
        engine.generate("测试乙", [{"role": "other", "text": "在干嘛"}], dossier={"relationship": "聊得来"})  # 还没到暧昧：不给情侣腔
        self.assertEqual(captured[2].shots, voice.shot_turns("fresh"))
        self.assertIn("别撩", captured[2])
        engine.generate("测试丙", [{"role": "other", "text": "在吗"}])
        self.assertIn("看聊天内容判断", captured[3])

    def test_63_a_burst_is_answered_as_one_turn(self) -> None:
        from server import voice
        from server.reply_engine import unanswered

        at = lambda h, text, role="other": {"role": role, "text": text, "created_at": f"2027-01-02T{h:02d}:00:00+00:00"}
        talk = [at(1, "早"), at(2, "起了没", "me"), at(3, "刚起"), at(9, "下班了"), at(9, "[照片] 一碗面"), at(9, "晚饭")]
        self.assertEqual(unanswered(talk), ["下班了", "[照片] 一碗面", "晚饭"])  # 隔了好几个小时以前的，是上一段的事
        self.assertEqual(unanswered(talk[:2]), [])
        self.assertEqual(voice.incoming(["在吗"]), "对方最新一句：在吗")
        self.assertEqual(voice.incoming(["下班了", "晚饭"]), "对方刚连着发了 2 条，都还没回：\n1. 下班了\n2. 晚饭")
        # 看不到的图、听不到的语音：说清楚，别让模型装懂
        self.assertIn("图你看不到内容", voice.unseen(["你看", "[图片]"]))
        self.assertIn("语音你看不到内容", voice.unseen(["[语音 7 秒]"]))
        self.assertEqual(voice.unseen(["[照片] 一碗面", "好吃"]), "")
        # 先写 TA 想要什么，再写回复；私聊才有那句目标，公事没有
        for group in voice._SHOTS:
            self.assertEqual(list(json.loads(voice.shot_turns(group)[0][1])), ["analysis", "replies", "stop_loss_level"])
        seen = self._capture_llm([["面里加蛋没", "看着就香", "给我留一口"]] * 2)
        self.server.reply_engine.generate("测试甲", talk, dossier={"relationship": "聊得来"})
        self.assertIn("对方刚连着发了 3 条", seen[-1][1])
        self.assertIn("TA 想要什么", seen[-1][1])
        self.assertIn(voice.AIM, seen[-1][0])
        self.server.reply_engine.generate("测试乙", talk, dossier={"relationship": "同事"})
        self.assertNotIn(voice.AIM, seen[-1][0])

    def test_67_answers_questions_and_revives_a_dying_topic(self) -> None:
        """多轮真聊里聊死的两种：TA 问了不答、TA 只剩「哈哈」了还在附和。"""
        from server import voice

        for text in "你带啥装备|周末有空吗|到家了\n你呢|好看不？|方便嘛|到家没|两次都去哪|讲啥的啊|为什么不回我|拿手的是哪个|在干嘛|几点到|谁主持的来着|有没有送错过啊|怎么了".split("|"):
            self.assertTrue(voice.is_asking_me(text), text)
        for text in "到家了|还没|没有|我还在加班呢|别这样嘛|才不|不知道吃啥|没什么|好几次了|[照片] 桌上写着：要不要|哈哈哈|那可不".split("|"):
            self.assertFalse(voice.is_asking_me(text), text)
        line = lambda *texts: [{"tag": "", "text": t} for t in texts]
        pick = lambda last, group, *texts: [c["text"] for c in voice.choose(line(*texts), last, group)]
        # 光反问的往后放；答完再问的、TA 没在问你的，不动
        self.assertEqual(pick("你一般带啥装备", "fresh", "你都带啥", "天幕椅子都有", "就一个帐篷，你呢"), ["天幕椅子都有", "就一个帐篷，你呢", "你都带啥"])
        self.assertEqual(pick("刚到家", "fresh", "吃了没", "这么晚啊", "快歇着"), ["吃了没", "这么晚啊", "快歇着"])
        self.assertEqual(pick("方案发你了吗", "workplace", "哪个方案", "收到了", "我看下"), ["哪个方案", "收到了", "我看下"])
        self.assertFalse(voice.good_enough_first({"tag": "问", "text": "你都带啥"}, "你一般带啥装备", "fresh"))
        self.assertTrue(voice.good_enough_first({"tag": "实情", "text": "还没，你呢"}, "你吃了没", "fresh"))
        # 只应一声才算冷场；在答你的话、在道别、连着说了好几句都不算
        for said, mine, cold in (
            (["哈哈哈"], "它就是故意的", True), (["是啊"], "今天真热", True), (["😂😂"], "我也是", True), (["[表情]"], "笑死", True),
            (["对"], "你是杭州的吗", False), (["可以啊"], "周六去？", False), (["哈哈"], "那你先睡", False), (["嗯"], "我到了", False),
            (["确实", "不过我更喜欢那个"], "那家不错", False), ([], "在吗", False),
        ):
            self.assertEqual(voice.is_lull(said, mine), cold, (said, mine))

        seen = self._capture_llm([["天幕椅子都有", "就一个帐篷", "看天气带"]] * 5)
        ask = lambda rel, *talk: self.server.reply_engine.generate("测试甲", [{"role": r, "text": t} for r, t in talk], dossier={"relationship": rel}) and seen[-1][1]
        self.assertIn(voice.ASKED, ask("聊得来", ("other", "你一般带啥装备")))
        self.assertIn(voice.LULL, ask("聊得来", ("other", "我家猫又拆家了"), ("me", "它就是故意的"), ("other", "哈哈哈")))
        plain = ask("聊得来", ("me", "到家没"), ("other", "到了，刚坐下"))
        self.assertFalse(voice.ASKED in plain or voice.LULL in plain)
        work = ask("同事", ("other", "方案发你了吗"))
        self.assertFalse(voice.ASKED in work or voice.LULL in work)

    def test_68_never_makes_up_my_own_story(self) -> None:
        """TA 问「两次都去哪」，以前会替用户编「千岛湖」。不知道的留半句开头给他自己填。"""
        from server import voice
        from server.reply_engine import find_fabrication

        for text in "两次都去哪|你几岁|谁主持的来着|谈了多久|为什么不回我|拿手的是哪个".split("|"):
            self.assertTrue(voice._has("asks_open", text), text)
        for text in "周末有空吗|怎么了|在干嘛|你在忙啥|怎么办|你觉得怎么样|好几次了|哪有".split("|"):
            self.assertFalse(voice._has("asks_open", text), text)
        self.assertEqual(find_fabrication("没骗你，两年", "", "上一段谈了多久"), "两年")
        self.assertEqual(find_fabrication("好像是张总", "", "谁主持的"), "张总")
        job, name, home, school = "你是做什么的呀", "你叫什么", "你老家哪的", "你哪个大学的呀"
        for bad, question in (
            ("做设计的，时间比较自由", job), ("自由职业，下午都在", job), ("我叫小林", name), ("叫我阿哲就行", name), ("湖南的，你呢", home), ("我是江西人", home), ("浙江大学", school), ("浙大，你呢", school),
        ):
            self.assertIsNotNone(find_fabrication(bad, "", question), bad)
        for ok, known, question in (
            ("我是做…", "", job), ("上班的，天天开会", "", job), ("做产品经理的", "叫陈默；工作：做产品经理，周末双休", job), ("我叫陈默", "叫陈默", name), ("我叫…", "", name),
            ("不是本地的", "", home), ("杭州的", "城市：杭州", home), ("说了你也没听过哈哈", "", school), ("普通学校", "", school), ("做饭呢", "", "在干嘛"),
        ):
            self.assertIsNone(find_fabrication(ok, known, question), ok)
        for ok, known, question in (
            ("去过两次", "我也去过两次露营", "去过几次"), ("去过几次", "", "去过几次"), ("一天到晚忙", "", "在干嘛"), ("李姐我看下", "李姐", "谁主持的"),
            ("对方总是这样", "", ""), ("我曾经理解过", "", ""), ("谢谢老师", "", ""), ("这周总算忙完了", "", ""),
        ):
            self.assertIsNone(find_fabrication(ok, known, question), ok)
        self.assertEqual([voice.polish(x) for x in ("上次去的是...", "上次去的是……")], ["上次去的是…"] * 2)

        seen = self._capture_llm([
            [{"tag": "开头", "text": "去的是…"}, {"tag": "猜", "text": "千岛湖和径山"}, {"tag": "实情", "text": "都在附近，没跑远"}, {"tag": "实情", "text": "说来丢人，差点冻回来"}],
        ] * 2)
        res = self.server.reply_engine.generate("测试甲", [{"role": "me", "text": "我也去过两次露营"}, {"role": "other", "text": "两次都去哪"}], dossier={"relationship": "聊得来"})
        self.assertIn(voice.ASKED_OPEN, seen[-1][1])
        self.assertEqual(res["replies"], ["都在附近，没跑远", "去的是…", "说来丢人，差点冻回来"])
        # 填完的半句不算你在改口气；自己刚说过的原话不再给
        store = self.server.store
        store.insert_sent_feedback("测试甲", "", "上次去的是…", "上次去的是安吉", "edited", "keyboard", True)
        self.assertFalse(any("安吉" in p["final_sent_text"] for p in self.server.reply_engine._scoped_edit_pairs("测试甲", "聊得来")))
        self._capture_llm([["来", "马上到", "在路上了", "你先点"]] * 2)
        res = self.server.reply_engine.generate("测试乙", [{"role": "me", "text": "来"}, {"role": "other", "text": "快点"}], dossier={"relationship": "朋友"})
        self.assertNotIn("来", res["replies"])

    def test_62_asks_twice_and_picks_from_both(self) -> None:
        import threading
        import time as _time
        from unittest import mock
        from server import reply_engine as re_mod

        store = self.server.store
        calls = []
        good = lambda *texts: ({"replies": [{"tag": t, "text": x} for t, x in zip(("问", "接", "约", "收"), texts)], "analysis": texts[0]}, "", "")

        def build(deep_wait, quick_wait=0.02, deep=good("几点开始", "我也去", "走"), quick=good("几点啊", "我得先问问我们领导那边怎么安排", "这个恐怕得看那天忙不忙得过来")):
            def stream(_s, _u, model, _t, _mt, on_text, timeout=None):
                is_deep = model.endswith(":max")
                calls.append((model, timeout))
                _time.sleep(deep_wait if is_deep else quick_wait)
                out = deep if is_deep else quick
                if out[0]:
                    on_text(json.dumps(out[0], ensure_ascii=False))
                return out

            def whole(_s, _u, model, *a, **k):
                return (None, "timeout", "超时") if model.endswith("#off") else stream(_s, _u, model, *a, lambda _t: None, **k)  # 挑的那几票没投成：照原来的先后

            return re_mod.FastReplyEngine(store, lambda *_: None, llm_stream_fn=stream, llm_detailed_fn=whole, fast_model="m:max,n:max")

        def go(engine, streaming=True):
            calls.clear()
            first, began = [], _time.monotonic()
            out = engine.generate("测试甲", [{"role": "other", "text": "晚上打球不"}], dossier={"relationship": "同事"}, on_first_card=first.append if streaming else None)
            return out, first, _time.monotonic() - began

        with mock.patch.object(re_mod, "PATIENCE_SECONDS", 0.5), mock.patch.object(re_mod, "LINGER_SECONDS", 0.1):
            out, first, _ = go(build(0.2))
            self.assertEqual(sorted(c[0] for c in calls), ["m:low,n:low", "m:max,n:max"])
            self.assertEqual(dict(calls)["m:low,n:low"], re_mod.QUICK_TIMEOUT_SECONDS)
            self.assertEqual([c["replies"][0] for c in first], ["几点啊", "几点啊"])  # 快的那份先给出第一条；写齐了再摆一次，第一条不动
            self.assertEqual([len(c["reply_cards"]) for c in first], [1, 3])
            self.assertEqual(out["replies"][0], "几点啊")  # 上了屏的不再换位置
            self.assertEqual(out["analysis"], "几点开始")  # 局势听想得深的
            self.assertTrue(set(out["replies"]) & {"几点开始", "我也去", "走"}, out["replies"])  # 两份合在一起挑

            out, _, cost = go(build(3))  # 深的想过头：到点就用快的
            self.assertEqual(out["replies"][0], "几点啊")
            self.assertLess(cost, 2)
            out, _, cost = go(build(0.02, 3), streaming=False)  # 深的先到：只多等一小会儿
            self.assertEqual(out["analysis"], "几点开始")
            self.assertLess(cost, 2)
            self.assertEqual(go(build(0.3, deep=(None, "timeout", "超时")))[0]["replies"][0], "几点啊")  # 深的失败：快的顶上
            self.assertEqual(go(build(0.02, 0.3, quick=(None, "timeout", "超时")))[0]["replies"][0], "几点开始")
            out = go(build(0.02, deep=(None, "account_signed_out", "模型账号掉登录"), quick=(None, "account_signed_out", "模型账号掉登录")))[0]
            self.assertEqual((out["ok"], out["reason"], len(calls)), (False, "account_signed_out", 2))  # 都报错：原样说清楚

            def boom(*_a, **_k):
                raise RuntimeError("额度没了")

            with self.assertRaises(RuntimeError):
                go(re_mod.FastReplyEngine(store, lambda *_: None, llm_stream_fn=boom, llm_detailed_fn=boom, fast_model="m:max"))
        # 没写强度的模型：老样子，一次调用
        plain = build(0.02)
        plain.fast_model = "m"
        go(plain)
        self.assertEqual(len(calls), 1)
        for t in threading.enumerate():
            if t.name.startswith("goutou-llm"):
                t.join(4)

    def test_69_asks_a_second_model_too_and_first_lines_lead(self) -> None:
        """四遍一起问：每一遍的头一句排前面；少一遍也不等，别的模型出错不影响。"""
        import time as _time
        from unittest import mock
        from server import reply_engine as re_mod

        lines = {"a:max": ("几点开始", "我也去"), "b:max": ("在哪个馆", "带我一个"), "a:low": ("这周行", "叫上他"), "b:low": ("打多久", "行啊")}
        waits: Dict[str, float] = {}
        broken: set = set()

        def ask(_s, _u, model, _t, _mt, on_text=None, timeout=None):
            _time.sleep(waits.get(model, 0.01))
            if model in broken:
                return None, "http_503", "接口异常"
            return {"replies": [{"tag": "", "text": t} for t in lines[model]], "analysis": model}, "", ""

        engine = re_mod.FastReplyEngine(self.server.store, lambda *_: None, llm_detailed_fn=ask, fast_model="a:max", also_models=["b:max"])
        go = lambda: engine.generate("测试甲", [{"role": "other", "text": "晚上打球不"}], dossier={"relationship": "同事"})
        out = go()
        self.assertEqual((out["replies"], out["analysis"]), (["几点开始", "在哪个馆", "这周行"], "a:max"))
        with mock.patch.object(re_mod, "LINGER_SECONDS", 0.1), mock.patch.object(re_mod, "PATIENCE_SECONDS", 1.0):
            waits["b:low"] = 5  # 三遍到了就走
            began = _time.monotonic()
            self.assertEqual(len(go()["replies"]), 3)
            self.assertLess(_time.monotonic() - began, 1.0)
            waits.clear()
            broken.update({"b:max", "b:low"})
            self.assertEqual(go()["replies"], ["几点开始", "这周行", "我也去"])
            broken.update({"a:max", "a:low"})
            self.assertEqual(go()["reason"], "http_503")
        also = self.server._also_ask
        self.assertEqual((also(None), also({"also_models": []}), also({"also_models": ["n:max", " "]})), ([], [], ["n:max"]))

    def test_70_gentle_with_accounts_that_sign_out_easily(self) -> None:
        """WorkBuddy 几个请求一起发会掉登录：一句话只问一遍，全程序同一时间只发一个。"""
        import threading
        import time as _time
        from unittest import mock
        from server import goutou_brain_server as gbs
        from server import reply_engine as re_mod

        asked: List[str] = []
        engine = re_mod.FastReplyEngine(
            self.server.store, lambda *_: None, fast_model="workbuddy/a:max,workbuddy/b:max", also_models=["n:max"],
            llm_detailed_fn=lambda _s, _u, m, *_a, **_k: asked.append(m) or ({"replies": [{"text": "几点"}, {"text": "在哪"}, {"text": "带我"}]}, "", ""),
        )
        engine.generate("测试甲", [{"role": "other", "text": "打球不"}], dossier={"relationship": "同事"})
        self.assertEqual(asked, ["workbuddy/a:max,workbuddy/b:max"])

        now, most = [0], [0]

        def slow(*_a, **_k):
            now[0] += 1
            most[0] = max(most[0], now[0])
            _time.sleep(0.05)
            now[0] -= 1
            return {"ok": 1}, "", ""

        def together(model: str) -> int:
            most[0] = 0
            threads = [threading.Thread(target=gbs._call_openai_json_detailed, args=("http://x/v1", "", model, "s", "u")) for _ in range(5)]
            [t.start() for t in threads]
            [t.join(10) for t in threads]
            return most[0]

        with mock.patch.object(gbs, "_send_to_model", slow), mock.patch.object(gbs, "_BREATHER_SECONDS", 0.01):
            self.assertEqual(together("workbuddy/a:max"), 1)
            self.assertGreater(together("other/a:max"), 1)

        # 后台的活儿正在琢磨时，正在聊的那句来了：后台马上停下让路
        import http.server

        class Thinking(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                try:
                    for i in range(3 if body["messages"][-1]["content"] == "急" else 80):
                        self.wfile.write(b'data: {"choices":[{"delta":{"reasoning_content":"..."}}]}\n\n')
                        self.wfile.flush()
                        _time.sleep(0.05)
                    self.wfile.write(b'data: {"choices":[{"delta":{"content":"{\\"ok\\": 1}"}}]}\n\ndata: [DONE]\n\n')
                except OSError:
                    pass  # 那头挂断了

        httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Thinking)
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        self.addCleanup(httpd.server_close)
        self.addCleanup(httpd.shutdown)
        url, got = f"http://127.0.0.1:{httpd.server_address[1]}/v1", {}
        slow_one = threading.Thread(target=lambda: got.update(back=gbs._call_openai_json_detailed(url, "", "workbuddy/a:max", "s", "慢慢看", background=True)))
        slow_one.start()
        _time.sleep(0.4)
        began = _time.monotonic()
        front = gbs._call_openai_json_detailed(url, "", "workbuddy/a:max", "s", "急", on_text=lambda _t: None)
        self.assertEqual(front[0], {"ok": 1})
        self.assertLess(_time.monotonic() - began, 2.5)  # 后台那个要想 4 秒，没等它
        slow_one.join(5)
        self.assertEqual(got["back"][1], "gave_way")
        self.assertEqual(gbs._call_openai_json_detailed(url, "", "workbuddy/a:max", "s", "急", background=True)[0], {"ok": 1})  # 没人排队就照常看完
        gbs._account_background["workbuddy/"][:] = [_time.monotonic()] * gbs.BACKGROUND_PER_HOUR
        self.assertEqual(gbs._call_openai_json_detailed(url, "", "workbuddy/a:max", "s", "急", background=True)[1], "saved")  # 这一小时后台问够了
        self.assertEqual(gbs._call_openai_json_detailed(url, "", "workbuddy/a:max", "s", "急", on_text=lambda _t: None)[0], {"ok": 1})  # 正在聊的不受限
        gbs._account_background["workbuddy/"].clear()

    def test_58_tells_who_they_are_and_how_far_you_got(self) -> None:
        import datetime as _dt
        import time as _time
        from server import rapport

        now = _dt.datetime.now().astimezone()
        today = now.date()

        def talk(*rows):
            return [{"role": r, "text": t, "created_at": (now - _dt.timedelta(hours=h)).isoformat()} for h, r, t in rows]

        def read(chat, who, step, signs, previous=None, **kw):
            raw = {"who": who, "step": step, "signs": [{"k": k, "q": q} for k, q in signs], **kw}
            return rapport.clean(raw, chat, [], "测试甲", previous, "", today, rapport.signals(chat, now.timestamp()))

        # 隔了半天才回你的问题，是回话，不算主动找你
        late = talk((60, "me", "周末去看船赛不"), (50, "other", "再看吧"), (30, "me", "票我能弄到"), (20, "other", "嗯"))
        sig = rapport.signals(late, now.timestamp())
        self.assertEqual((sig["she_started"], sig["i_started"]), (1, 2))
        pushy = rapport.signals(talk((5, "other", "嗯"), (4, "me", "在干嘛"), (3, "me", "吃饭了吗"), (2, "me", "人呢")), now.timestamp())
        self.assertIn("连发了 3 条", rapport.hint(pushy))
        self.assertIn("连着问了", rapport.hint(rapport.signals(talk((6, "me", "在干嘛"), (5, "other", "躺着看剧呢"), (4, "me", "吃了吗"), (3, "other", "刚吃完饭"), (2, "me", "吃的啥"), (1, "other", "面条和鸡蛋")), now.timestamp())))

        # 新加的人聊三天：每天自己往前走，凭原话，不用你选
        d1 = talk((60, "other", "我通过了你的朋友验证请求，现在我们可以开始聊天了"), (59, "me", "哈喽"), (58, "other", "你好"))
        plan = read(d1, "新认识", 2, [("反问", "你平时玩啥")])
        self.assertEqual((plan["who"], plan["step"], plan["signs"]), ("新认识", 1, {}))  # 编出来的原话不算，撑不住就往回收
        d2 = d1 + talk((36, "other", "你平时也爬山吗"), (35, "me", "偶尔"), (34, "other", "哈哈那你肯定爬不过我"))
        plan = read(d2, "新认识", 2, [("反问", "你平时也爬山吗"), ("玩笑", "那你肯定爬不过我")], plan)
        self.assertEqual(plan["step"], 2)
        d3 = d2 + talk((6, "other", "今天挨骂了 有点想哭"), (5, "me", "咋了"), (4, "other", "跟你说说就好多了"), (3, "me", "那就好"))
        plan = read(d3, "新认识", 4, [("心事", "今天挨骂了 有点想哭")], plan)
        self.assertEqual(plan["step"], 3)  # 模型说「有意思」也没用，TA 没说过就不算
        plan["moved"] = "up"
        shown = rapport.card(plan, rapport.signals(d3, now.timestamp()), d3, "测试甲", met=rapport.added_on(d1))
        self.assertEqual((shown["name"], shown["relation"], shown["trend"]), ("走近了", "走近了", "近了"))
        self.assertRegex(shown["since"], "^认识第 [0-9]+ 天$")
        self.assertIn("跟你说过心里话：「今天挨骂了 有点想哭」", shown["now"])
        self.assertEqual(shown["now"].count("TA "), 1)
        self.assertIn("超出朋友", shown["need"])
        fond = read(d3 + talk((1, "other", "有点想你了")), "新认识", 4, [("好感", "有点想你了")], plan)
        self.assertEqual(fond["step"], 4)
        self.assertEqual(rapport.view(fond, "测试甲"), {"who": "新认识", "step": 4, "relation": "暧昧", "flirt": True})

        # 嘴再甜也不算：同事、客户、家人、哥们
        for who, line in (("工作", "爱你哟 没你不行"), ("生意", "亲 么么哒"), ("家人", "宝贝 妈想你了"), ("朋友", "宝贝出来喝酒")):
            sweet = talk((5, "other", line), (4, "me", "来了"))
            got = read(sweet, who, 4, [("好感", line)] if who != "朋友" else [])
            self.assertEqual((got["step"], rapport.view(got, "测试乙")["flirt"]), (0, False), who)
            self.assertEqual(rapport.view(got, "测试乙")["relation"], rapport.WHO[who])
        self.assertEqual(read(d2, "恋人", 6, [])["step"], 2)  # 没有「已经在一起」的原话，不敢认
        self.assertEqual(read(talk((3, "other", "结婚纪念日订饭没")), "恋人", 6, [("在一起", "结婚纪念日订饭没")])["step"], rapport.TOGETHER)

        # TA 有对象、TA 拒绝、TA 让你别联系
        taken = read(d2 + talk((2, "other", "我男朋友也爱爬山")), "新认识", 2, [("有对象", "我男朋友也爱爬山")], plan)
        self.assertEqual((rapport.view(taken, "测试甲")["relation"], rapport.view(taken, "测试甲")["flirt"]), ("朋友", False))
        self.assertEqual(rapport.card(taken, sig, d2, "测试甲")["name"], "有对象了")
        no = read(d3 + talk((1, "other", "我们还是做朋友吧")), "新认识", 4, [("拒绝", "我们还是做朋友吧")], fond)
        self.assertEqual(rapport.card(no, sig, d3, "测试甲")["name"], "只做朋友")
        self.assertFalse(rapport.view(no, "测试甲")["flirt"])
        self.assertIn("「我们还是做朋友吧」", rapport.card(no, sig, d3, "测试甲")["now"])
        # 「没空」只是敷衍；拿你当哥们不是拒绝，但也别往那边想
        busy = talk((3, "me", "周末去看展不"), (1, "other", "没空"))
        vague = read(busy, "新认识", 1, [("拒绝", "没空")])
        self.assertEqual((vague["refused"], list(vague["signs"])), (False, ["敷衍"]))
        shown = rapport.card(vague, rapport.signals(busy, now.timestamp()), busy, "测试甲")
        self.assertEqual((shown["trend"], shown["now"]), ("淡了", "都是你在找话，TA 回得很淡：「没空」"))
        bro = d2 + talk((1, "other", "你这么好一哥们 介绍给我姐妹"))
        pal = read(bro, "新认识", 3, [("拒绝", "你这么好一哥们 介绍给我姐妹")], plan)
        self.assertEqual((pal["refused"], rapport.view(pal, "测试甲")["flirt"]), (False, False))
        self.assertIn("拿你当哥们", rapport.card(pal, rapport.signals(bro, now.timestamp()), bro, "测试甲")["now"])
        gone = read(talk((1, "other", "以后别联系我了")), "新认识", 1, [("拒绝", "以后别联系我了")])
        self.assertEqual((rapport.card(gone, sig, [], "测试甲")["name"], rapport.card(gone, sig, [], "测试甲")["openers"]), ("到此为止", []))

        # 冷下来：理由说现在，不说以前的好话
        cold = d3 + talk((2.5, "other", "嗯"), (2, "me", "那你早点睡"), (1.5, "other", "哦"), (1, "other", "好"))
        plan_cold = {**read(cold, "新认识", 1, [("敷衍", "哦")], plan), "moved": "down"}
        shown = rapport.card(plan_cold, rapport.signals(cold, now.timestamp()), cold, "测试甲")
        self.assertEqual((shown["name"], shown["trend"]), ("淡下来了", "淡了"))
        self.assertIn("「嗯」「哦」「好」", shown["now"])

        # 在一起的人：回「好」「嗯」是日常，吵架说「别烦我」是气话；说分手才当真
        home = talk((30, "other", "结婚纪念日订饭没"), (6, "me", "晚上吃面行不"), (5, "other", "好"), (4, "me", "几点回"), (3, "other", "嗯"), (2, "me", "葱要不"), (1, "other", "行"))
        wife = read(home, "恋人", 6, [("在一起", "结婚纪念日订饭没")])
        shown = rapport.card(wife, rapport.signals(home, now.timestamp()), home, "测试甲")
        self.assertEqual((shown["name"], shown["trend"], shown["avoid"]), ("在一起", "", "别拿以前的套路试探"))
        angry = read(home + talk((0.5, "other", "别烦我")), "恋人", 6, [("拒绝", "别烦我")], wife)
        self.assertEqual((angry["stop"], rapport.view(angry, "测试甲")["relation"]), (False, "恋爱"))
        over = read(home + talk((0.5, "other", "我们分手吧")), "恋人", 6, [("拒绝", "我们分手吧")], wife)
        self.assertTrue(over["stop"])

        # 昨天是同事今天成了朋友：连着两次都这么看才改口
        work = read(d2, "工作", 0, [])
        once = read(d2, "朋友", 0, [], work)
        self.assertEqual((once["who"], once["doubt"]), ("工作", "朋友"))
        self.assertEqual(read(d2, "朋友", 0, [], once)["who"], "朋友")
        # 还没看过聊天：先从备注名猜
        for name, who in (("老婆", "恋人"), ("妈妈", "家人"), ("表哥大刘", "家人"), ("王经理", "工作"), ("李总", "工作"), ("装修小张", "生意"), ("房东", "生意"), ("林知夏", ""), ("总是晴天", ""), ("小妈咪", "")):
            self.assertEqual(rapport.who_by_name(name), who, name)
        self.assertEqual(rapport.card(None, sig, [], "林知夏")["name"], "还在看")
        self.assertEqual(rapport.view(None, "王经理")["relation"], "同事")
        # 你改过的永远优先
        self.assertEqual(rapport.view(work, "测试甲", "暧昧"), {"who": "新认识", "step": 4, "relation": "暧昧", "flirt": True})
        self.assertEqual(rapport.view(fond, "测试甲", "老板")["relation"], "老板")
        self.assertFalse(rapport.view(fond, "测试甲", "老板")["flirt"])
        self.assertIsNone(read(d2, "外星人", 1, []))
        self.assertIsNone(rapport.clean("乱码", d2, [], "测试甲", None, "", today))

    def test_64_things_worth_asking_about(self) -> None:
        import datetime as _dt
        from server import rapport

        now = _dt.datetime(2027, 1, 7, 21, 0).astimezone()
        today = now.date()
        chat = [{"role": r, "text": t, "created_at": (now - _dt.timedelta(hours=h)).isoformat()} for h, r, t in (
            (50, "other", "我下周三考科目二"), (49, "me", "倒库练得咋样"), (48, "other", "老压线"), (47, "me", "你跟线有仇吧"),
            (20, "other", "我妈寄了腊肠"), (19, "other", "给你留两根"), (18, "me", "对我这么好"), (2, "other", "今天被主管骂了"))]
        raw = {
            "who": "新认识", "step": 2, "signs": [{"k": "分享", "q": "我妈寄了腊肠"}], "next": "考完约她吃面", "avoid": "别讲道理", "openers": ["票买好了", "腊肠吃了没", "腊肠吃完没"],
            "hooks": [{"text": "周三考科目二", "due": "2027-01-06"}, {"text": "她妈寄的腊肠", "due": ""}, {"text": "想去冰岛看极光", "due": ""},
                      {"text": "上班的事", "due": ""}, {"text": "考科目二老压线", "due": "2026-12-20"}, "坏数据"],
        }

        def cleaned(**kw):
            return rapport.clean({**raw, **kw}, chat, [], "测试甲", None, "", today)

        plan = cleaned()
        self.assertEqual([h["text"] for h in plan["hooks"]], ["周三考科目二", "她妈寄的腊肠"])  # 没依据的、早过期的不要
        self.assertEqual(plan["openers"], ["腊肠吃了没"])  # 不替你说没做过的事；问同一件事的只留一句
        for made_up in ("发财刚踩我键盘", "猫今天挺乖", "我到楼下了"):
            self.assertEqual(cleaned(openers=[made_up])["openers"], [], made_up)
        same = [{"text": "考科目二老压线", "due": ""}, {"text": "她考科目二，老压线", "due": ""}]
        self.assertEqual(len(cleaned(hooks=same)["hooks"]), 1)  # 一件事只记一次

        plan["at"] = (now - _dt.timedelta(hours=1)).isoformat()
        self.assertEqual(rapport.things_to_bring_up(plan, chat, today), ["周三考科目二（1 天前，你还没问过结果）"])  # 没日子的不往回复里塞
        asked = chat + [{"role": "me", "text": "科目二考过没", "created_at": now.isoformat()}]
        self.assertEqual(rapport.things_to_bring_up(plan, asked, today), [])  # 问过了就不再提
        self.assertEqual(rapport.things_to_bring_up(plan, chat, _dt.date(2027, 1, 5)), [])  # 还没到日子
        # 开场白：刚说完没回就别递话头，隔了大半天可以；之后聊过的不再提
        later = chat + [{"role": "me", "text": "早点睡", "created_at": now.isoformat()}]
        offer = lambda hours, rows: rapport.card(plan, rapport.signals(rows, now.timestamp() + hours * 3600), rows, "测试甲")["openers"]
        self.assertEqual(offer(1, later), [])
        self.assertEqual(offer(10, later), ["腊肠吃了没"])
        self.assertEqual(offer(10, later[:-1] + [{"role": "me", "text": "腊肠真香", "created_at": now.isoformat()}]), [])

    def test_65_reads_quietly_in_the_background(self) -> None:
        import time as _time
        from server import rapport

        store, live = self.server.store, self.server.live_inbox
        for who, text in (("测试甲", "你平时也爬山吗"), ("测试王经理", "合同发我"), ("测试路人", "在吗")):
            live.ingest_snapshot({"auto_generate_replies": False, "sessions": [{"contact_name": who, "latest_preview": text, "latest_role": "other", "unread_count": 1}]})
        keeper = live.rapport
        self.assertEqual(keeper._dirty, {})  # 没跟进的人，聊天不送去分析
        answer = {"who": "新认识", "step": 2, "signs": [{"k": "反问", "q": "你平时也爬山吗"}, {"k": "玩笑", "q": "你肯定爬不过我"}], "openers": ["膝盖还疼不"], "next": "约爬山"}
        asks = []
        keeper.llm = lambda s, u: (asks.append(u), answer)[1]
        # 用键盘回过 TA，以后自动跟进，不用先点一下
        self.assertEqual(live.followed_people(), [])
        live.mark_answered("测试甲", "偶尔")
        self.assertIn("测试甲", keeper._dirty)
        self.assertEqual(live.followed_people(), ["测试甲"])
        store.append_chat_messages("测试甲", [{"role": "me", "text": "偶尔"}, {"role": "other", "text": "你肯定爬不过我"}, {"role": "me", "text": "试试？"}])
        t0 = _time.time()
        keeper.touch("测试甲", t0)
        self.assertIsNone(keeper.tick(t0 + 30, sync=True))  # 还在聊，不打扰
        seen_rev = live.get_inbox()["revision"]
        self.assertEqual(keeper.tick(t0 + 50, sync=True), "测试甲")  # 头一次看得快一点
        self.assertGreater(live.get_inbox()["revision"], seen_rev)  # 看完就叫手机来取，不等下一条消息
        keeper.touch("测试乙", t0, eager=True)
        self.assertEqual(keeper.tick(t0 + 1, sync=True), "测试乙")  # 你刚点开、从没看过的人：马上看
        self.assertEqual((len(asks), store.get_rapport("测试甲")["step"]), (1, 2))
        keeper.touch("测试甲", t0 + 200)
        self.assertIsNone(keeper.tick(t0 + 400, sync=True))  # 20 分钟内不重看
        keeper.tick(t0 + 2000, sync=True)
        self.assertEqual(len(asks), 1)  # 没有新内容也不重看

        # 手机看得到：名字后面、切换名单里、状态页
        d = live.get_inbox(preferred_contact="测试甲")
        self.assertEqual((d["active_thread"]["plan"]["name"], d["active_thread"]["stage"]), ("聊得来", "聊得来"))
        rows = {c["contact_name"]: c for c in d["active_contacts"]}
        self.assertEqual((rows["测试甲"]["stage"], rows["测试王经理"]["stage"], rows["测试路人"]["stage"]), ("聊得来", "同事", ""))
        self.assertFalse(any(c["needs_relation"] for c in rows.values()))  # 老版本键盘也不会再问
        # 出候选用的就是看出来的关系
        used = []
        live.reply_generator = lambda req: (used.append(req["relationship"]), {"reply_cards": [{"id": "1", "tag": "接", "text": "好"}]})[1]
        live.ingest_snapshot({"auto_generate_replies": False, "sessions": [{"contact_name": "测试甲", "latest_preview": "周末去不", "latest_role": "other", "unread_count": 1}]})
        live.set_focus("测试甲", wait_for_replies=True)
        live.set_focus("测试王经理", wait_for_replies=True)
        live.set_focus("测试路人", wait_for_replies=True)
        self.assertEqual(used, ["聊得来", "同事", "普通熟人"])
        # 没有要回的消息、你又明确选了 TA：给开场白；没选的时候不冒出来
        with live._lock:
            live._threads["测试甲"]["messages"][-1]["role"] = live._threads["测试甲"]["latest_role"] = "me"
            live._threads["测试甲"].update(replies=[], replies_fingerprint="")
            live._active_contact, live._pinned_contact = "测试甲", None
        chosen = live.get_inbox(preferred_contact="测试甲")["active_thread"]
        self.assertEqual((chosen["replies"], chosen["reply_state"], chosen["reply_options"][0]["tag"]), (["膝盖还疼不"], "ready", "开场"))
        self.assertEqual(live.get_inbox()["active_thread"]["replies"], [])
        store.forget_contact("测试甲")
        self.assertIsNone(store.get_rapport("测试甲"))
        # 自己走表：画面不动也会按时看
        ticks = []
        keeper.tick = lambda *a, **k: ticks.append(1)
        keeper.start(every=0.01)
        _time.sleep(0.2)
        keeper.stop()
        self.assertGreater(len(ticks), 2)

    def test_61_your_correction_wins(self) -> None:
        import threading

        live, store = self.server.live_inbox, self.server.store
        asked, gate = [], threading.Event()

        def writer(req):
            asked.append(req["relationship"])
            if req["relationship"] == "普通熟人":
                gate.wait(5)  # 旧关系那一批写得慢，改完关系才写完
            return {"reply_cards": [{"id": "1", "tag": "逗", "text": f"按{req['relationship']}写的"}]}

        live.reply_generator = writer
        live.ingest_snapshot({"auto_generate_replies": False, "sessions": [
            {"contact_name": "测试甲", "latest_preview": "在吗", "latest_role": "other", "unread_count": 1},
            {"contact_name": "测试群(9)", "latest_preview": "哈哈", "latest_role": "other", "unread_count": 3},
        ]})
        live.set_focus("测试甲")  # 还没看出来是谁，先按普通熟人开写
        d = json.loads(self._req("POST", "/v1/live/relation", {"contact_name": "测试甲", "relation": "暧昧", "wait_for_replies": True})[2])
        self.assertEqual(d["active_thread"]["replies"], ["按暧昧写的"])
        self.assertEqual((d["active_thread"]["plan"]["name"], d["active_thread"]["plan"]["fixed"]), ("有意思", True))
        gate.set()
        for t in threading.enumerate():
            if t.name.startswith("goutou-live-focus"):
                t.join(5)
        self.assertEqual(live.get_inbox(preferred_contact="测试甲")["active_thread"]["replies"], ["按暧昧写的"])  # 迟到的旧批次不能盖掉
        self.assertEqual(asked[:2], ["普通熟人", "暧昧"])

        # App 推来默认关系：不盖掉你刚标的；推来明确关系：以 App 为准
        push = lambda rel: self._req("POST", "/v1/sync/push", {"dossiers": [{"person_id": "p1", "name": "测试甲", "relationship": rel}]})
        push("普通熟人")
        self.assertEqual(live.dossier_of("测试甲")["relationship"], "暧昧")
        push("恋爱")
        self.assertEqual((live.dossier_of("测试甲")["relationship"], store.get_phone_relation("测试甲")), ("恋爱", ""))
        # 交还给军师：App 还没收到、又推来一次旧标签，也不算数；之后你在 App 里改成别的才算
        store.save_rapport("测试甲", {"who": "朋友", "step": 0, "signs": {}})
        before = list(asked)
        live.set_relation("测试甲", "自动判断", wait_for_replies=True)
        self.assertEqual(asked[len(before):], ["朋友"])
        push("恋爱")
        self.assertEqual(live.dossier_for_reply("测试甲")["relationship"], "朋友")
        push("同事")
        self.assertEqual(live.dossier_for_reply("测试甲")["relationship"], "同事")
        store.forget_contact("测试甲")
        self.assertEqual(store.get_phone_relation("测试甲"), "")
        self.assertFalse(live.set_relation("没这个人", "暧昧")["ok"])
        self.assertNotIn("plan", live.get_inbox(preferred_contact="测试群")["active_thread"])  # 群没有这一栏

    def test_66_real_time_of_each_message(self) -> None:
        import datetime as _dt
        import time as _time
        from server.live_inbox import parse_chat_time, stamp_messages
        from server.wechat_companion import convert_raw_uia_probe

        now = _dt.datetime(2027, 1, 2, 10, 30).timestamp()  # 周六
        at = lambda label: _dt.datetime.fromtimestamp(parse_chat_time(label, now)).strftime("%m-%d %H:%M")
        self.assertEqual([at(x) for x in ("09:05", "21:30", "昨天 21:30", "星期三 08:05", "周六 08:05", "12月28日 21:30", "2026年12月28日 21:30", "晚上 9:20")],
                         ["01-02 09:05", "01-01 21:30", "01-01 21:30", "12-30 08:05", "12-26 08:05", "12-28 21:30", "12-28 21:30", "01-01 21:20"])
        self.assertEqual([parse_chat_time(x, now) for x in ("在吗", "25:00", "", None)], [None] * 4)
        stamped = stamp_messages([{"role": "other", "text": "早", "time_label": "昨天 08:00"}, {"role": "me", "text": "早", "time_label": "10:29"}], now)
        self.assertTrue(stamped[0]["created_at"].startswith("2027-01-01" if _time.timezone <= 0 else ""))
        self.assertEqual(stamped[1], {"role": "me", "text": "早"})  # 刚说的，按看到的时刻算

        # 新加的人：微信窗口里写着哪天加的、每句哪天说的
        day = lambda n: (_dt.datetime.now() - _dt.timedelta(days=n)).strftime("%m月%d日").lstrip("0").replace("月0", "月")
        lines = [{"text": t, "x": x, "y": y, "w": w, "h": 14, "is_green": green} for t, x, y, w, green in (
            ("测试新人", 110, 100, 60, False), ("10:01", 290, 100, 34, False), ("几点", 110, 124, 40, False),
            ("测试丁", 110, 164, 60, False), ("10:00", 290, 164, 34, False), ("你好", 110, 188, 40, False),
            ("测试新人", 360, 20, 80, False),
            (f"{day(2)} 09:10", 620, 100, 90, False), ("已添加测试新人，现在可以开始聊天了", 560, 130, 220, False),
            ("哈喽", 900, 170, 40, True), ("你好呀", 380, 210, 50, False),
            (f"{day(1)} 20:00", 620, 260, 90, False), ("周末爬山吗", 380, 300, 80, False),
        )]
        snap = convert_raw_uia_probe({"status": "ok", "ocr_windows": [{"width": 1000, "height": 800, "div_x": 340, "input_y": 600, "is_foreground": True, "lines": lines}]})
        chat = snap["open_chats"][0]
        self.assertEqual([m["text"] for m in chat["messages"]], ["哈喽", "你好呀", "周末爬山吗"])
        self.assertEqual(chat["added_label"], f"{day(2)} 09:10")
        live, store = self.server.live_inbox, self.server.store
        live.ingest_snapshot({**snap, "auto_generate_replies": False})
        rows = store.list_recent_messages("测试新人")
        self.assertEqual(len({r["created_at"][:13] for r in rows}), 2)  # 前天两句、昨天一句
        plan = live.get_inbox(preferred_contact="测试新人")["active_thread"]["plan"]
        self.assertEqual((plan["name"], plan["since"]), ("刚认识", "认识第 3 天"))
        self.assertEqual(live.dossier_for_reply("测试新人")["relationship"], "刚认识")

    def test_59_phone_reads_the_same_voice_rules(self) -> None:
        from server import voice

        exported = json.loads((Path(__file__).resolve().parent.parent / "Shared" / "Voice" / "voice.json").read_text(encoding="utf-8"))
        self.assertEqual(exported, json.loads(json.dumps(voice.export())), "改了 voice.py 要重新跑 python tools/export-voice.py")

    def test_60_examples_do_not_leak_into_exams(self) -> None:
        from server import voice

        folder = Path(__file__).resolve().parent / "evals"
        papers = [m["text"] for c in json.loads((folder / "eval_cases.json").read_text(encoding="utf-8")) for m in c["messages"]]
        for name in ("dev_voice.json", "check_voice.json"):
            papers += [m[1] for c in json.loads((folder / name).read_text(encoding="utf-8")) for m in c["messages"] if m[0] != "gap"]
        papers = [voice._plain(t) for t in papers]
        for text in map(voice._plain, voice.shot_texts()):
            if len(text) >= 4 and len(set(text)) > 1:  # 「哈哈哈哈」谁都会发，不算撞题
                worst = max(voice._shared_run(text, p) for p in papers)
                self.assertFalse(worst >= 5 or (worst >= 4 and worst >= 0.7 * len(text)), text)

    def test_55_old_messages_are_not_new_after_reopening(self) -> None:
        import datetime as _dt
        import time as _time
        from server.live_inbox import parse_list_time

        now = _dt.datetime(2027, 1, 2, 10, 30, 20).timestamp()
        ago = lambda label: round((now - parse_list_time(label, now)) / 60)
        self.assertEqual([ago(x) for x in ("10:30", "10:00", "8：15", "昨天 22:00", "", "刚刚", "看不懂")], [-1, 29, 134, 749, 0, 0, 0])
        self.assertEqual([ago(x) for x in ("昨天", "星期三", "12/20", "1月1日")], [2880] * 4)
        self.assertEqual(ago("23:58"), 631)

        live = self.server.live_inbox
        for name in ("测试甲", "测试乙"):
            self.server.store.upsert_dossier({"person_id": name, "name": name})
        live._active_contact = "早就不在名单里的人"
        clock = _dt.datetime.now().strftime("%H:%M")
        live.ingest_snapshot({"auto_generate_replies": False, "sessions": [
            {"contact_name": "测试甲", "latest_preview": "在吗", "latest_role": "other", "unread_count": 1, "time_label": clock},
            {"contact_name": "测试乙", "latest_preview": "昨天的话", "latest_role": "other", "unread_count": 0, "time_label": "昨天"},
        ]})
        d = live.get_inbox()
        self.assertEqual((d["active_contact"], d["contact_certain"]), ("测试甲", True))  # 乙那条是旧的，不算在等
        live._active_contact = "早就不在名单里的人"
        live._threads["测试乙"].update(last_activity_ts=_time.time(), unread_count=1)
        d = live.get_inbox()
        self.assertFalse(d["contact_certain"])
        self.assertEqual(len(d["suggested_contacts"]), 2)

    def test_54_same_name_people_are_never_mixed(self) -> None:
        from server.wechat_companion import convert_raw_uia_probe

        lines = []
        for i, (name, text) in enumerate((("测试丙", "在吗"), ("测试丙", "还钱"), ("测试丁", "你好"))):
            y = 100 + i * 64
            lines += [
                {"text": name, "x": 110, "y": y, "w": 60, "h": 16},
                {"text": f"10:0{i}", "x": 290, "y": y, "w": 34, "h": 12},
                {"text": text, "x": 110, "y": y + 24, "w": 40, "h": 14},
            ]
        snap = convert_raw_uia_probe({"status": "ok", "ocr_windows": [
            {"width": 1000, "height": 800, "div_x": 340, "input_y": 600, "lines": lines}
        ]})
        self.assertEqual(snap["duplicate_names"], ["测试丙"])
        self.assertIn("改个备注", snap["companion_status"]["detail"])
        self.server.live_inbox.ingest_snapshot({**snap, "auto_generate_replies": False})
        self.assertEqual(list(self.server.live_inbox._threads), ["测试丁"])

    def test_52_plain_talk_becomes_memories(self) -> None:
        import datetime as _dt
        from server.memory_notes import build_prompt, parse_notes

        today = _dt.date(2027, 1, 2)
        self.assertIn("下周三=2027-01-06", build_prompt("下周三他生日", "测试甲", today)[1])
        said = "测试甲是我大学室友，不吃香菜，最近在考研别老约他，下周三他生日。我这周加班"
        answer = {"items": [
            {"content": "大学室友", "about": "them", "category": "关系", "expires": ""},
            {"content": "不吃香菜", "about": "them", "category": "偏好", "expires": "随便写的"},
            {"content": "最近在考研，别老约他", "about": "them", "category": "不存在的分类", "expires": "2027-02-01"},
            {"content": "1月6日生日", "about": "them", "category": "事件", "expires": ""},
            {"content": "这周加班", "about": "me", "category": "近况", "expires": "2027-01-04"},
            {"content": "喜欢喝冰美式咖啡", "about": "them", "category": "偏好", "expires": ""},
            {"content": "大学室友", "about": "them", "category": "关系", "expires": ""},
            {"content": "最近考研", "about": "them", "category": "近况", "expires": "2026-12-01"},
            "坏数据",
        ]}
        got = parse_notes(said, "测试甲", lambda *_: (answer, "", ""), today)["items"]
        self.assertEqual([i["content"] for i in got], ["大学室友", "不吃香菜", "最近在考研，别老约他", "1月6日生日", "这周加班"])
        self.assertEqual([i["category"] for i in got], ["关系", "偏好", "事实", "事件", "近况"])
        self.assertEqual([i["expires"] for i in got], ["", "", "2027-02-01", "", "2027-01-04"])
        self.assertEqual([i["about"] for i in got].count("me"), 1)
        self.assertEqual(parse_notes(said, "", lambda *_: (None, "timeout", "超时"), today), {"ok": False, "error": "超时"})
        self.assertFalse(parse_notes(" ", "", lambda *_: (answer, "", ""), today)["ok"])
        # 接口：没配模型时说实话，不假装整理好了
        d = json.loads(self._req("POST", "/v1/memory/parse", {"text": said, "person_name": "测试甲"})[2])
        self.assertFalse(d["ok"])
        store = self.server.store
        self.assertEqual(store.list_dossiers(), [])
        self.assertEqual(store.list_phone_notes("测试甲"), [])  # 只是预览，不落库
        # 键盘「记一条」：拆不出来也先存原话，下一次出候选就用得上；过期的不再用
        self._req("POST", "/v1/memory/parse", {"text": "测试甲对芒果过敏", "person_name": "测试甲", "save": True})
        store.add_phone_notes("测试甲", [
            {"content": "手头紧", "about": "me", "expires": "2999-01-01"},
            {"content": "早就过去的事", "about": "them", "expires": "2020-01-01"},
        ])
        self.assertEqual(store.list_phone_notes("测试甲"), ["用户自己：手头紧", "测试甲对芒果过敏"])
        self.assertEqual(store.list_phone_notes("测试乙"), [])
        seen = []

        def fake(system, user, *_a, **_k):
            seen.append(system + user)
            return {"replies": [{"text": "那家店我看看"}, {"text": "你定地方"}, {"text": "周六可以"}]}

        engine = self.server.reply_engine.__class__(store, lambda *_: None, llm_json_fn=fake, fast_model="m")
        engine.generate("测试甲", [{"role": "other", "text": "去吃甜品不"}])
        self.assertIn("芒果过敏", seen[0])
        # App 推来档案后以档案为准；删人时也一起清掉
        self._req("POST", "/v1/sync/push", {"dossiers": [{"person_id": "p1", "name": "测试甲", "facts": ["对芒果过敏"]}]})
        self.assertEqual(store.list_phone_notes("测试甲"), [])
        store.add_phone_notes("测试甲", [{"content": "x1", "about": "them"}])
        store.forget_contact("测试甲")
        self.assertEqual(store.list_phone_notes("测试甲"), [])


if __name__ == "__main__":
    unittest.main()
