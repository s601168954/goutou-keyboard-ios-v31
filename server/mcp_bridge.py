"""Goutou OS Ultra · MCP (Model Context Protocol, JSON-RPC 2.0) Tool Bridge.

Pure Python 3 standard library implementation (zero external pip dependencies).
Supports:
- Standard JSON-RPC 2.0 `initialize`, `tools/list`, and `tools/call` dispatch
- 5 built-in real-world tools (weather, baike, amap POI, web fetch, calendar conflict)
- Optional external stdio MCP servers declared in `mcp_servers.json`
"""

from __future__ import annotations

import datetime as _dt
import html
import ipaddress
import json
import os
import re
import socket
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

try:
    from server.code_sandbox import run_python_sandbox
except ImportError:
    from code_sandbox import run_python_sandbox

CITY_COORDS: Dict[str, Tuple[float, float]] = {
    "北京": (39.9042, 116.4074),
    "上海": (31.2304, 121.4737),
    "广州": (23.1291, 113.2644),
    "深圳": (22.5431, 114.0579),
    "杭州": (30.2741, 120.1551),
    "成都": (30.5728, 104.0668),
    "重庆": (29.5630, 106.5516),
    "南京": (32.0603, 118.7969),
    "武汉": (30.5928, 114.3055),
    "西安": (34.3416, 108.9398),
    "苏州": (31.2989, 120.5853),
    "天津": (39.0842, 117.2009),
    "长沙": (28.2282, 112.9388),
    "郑州": (34.7466, 113.6253),
    "青岛": (36.0671, 120.3826),
    "厦门": (24.4798, 118.0894),
    "宁波": (29.8683, 121.5440),
    "合肥": (31.8206, 117.2272),
    "福州": (26.0745, 119.2965),
    "沈阳": (41.8057, 123.4315),
    "大连": (38.9140, 121.6147),
    "哈尔滨": (45.8038, 126.5349),
    "济南": (36.6512, 117.1201),
    "昆明": (25.0389, 102.7183),
    "无锡": (31.4912, 120.3119),
    "珠海": (22.2710, 113.5767),
    "香港": (22.3193, 114.1694),
    "台北": (25.0330, 121.5654),
}

WMO_DESC: Dict[int, str] = {
    0: "晴",
    1: "大部晴朗",
    2: "多云",
    3: "阴",
    45: "雾",
    48: "冻雾",
    51: "毛毛雨",
    53: "小雨",
    55: "中雨",
    61: "小雨",
    63: "中雨",
    65: "大雨",
    71: "小雪",
    73: "中雪",
    75: "大雪",
    80: "阵雨",
    81: "强阵雨",
    95: "雷阵雨",
}


def _is_disallowed_ip(ip_obj: Any) -> bool:
    if isinstance(ip_obj, ipaddress.IPv6Address) and ip_obj.ipv4_mapped is not None:
        if _is_disallowed_ip(ip_obj.ipv4_mapped):
            return True
    return bool(
        ip_obj.is_private
        or ip_obj.is_loopback
        or ip_obj.is_link_local
        or ip_obj.is_multicast
        or ip_obj.is_reserved
        or ip_obj.is_unspecified
    )


def _parse_obfuscated_ip(host: str) -> Optional[Any]:
    clean = host.strip().strip("[]")
    if not clean:
        return None
    try:
        return ipaddress.ip_address(clean)
    except ValueError:
        pass
    # Catch integer / hex / octal IPv4 forms such as 2130706433 or 0x7f000001
    try:
        if clean.isdigit():
            val = int(clean, 10)
            if 0 <= val <= 0xFFFFFFFF:
                return ipaddress.IPv4Address(val)
        if clean.lower().startswith("0x"):
            val = int(clean, 16)
            if 0 <= val <= 0xFFFFFFFF:
                return ipaddress.IPv4Address(val)
        packed = socket.inet_aton(clean)
        return ipaddress.IPv4Address(packed)
    except Exception:
        return None


