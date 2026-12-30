"""Unit & integration tests for Goutou Brain Server v5.0.7 (zero external deps)."""

from __future__ import annotations

import json
import tempfile
import unittest
import urllib.error
import urllib.request
from pathlib import Path

from server.goutou_brain_server import GoutouBrainServer, violates_hard_constraints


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
        self.assertEqual(data["version"], "5.0.7")
        self.assertGreaterEqual(data["mcp_tool_count"], 5)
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


if __name__ == "__main__":
    unittest.main()
