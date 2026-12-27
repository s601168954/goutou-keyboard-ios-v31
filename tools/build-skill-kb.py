#!/usr/bin/env python3
"""
Bundle upstream shengjidaguai-china/goutoujunshi (43 reference guides + routing tags)
into App/Resources/SkillKB/goutou-skill-kb.json and Keyboard/Resources/SkillKB/goutou-skill-kb.json.
"""
import json
import pathlib
import re

UPSTREAM = pathlib.Path(
    r"C:\Users\Administrator\.t3\scratch\2026-12-26-https-github-com-wennnjieee-goutou-2cce249f\goutoujunshi_upstream\goutoujunshi-main\references"
)
REPO = pathlib.Path(
    r"C:\Users\Administrator\.t3\scratch\2026-12-26-https-github-com-wennnjieee-goutou-2cce249f\repo"
)

KEYWORD_MAP = {
    "实战话术编排器": ["怎么回", "回复", "开场", "邀约", "约会", "演练", "分支", "下一句", "冷场", "已读不回"],
    "场景感、松弛感与社交校准": ["松弛", "调情", "幽默", "现场", "接话", "紧张", "尴尬", "尬聊", "暧昧"],
    "20-经典社交体系": ["冷读", "自然流", "蓝图", "blueprint", "mystery", "吸引", "框架", "推拉"],
    "自然流、内在状态与结构化互动": ["自然流", "内在状态", "框架", "吸引", "自信", "心态"],
    "05-PUA操控与伦理替代": ["pua", "操控", "打压", "贬低", "服从", "煤气灯", "推拉", "忽冷忽热", "冷暴力", "画饼"],
    "09-在线约会与数字关系": ["网聊", "微信", "截图", "网恋", "探探", "soul", "诈骗", "借钱", "不回消息", "轮回"],
    "主动表达、第一次见面与自然接触": ["第一次见面", "见面", "奔现", "牵手", "表白", "主动", "约出来", "线下"],
    "关系投入失衡": ["冷淡", "敷衍", "不主动", "投入失衡", "备胎", "舔狗", "吊着", "退出", "放弃", "单方面", "拉扯"],
    "03-依恋理论与情绪调节": ["依恋", "焦虑", "回避", "安全感", "患得患失", "粘人", "内耗", "控制不住"],
    "04-MBTI人格与匹配": ["mbti", "infj", "intj", "enfp", "infp", "entp", "istj", "isfj", "性格", "人格"],
    "07-沟通冲突与修复": ["吵架", "冲突", "道歉", "哄", "生气", "冷战", "误会", "修复", "拉黑"],
    "万能吵架技巧": ["吵架", "反击", "生气", "争执", "讲理", "委屈", "阴阳怪气"],
    "08-同意边界性与亲密": ["边界", "同意", "亲密", "过夜", "进展", "拒绝", "越界", "身体"],
    "11-婚姻家庭与生命周期": ["结婚", "婚姻", "彩礼", "见家长", "同居", "异地", "长期关系"],
    "12-金钱家务育儿与双方家庭": ["钱", "AA", "花钱", "家务", "父母", "婆媳", "买单", "礼物"],
    "15-分手背叛与关系修复": ["分手", "前任", "复合", "出轨", "背叛", "劈腿", "绿", "挽回", "断联"],
    "17-中国法律安全与危机转介": ["家暴", "跟踪", "威胁", "勒索", "报警", "隐私", "威胁", "自伤", "伤害", "骚扰"],
    "万能夸人的话术技巧": ["夸", "赞美", "好看", "照片", "朋友圈", "欣赏", "拍马屁"],
    "为他人提供情绪价值": ["难过", "累", "加班", "哭", "压力", "安慰", "情绪价值", "倾诉", "烦", "崩"],
    "化解尴尬": ["尴尬", "说错话", "冷场", "救场", "社死", "接不住"],
    "巧妙接话技巧": ["接话", "话题", "没话聊", "干巴巴", "哦", "嗯", "哈哈"],
    "废话文学回复指南": ["废话", "敷衍", "哈哈", "在干嘛", "吃了吗", "逗", "玩笑"],
    "托人办事的高效话术指南": ["帮忙", "托人", "办事", "请教", "麻烦", "借"],
    "聊天化被动为主动": ["被动", "主动", "引导", "反问", "掌控节奏", "聊下去"],
    "高情商拒绝他人": ["拒绝", "不想去", "借钱", "婉拒", "推掉", "边界", "不好意思"],
    "获得领导青睐": ["领导", "老板", "汇报", "职场", "同事", "升职", "加班", "工作"],
    "有效拓展人脉": ["人脉", "认识", "社交", "聚会", "加微信", "客户"],
    "提高气场": ["气场", "底气", "卑微", "讨好", "自卑", "自信"],
    "被孤立如何破局": ["孤立", "排挤", "合群", "小团体", "冷落"],
    "06-吸引约会与关系启动": ["心动", "暗恋", "追求", "约会", "暧昧", "喜欢", "好感"],
    "02-亲密关系心理学总论": ["亲密", "关系", "信任", "承诺", "匹配", "阶段"],
    "10-恋爱哲学": ["意义", "真爱", "孤独", "自由", "选择"],
    "16-多元关系与反刻板印象": ["多元", "同性", "开放关系", "刻板印象", "性别"],
    "18-实用练习与对话卡": ["练习", "深度问题", "话题卡", "了解彼此", "灵魂拷问"],
    "提升表达逻辑性": ["逻辑", "表达", "说不清", "条理", "沟通"],
    "长期记忆与关系档案": ["记忆", "档案", "记住", "背景", "画像"],
}


