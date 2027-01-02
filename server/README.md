# Goutou Brain Server · 狗头军师私有大脑后端（v5.0.7）

纯 Python 3.9+ 标准库实现，**零第三方 pip 依赖**，开箱即跑，可选接在你的 Windows 电脑、Mac 或个人云服务器上，把 iPhone 端键盘与主 App 升级为「端云协同满血作战智能体」（断开时 iPhone 端无感秒回本地引擎，绝不卡死）。

## 核心能力

1. **真并发 3 专家辩论 + SSE 实时流（`/v1/agent/debate` & `/v1/agent/stream`）**：
   - `ThreadPoolExecutor` 并发拉起 **🎯 理性操盘手 + 🫀 情绪共鸣师 + 🎭 数字孪生挑刺 + 🔌 MCP 真实外部工具**，最后必过不可绕过的确定性硬约束防火墙（不吃辣 / 乳糖不耐受 / 海鲜 / 过敏源等）。
2. **标准 MCP JSON-RPC 2.0 工具协议（`/v1/mcp/rpc`）**：
   - 内置 5 个实用工具：`mcp.weather`（Open-Meteo 实时天气）、`mcp.baike_search`（中文百科）、`mcp.amap_poi`（高德餐厅/地点避雷检索，配 `AMAP_API_KEY` 走实时接口）、`mcp.web_fetch`（安全网页摘要）、`mcp.calendar_conflict`（本地日程冲突检测）。
   - 支持在 `server/data/mcp_servers.json` 中挂载外部标准 stdio MCP 服务。
3. **24/7 睡眠记忆压缩器（Dream Daemon）+ SQLite & `GoutouOS/` Markdown 镜像（`/v1/sync/push` `/v1/sync/pull` `/v1/dream/compact`）**：
   - 自动消除新旧搬家/跳槽矛盾与重复事实，压缩前自动保存可撤回快照。
4. **PC 端大屏作战控制台 Web IDE（`GET /`）**：
   - 打开浏览器即可实时观看 SSE 专家辩论流、全盘主动雷达、因果策略胜率榜，并直接调试 MCP 工具。

## 30 秒启动指南

### Windows（PowerShell）

```powershell
# 可选：配置你自己的 OpenAI 兼容模型与访问令牌
$env:GOUTOU_BRAIN_TOKEN = "your-secret-token"
$env:LLM_BASE_URL = "https://api.example.com/v1"
$env:LLM_API_KEY = "sk-your-key"
$env:FAST_MODEL = "fast-model-name"
$env:DEEP_MODEL = "deep-model-name"
# 可选：高德 Web 服务 Key（解锁真实餐厅 POI 避雷）
# $env:AMAP_API_KEY = "your-amap-key"

.\server\start_server.ps1 -Port 8765
```

### macOS / Linux

```bash
GOUTOU_BRAIN_TOKEN="your-secret-token" python3 server/goutou_brain_server.py --host 0.0.0.0 --port 8765
```

### 在 iPhone 上连接

1. 启动后在电脑浏览器访问 `http://127.0.0.1:8765/` 验证作战控制台；
2. iPhone 与电脑同处一个 Wi-Fi（或通过 Tailscale/ZeroTier 组网）；
3. 打开狗头军师主 App → `设置` → `模型与接口配置` → **Goutou OS Ultra · 三脑分流与私有大脑后端**：
   - 填入私有大脑地址：`http://<电脑局域网IP或域名>:8765`
   - 填入访问令牌（存放在 iOS Keychain 中，不落盘明文）
   - 点「测试私有大脑连通与 MCP 工具」看到绿灯即完成联机。

## 看懂对方发来的图（可选，推荐装）

图片只在这台电脑上看，不上传、不落盘。约 3.3 GB，有显卡约 1 秒一张，没有就用 CPU（约 5 秒）。用到才启动，闲 3 分钟自己退出。

```powershell
python server/picture_reader.py --install   # 断了再跑一次会接着下
python server/picture_reader.py             # 看装好没有
```

没装也能用：军师会知道自己看不到那张图，不会装懂。读电脑微信窗口还需要 `pip install rapidocr-onnxruntime`。

## 运行自检单元测试

```bash
python3 -m unittest discover -s server -p "test_*.py" -v
```