def _validate_public_http_url(url: str, resolve_dns: bool = True) -> Tuple[bool, str]:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return False, "仅允许合法 http/https 公开网址"
    host = (parsed.hostname or "").strip().lower().rstrip(".")
    if not host:
        return False, "缺少有效主机名"
    if host in ("localhost", "ip6-localhost", "metadata.google.internal") or host.endswith((".localhost", ".local", ".internal")):
        return False, "已拦截本机/内网保留地址抓取"

    direct_ip = _parse_obfuscated_ip(host)
    if direct_ip is not None:
        if _is_disallowed_ip(direct_ip):
            return False, f"已拦截本机/内网保留 IP 抓取 ({direct_ip})"
        return True, ""

    if resolve_dns:
        port = parsed.port or (443 if parsed.scheme == "https" else 80)
        try:
            infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
        except Exception:
            return False, "域名解析失败，已拒绝抓取"
        for info in infos:
            addr = info[4][0]
            try:
                ip_obj = ipaddress.ip_address(addr.split("%", 1)[0])
            except ValueError:
                return False, "已拦截异常解析地址"
            if _is_disallowed_ip(ip_obj):
                return False, f"已拦截解析到内网/保留网段的域名 ({ip_obj})"
    return True, ""


class _SafeRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        ok, err = _validate_public_http_url(newurl, resolve_dns=True)
        if not ok:
            raise urllib.error.URLError(err)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def _http_get_json(url: str, timeout: float = 5.0) -> Optional[Dict[str, Any]]:
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "GoutouBrainServer/5.0.10 (+local-mcp)"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            data = json.loads(raw)
            return data if isinstance(data, dict) else None
    except Exception:
        return None


def _http_get_text(url: str, timeout: float = 5.0, max_bytes: int = 120_000) -> Optional[str]:
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "GoutouBrainServer/5.0.10 (+local-mcp)"},
    )
    opener = urllib.request.build_opener(_SafeRedirectHandler())
    try:
        with opener.open(req, timeout=timeout) as resp:
            final_url = resp.geturl()
            ok, _ = _validate_public_http_url(final_url, resolve_dns=False)
            if not ok:
                return None
            raw = resp.read(max_bytes)
            return raw.decode("utf-8", errors="replace")
    except Exception:
        return None


def _strip_html(raw_html: str, max_chars: int = 1200) -> str:
    cleaned = re.sub(r"(?is)<(script|style|noscript)[^>]*>.*?</\1>", " ", raw_html)
    cleaned = re.sub(r"(?s)<[^>]+>", " ", cleaned)
    cleaned = html.unescape(cleaned)
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    return cleaned[:max_chars]