def make_summary_and_excerpt(text: str) -> tuple[str, str]:
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    # Skip title line
    body_lines = lines[1:] if lines and lines[0].startswith("#") else lines
    summary_parts = []
    for ln in body_lines:
        clean = re.sub(r"^[#>*\-\d\.\s]+", "", ln).strip()
        if len(clean) >= 12:
            summary_parts.append(clean)
        if sum(len(x) for x in summary_parts) >= 95:
            break
    summary = " ".join(summary_parts)[:110]

    # Prompt-ready condensed excerpt (~550 chars): keep headings + key bullets
    picked = []
    total = 0
    for ln in body_lines:
        if ln.startswith("|") and "---" in ln:
            continue
        compact = re.sub(r"\s+", " ", ln)
        if len(compact) > 180:
            compact = compact[:178] + "…"
        picked.append(compact)
        total += len(compact) + 1
        if total >= 580:
            break
    return summary, "\n".join(picked)


def main():
    docs = []
    for cat_key, cat_label in [("practical", "实战指南"), ("knowledge", "专业知识")]:
        folder = UPSTREAM / cat_key
        for md in sorted(folder.glob("*.md")):
            raw = md.read_text(encoding="utf-8").strip()
            lines = raw.splitlines()
            title = lines[0].lstrip("#").strip() if lines else md.stem
            summary, excerpt = make_summary_and_excerpt(raw)
            keywords = []
            for prefix, kws in KEYWORD_MAP.items():
                if prefix in md.stem or prefix in title:
                    keywords.extend(kws)
            # Deduplicate keywords while preserving order
            seen = set()
            uniq_kws = []
            for k in keywords:
                if k not in seen:
                    seen.add(k)
                    uniq_kws.append(k)
            docs.append({
                "id": f"{cat_key}/{md.stem}",
                "category": cat_key,
                "categoryLabel": cat_label,
                "title": title,
                "summary": summary,
                "keywords": uniq_kws,
                "promptExcerpt": excerpt,
                "body": raw,
            })

    payload = {
        "version": "1.0.0",
        "source": "shengjidaguai-china/goutoujunshi",
        "count": len(docs),
        "documents": docs,
    }
    encoded = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

    # Keyboard gets a lightweight index (without huge full `body`, only `promptExcerpt`) to stay ultra memory-lean!
    kb_light_docs = []
    for d in docs:
        kb_light_docs.append({
            "id": d["id"],
            "category": d["category"],
            "categoryLabel": d["categoryLabel"],
            "title": d["title"],
            "summary": d["summary"],
            "keywords": d["keywords"],
            "promptExcerpt": d["promptExcerpt"],
            "body": "",
        })
    encoded_light = json.dumps(
        {
            "version": "1.0.0",
            "source": "shengjidaguai-china/goutoujunshi",
            "count": len(kb_light_docs),
            "documents": kb_light_docs,
        },
        ensure_ascii=False,
        separators=(",", ":"),
    ).encode("utf-8")

    app_out = REPO / "App" / "Resources" / "SkillKB" / "goutou-skill-kb.json"
    kb_out = REPO / "Keyboard" / "Resources" / "SkillKB" / "goutou-skill-kb.json"
    app_out.parent.mkdir(parents=True, exist_ok=True)
    kb_out.parent.mkdir(parents=True, exist_ok=True)
    app_out.write_bytes(encoded)
    kb_out.write_bytes(encoded_light)

    print(f"Built {len(docs)} skill docs -> App: {len(encoded)/1024:.1f} KB, Keyboard (light): {len(encoded_light)/1024:.1f} KB")


if __name__ == "__main__":
    main()