class MCPToolRegistry:
    """MCP JSON-RPC 2.0 tool registry with built-in tools & optional external stdio bridge."""

    def __init__(self, data_dir: Path, allow_network: bool = True) -> None:
        self.data_dir = Path(data_dir)
        self.allow_network = allow_network
        self._tools: Dict[str, Dict[str, Any]] = {}
        self._handlers: Dict[str, Callable[[Dict[str, Any]], Dict[str, Any]]] = {}
        self._external_servers: Dict[str, Dict[str, Any]] = {}
        self._register_builtin_tools()
        self._load_external_mcp_config()

    def register(
        self,
        name: str,
        description: str,
        input_schema: Dict[str, Any],
        handler: Callable[[Dict[str, Any]], Dict[str, Any]],
    ) -> None:
        self._tools[name] = {
            "name": name,
            "description": description,
            "inputSchema": input_schema,
        }
        self._handlers[name] = handler

    def unregister(self, name: str) -> None:
        self._tools.pop(name, None)
        self._handlers.pop(name, None)

    def list_tools(self) -> List[Dict[str, Any]]:
        tools = list(self._tools.values())
        for srv_name, cfg in self._external_servers.items():
            for t in cfg.get("tools", []):
                tools.append(
                    {
                        "name": f"ext.{srv_name}.{t['name']}",
                        "description": t.get("description", f"External MCP tool from {srv_name}"),
                        "inputSchema": t.get("inputSchema", {"type": "object", "properties": {}}),
                    }
                )
        return tools

    def call_tool(self, name: str, arguments: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
        args = arguments if isinstance(arguments, dict) else {}
        if name in self._handlers:
            try:
                result = self._handlers[name](args)
                return {
                    "content": [{"type": "text", "text": json.dumps(result, ensure_ascii=False)}],
                    "structuredContent": result,
                    "isError": False,
                }
            except Exception as exc:
                return {
                    "content": [{"type": "text", "text": f"Tool {name} failed: {exc}"}],
                    "isError": True,
                }

        if name.startswith("ext."):
            parts = name.split(".", 2)
            if len(parts) == 3 and parts[1] in self._external_servers:
                return self._invoke_external_stdio(parts[1], parts[2], args)

        return {
            "content": [{"type": "text", "text": f"Unknown MCP tool: {name}"}],
            "isError": True,
        }

    def handle_jsonrpc(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        rpc_id = payload.get("id")
        method = str(payload.get("method", ""))
        params = payload.get("params") if isinstance(payload.get("params"), dict) else {}

        if method == "initialize":
            return {
                "jsonrpc": "2.0",
                "id": rpc_id,
                "result": {
                    "protocolVersion": "2024-11-05",
                    "serverInfo": {"name": "goutou-brain-mcp", "version": "5.0.10"},
                    "capabilities": {"tools": {"listChanged": True}},
                },
            }

        if method == "tools/list":
            return {
                "jsonrpc": "2.0",
                "id": rpc_id,
                "result": {"tools": self.list_tools()},
            }

        if method == "tools/call":
            tool_name = str(params.get("name", ""))
            tool_args = params.get("arguments")
            if not tool_name:
                return {
                    "jsonrpc": "2.0",
                    "id": rpc_id,
                    "error": {"code": -32602, "message": "Missing params.name"},
                }
            return {
                "jsonrpc": "2.0",
                "id": rpc_id,
                "result": self.call_tool(tool_name, tool_args),
            }

        return {
            "jsonrpc": "2.0",
            "id": rpc_id,
            "error": {"code": -32601, "message": f"Method not found: {method}"},
        }

    def _register_builtin_tools(self) -> None:
        self.register(
            name="mcp.weather",
            description="查询中国主要城市今明实时天气（Open-Meteo），用于约会/出门方案决策。",
            input_schema={
                "type": "object",
                "properties": {"city": {"type": "string", "description": "城市名，如 上海 / 北京 / 深圳"}},
                "required": ["city"],
            },
            handler=self._tool_weather,
        )
        self.register(
            name="mcp.baike_search",
            description="查询中文百科摘要（展览、电影、乐队、咖啡豆、热门梗），避免聊天接不上话。",
            input_schema={
                "type": "object",
                "properties": {"keyword": {"type": "string", "description": "关键词"}},
                "required": ["keyword"],
            },
            handler=self._tool_baike,
        )
        self.register(
            name="mcp.amap_poi",
            description="按城市+关键词+避雷条件检索真实餐厅/清吧/展览 POI（配 AMAP_API_KEY 走高德实时接口，未配则给出选址校验指引）。",
            input_schema={
                "type": "object",
                "properties": {
                    "city": {"type": "string"},
                    "keyword": {"type": "string"},
                    "avoid": {"type": "array", "items": {"type": "string"}},
                },
                "required": ["city", "keyword"],
            },
            handler=self._tool_amap_poi,
        )
        self.register(
            name="mcp.web_fetch",
            description="安全抓取公开网页正文摘要（只允许 http/https，自动剥离脚本标签），用于快速读懂对方发来的链接。",
            input_schema={
                "type": "object",
                "properties": {"url": {"type": "string"}},
                "required": ["url"],
            },
            handler=self._tool_web_fetch,
        )
        self.register(
            name="mcp.calendar_conflict",
            description="检查用户本地日程文件 calendar.json 指定日期时段是否有冲突，避免约会/会议撞车。",
            input_schema={
                "type": "object",
                "properties": {
                    "date": {"type": "string", "description": "YYYY-MM-DD，留空默认今天"},
                    "period": {"type": "string", "description": "上午/下午/晚上/全天"},
                },
            },
            handler=self._tool_calendar_conflict,
        )
        self.register(
            name="sandbox.python",
            description="在隔离 Python 沙盒中安全运行纯标准库代码（AST白名单+无密钥环境+5秒超时），支持输出 RESULT 与 SVG 柱状图。",
            input_schema={
                "type": "object",
                "properties": {
                    "code": {"type": "string", "description": "Python 源代码"},
                    "args": {"type": "object", "description": "传入 ARGS 全局变量的参数字典"},
                    "timeout": {"type": "number", "description": "超时秒数（0.5~8.0）"},
                },
                "required": ["code"],
            },
            handler=self._tool_python_sandbox,
        )

    def _tool_python_sandbox(self, args: Dict[str, Any]) -> Dict[str, Any]:
        code = str(args.get("code", ""))
        script_args = args.get("args") if isinstance(args.get("args"), dict) else {}
        timeout = float(args.get("timeout", 5.0) or 5.0)
        res = run_python_sandbox(code=code, args=script_args, timeout=timeout)
        summary = (
            json.dumps(res["result"], ensure_ascii=False)[:260]
            if res.get("ok") and res.get("result") is not None
            else (res.get("stdout") or res.get("stderr") or "执行完成").strip()[:260]
        )
        return {**res, "summary": summary}

    def _tool_weather(self, args: Dict[str, Any]) -> Dict[str, Any]:
        city_raw = str(args.get("city", "上海")).strip()
        matched_city = next((k for k in CITY_COORDS if k in city_raw), "上海")
        lat, lon = CITY_COORDS[matched_city]
        if not self.allow_network:
            return {
                "city": matched_city,
                "source": "offline-fallback",
                "summary": f"{matched_city}（离线模式）：建议优先准备室内清静备选，临行前确认是否带伞。",
            }
        url = (
            f"https://api.open-meteo.com/v1/forecast?latitude={lat}&longitude={lon}"
            "&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max"
            "&timezone=Asia%2FShanghai&forecast_days=2"
        )
        data = _http_get_json(url, timeout=5.0)
        if not data:
            return {
                "city": matched_city,
                "source": "fallback",
                "summary": f"{matched_city} 实时天气接口暂不可达，建议同时备好室内与室外两套方案。",
            }
        cur = data.get("current", {})
        daily = data.get("daily", {})
        temp = cur.get("temperature_2m")
        code = int(cur.get("weather_code", 0) or 0)
        cond = WMO_DESC.get(code, "多云")
        rain_probs = daily.get("precipitation_probability_max") or [0, 0]
        max_temps = daily.get("temperature_2m_max") or [temp, temp]
        min_temps = daily.get("temperature_2m_min") or [temp, temp]
        rain_today = rain_probs[0] if len(rain_probs) > 0 else 0
        rain_tomorrow = rain_probs[1] if len(rain_probs) > 1 else rain_today
        advice = "有降水概率，优先室内清静去处并提醒带伞" if max(rain_today, rain_tomorrow) >= 40 else "天气舒适，室内外步行约会皆宜"
        return {
            "city": matched_city,
            "source": "open-meteo",
            "current_temp_c": temp,
            "condition": cond,
            "today_range_c": [min_temps[0], max_temps[0]] if min_temps and max_temps else [],
            "rain_prob_today": rain_today,
            "rain_prob_tomorrow": rain_tomorrow,
            "summary": f"{matched_city}当前{cond} {temp}°C，今日降水概率{rain_today}%、明日{rain_tomorrow}%；{advice}。",
        }

    def _tool_baike(self, args: Dict[str, Any]) -> Dict[str, Any]:
        kw = str(args.get("keyword", "")).strip()
        if not kw:
            return {"keyword": "", "summary": "未提供查询关键词。"}
        if not self.allow_network:
            return {"keyword": kw, "source": "offline", "summary": f"离线模式暂未联网检索「{kw}」，可自然顺着对方兴趣追问最打动 TA 的点。"}
        encoded = urllib.parse.quote(kw)
        url = f"https://baike.baidu.com/api/openapi/BaikeLemmaCardApi?scope=103&format=json&appid=379020&bk_key={encoded}&bk_length=260"
        data = _http_get_json(url, timeout=5.0)
        abstract = str((data or {}).get("abstract", "")).strip()
        if abstract:
            return {"keyword": kw, "source": "baidu-baike", "summary": abstract[:260]}
        return {"keyword": kw, "source": "fallback", "summary": f"未查到「{kw}」的精确百科词条，建议自然好奇追问对方最喜欢哪一部分。"}

    def _tool_amap_poi(self, args: Dict[str, Any]) -> Dict[str, Any]:
        city = str(args.get("city", "上海")).strip() or "上海"
        keyword = str(args.get("keyword", "安静餐厅")).strip() or "安静餐厅"
        avoid = [str(x).strip() for x in (args.get("avoid") or []) if str(x).strip()]
        amap_key = os.environ.get("AMAP_API_KEY", "").strip()

        if amap_key and self.allow_network:
            qs = urllib.parse.urlencode(
                {
                    "key": amap_key,
                    "keywords": keyword,
                    "city": city,
                    "offset": 6,
                    "page": 1,
                    "extensions": "base",
                }
            )
            data = _http_get_json(f"https://restapi.amap.com/v3/place/text?{qs}", timeout=5.0)
            pois = (data or {}).get("pois") or []
            filtered: List[Dict[str, str]] = []
            for p in pois:
                name = str(p.get("name", ""))
                ptype = str(p.get("type", ""))
                joined = f"{name} {ptype}"
                if any(bad in joined for bad in avoid):
                    continue
                filtered.append(
                    {
                        "name": name,
                        "address": str(p.get("address", "")),
                        "area": str(p.get("adname", "")),
                        "type": ptype,
                    }
                )
            if filtered:
                return {
                    "city": city,
                    "keyword": keyword,
                    "avoid": avoid,
                    "source": "amap-live",
                    "pois": filtered[:4],
                    "summary": f"已在{city}筛选出 {len(filtered[:4])} 家避开{avoid or ['无']}的真实地点：{', '.join(x['name'] for x in filtered[:3])}",
                }

        avoid_hint = f"（已强制避雷：{'、'.join(avoid)}）" if avoid else ""
        return {
            "city": city,
            "keyword": keyword,
            "avoid": avoid,
            "source": "guided-local",
            "pois": [],
            "summary": f"{city}「{keyword}」选址建议{avoid_hint}：优先可提前订座、不排队、聊天不吵的 2 家备选（如配置环境变量 AMAP_API_KEY 可直连高德实时拉取真实店名与评分）。",
        }

    def _tool_web_fetch(self, args: Dict[str, Any]) -> Dict[str, Any]:
        url = str(args.get("url", "")).strip()
        ok, err = _validate_public_http_url(url, resolve_dns=self.allow_network)
        if not ok:
            return {"url": url, "error": err}
        if not self.allow_network:
            return {"url": url, "source": "offline", "summary": "离线模式未发起外网抓取"}
        raw = _http_get_text(url, timeout=5.0)
        if not raw:
            return {"url": url, "error": "网页读取超时或不可达"}
        title_m = re.search(r"(?is)<title[^>]*>(.*?)</title>", raw)
        title = _strip_html(title_m.group(1), 120) if title_m else ""
        body = _strip_html(raw, 800)
        return {"url": url, "title": title, "summary": body}

    def _tool_calendar_conflict(self, args: Dict[str, Any]) -> Dict[str, Any]:
        target_date = str(args.get("date", "")).strip() or _dt.date.today().isoformat()
        period = str(args.get("period", "全天")).strip() or "全天"
        cal_path = self.data_dir / "calendar.json"
        events: List[Dict[str, Any]] = []
        if cal_path.exists():
            try:
                loaded = json.loads(cal_path.read_text(encoding="utf-8"))
                if isinstance(loaded, list):
                    events = [e for e in loaded if isinstance(e, dict)]
            except Exception:
                events = []

        conflicts = [
            e
            for e in events
            if str(e.get("date", "")) == target_date
            and (period == "全天" or str(e.get("period", "全天")) in (period, "全天"))
        ]
        if conflicts:
            titles = "、".join(str(c.get("title", "日程")) for c in conflicts)
            return {
                "date": target_date,
                "period": period,
                "has_conflict": True,
                "conflicts": conflicts,
                "summary": f"{target_date}（{period}）存在日程冲突：{titles}，建议错开该时段。",
            }
        return {
            "date": target_date,
            "period": period,
            "has_conflict": False,
            "conflicts": [],
            "summary": f"{target_date}（{period}）本地日程空闲，可直接确认约定。",
        }

    def _load_external_mcp_config(self) -> None:
        cfg_path = self.data_dir / "mcp_servers.json"
        if not cfg_path.exists():
            return
        try:
            raw = json.loads(cfg_path.read_text(encoding="utf-8"))
            servers = raw.get("mcpServers", {}) if isinstance(raw, dict) else {}
            for name, spec in servers.items():
                if isinstance(spec, dict) and isinstance(spec.get("command"), str):
                    self._external_servers[str(name)] = spec
        except Exception:
            pass

    def _invoke_external_stdio(self, server_name: str, tool_name: str, arguments: Dict[str, Any]) -> Dict[str, Any]:
        spec = self._external_servers.get(server_name)
        if not spec:
            return {"content": [{"type": "text", "text": f"Unknown external server: {server_name}"}], "isError": True}
        cmd = [spec["command"]] + [str(a) for a in spec.get("args", [])]
        req_line = json.dumps(
            {
                "jsonrpc": "2.0",
                "id": 1,
                "method": "tools/call",
                "params": {"name": tool_name, "arguments": arguments},
            },
            ensure_ascii=False,
        )
        try:
            proc = subprocess.run(
                cmd,
                input=(req_line + "\n").encode("utf-8"),
                capture_output=True,
                timeout=12,
                check=False,
            )
            for line in proc.stdout.decode("utf-8", errors="replace").splitlines():
                line = line.strip()
                if line.startswith("{"):
                    parsed = json.loads(line)
                    if "result" in parsed:
                        return parsed["result"]
            return {"content": [{"type": "text", "text": "External MCP server returned no JSON-RPC result"}], "isError": True}
        except Exception as exc:
            return {"content": [{"type": "text", "text": f"External MCP call failed: {exc}"}], "isError": True}
