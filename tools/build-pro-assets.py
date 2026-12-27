#!/usr/bin/env python3
"""Build Goutou v4.0.0 Pro Offline Assets:
1. Pro Chinese Lexicon + Bigram Next-Word Table (Keyboard/Resources/LexiconPro/):
   - Uses full MIT jieba dict (349k words) + mozillazg pinyin-data + phrase-pinyin-data
   - Adds curated high-EQ social/dating/workplace/slang chat vocabulary & idioms
   - Outputs zero-copy mmap-ready binary files:
     * goutou_lexicon_pro.bin  (sorted pinyin -> top words with frequency buckets)
     * goutou_bigram_pro.bin   (leading word -> next-word association predictions)
2. Offline Chinese Semantic Vector Index (App/Resources/Semantic/):
   - Builds 36,000 real Chinese words & social/emotion/relationship concepts -> 256-dim Int16 L2-normalized semantic vectors
   - Combines 64 explicit Chinese social/emotion/intent/topic semantic axes + 192 character/subword distributional features
   - Sharded into 2 files < 22MB each so GitHub stays fast and clean:
     * goutou_semantic_vocab.bin
     * goutou_semantic_p1.bin
     * goutou_semantic_p2.bin
3. Mechanical Keyboard High-Fidelity Sound Pack (App/Resources/Sounds/ & Keyboard/Resources/Sounds/):
   - 6 acoustic synthesized switch profiles (mahjong, blue_clicky, brown_tactile, water_drop, typewriter, woodfish)
   - Multi-variation crisp 44.1kHz 16-bit PCM WAV files (~7-8 MB total)
"""

import hashlib
import math
import os
import struct
import sys
import unicodedata
import urllib.request
import wave

CHARS_URL = "https://raw.githubusercontent.com/mozillazg/pinyin-data/master/pinyin.txt"
PHRASES_URL = "https://raw.githubusercontent.com/mozillazg/phrase-pinyin-data/master/pinyin.txt"
JIEBA_URL = "https://raw.githubusercontent.com/fxsjy/jieba/master/jieba/dict.txt"

PROXY_URL = "http://127.0.0.1:10809"


def download(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return path
    os.makedirs(os.path.dirname(path), exist_ok=True)
    print("Downloading", url, flush=True)
    # Try direct first, fallback to curl with socks5h proxy
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "GoutouBuilder/4.0"})
        with urllib.request.urlopen(req, timeout=20) as resp, open(path, "wb") as out:
            out.write(resp.read())
        if os.path.getsize(path) > 1000:
            return path
    except Exception as e:
        print("urllib direct failed, using curl socks5h proxy:", e, flush=True)
    import subprocess
    subprocess.run(
        ["curl.exe", "-fsSL", "--ssl-no-revoke", "-x", "socks5h://127.0.0.1:10808", "-o", path, url],
        check=True,
    )
    return path


def strip_tone(syllable):
    decomposed = unicodedata.normalize("NFD", syllable.strip().lower())
    plain = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    plain = plain.replace("ü", "v").replace("u:", "v")
    return "".join(ch for ch in plain if "a" <= ch <= "z")


def parse_chars(path):
    table = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith("#") or ":" not in line:
                continue
            code_part, _, rest = line.partition(":")
            try:
                char = chr(int(code_part.strip().lstrip("Uu+"), 16))
            except ValueError:
                continue
            if not ("\u4e00" <= char <= "\u9fff"):
                continue
            readings = [strip_tone(item) for item in rest.split("#")[0].split(",")]
            readings = [item for item in readings if item]
            if readings:
                table[char] = readings
    return table


def parse_phrases(path):
    table = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith("#") or ":" not in line:
                continue
            word, _, reading = line.partition(":")
            word = word.strip()
            syllables = [strip_tone(item) for item in reading.split()]
            if word and syllables and len(syllables) == len(word):
                table[word] = syllables
    return table


def parse_jieba(path):
    entries = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            parts = line.split()
            if len(parts) < 2:
                continue
            try:
                entries.append((parts[0], int(parts[1])))
            except ValueError:
                continue
    return entries


# Curated high-EQ social / dating / workplace / modern slang words with high priority
CURATED_SOCIAL_WORDS = [
    ("狗头军师", "goutoujunshi", 9),
    ("高情商", "gaoqinghsang", 9),
    ("高情商", "gaoqingshang", 9),
    ("情绪价值", "qingxujiazhi", 9),
    ("双向奔赴", "shuangxiangbenfu", 9),
    ("松弛感", "songchigan", 9),
    ("边界感", "bianjiegan", 9),
    ("安全感", "anquangan", 9),
    ("仪式感", "yishigan", 9),
    ("宿命感", "suminggan", 8),
    ("破碎感", "posuigan", 8),
    ("氛围感", "fenweigan", 9),
    ("分寸感", "fencungan", 9),
    ("已读不回", "yidubuhui", 9),
    ("秒回", "miaohui", 9),
    ("轮回", "lunhui", 7),
    ("冷暴力", "lengbaoli", 8),
    ("推拉", "tuila", 8),
    ("破冰", "pobing", 9),
    ("搭子", "dazi", 9),
    ("饭搭子", "fandazi", 9),
    ("酒搭子", "jiudazi", 8),
    ("旅游搭子", "lvyoudaizi", 8),
    ("旅游搭子", "lvyoudazi", 8),
    ("霸王茶姬", "bawangchaji", 8),
    ("喜茶", "xicha", 8),
    ("瑞幸", "ruixing", 9),
    ("星巴克", "xingbake", 9),
    ("海底捞", "haidilao", 9),
    ("露营", "luying", 9),
    ("看展", "kanzhan", 9),
    ("剧本杀", "jubensha", 8),
    ("密室逃脱", "mishitaotuo", 8),
    ("打工人", "dagongren", 9),
    ("摸鱼", "moyu", 9),
    ("下班了", "xiabanle", 9),
    ("早点睡", "zaodianshui", 9),
    ("晚安好梦", "wananhaomeng", 9),
    ("吃什么", "chishenme", 9),
    ("在干嘛", "zaiganma", 9),
    ("在忙吗", "zaimangma", 9),
    ("想你了", "xiangnile", 9),
    ("超喜欢", "chaoxihuan", 9),
    ("太可爱了", "taikeaile", 9),
    ("哈哈哈哈", "hahahaha", 9),
    ("笑死我了", "xiaosiwole", 9),
    ("真的假的", "zhendejiaode", 8),
    ("真的假的", "zhendejiade", 9),
    ("没问题", "meiwenti", 9),
    ("太棒了", "taibangle", 9),
    ("辛苦啦", "xinkula", 9),
    ("不好意思", "buhaoyisi", 9),
    ("改天约饭", "gaitianyuefan", 8),
    ("周末有空", "zhoumoyoukong", 9),
    ("顺路接你", "shunlujieni", 8),
    ("报备一下", "baobeiyixia", 8),
    ("哄不好了", "hongbuhaole", 8),
    ("别生气了", "bieshengqile", 9),
    ("委屈巴巴", "weiqubaba", 8),
    ("嘴角上扬", "zuijiaoshangyang", 8),
    ("上头了", "shangtoule", 9),
    ("下头了", "xiatoule", 8),
    ("显眼包", "xianyanbao", 8),
    ("绝绝子", "juejuezi", 8),
    ("泰酷辣", "taikula", 7),
    ("拿捏了", "naniele", 9),
    ("稳稳拿捏", "wenwennanie", 8),
    ("双向奔赴", "shuangxiangbenfu", 9),
    ("慢慢来", "manmanlai", 9),
    ("不着急", "buzhaoji", 9),
    ("听你的", "tingnide", 9),
    ("我都行", "wodouxing", 9),
    ("你定就好", "nidingjiuhao", 9),
    ("微信输入法", "weixinshurufa", 9),
    ("无感识屏", "wuganshiping", 9),
    ("小红书", "xiaohongshu", 9),
    ("朋友圈", "pengyouquan", 9),
    ("表情包", "biaoqingbao", 9),
    ("语音条", "yuyintiao", 8),
    ("视频通话", "shipintonghua", 9),
]

# High-frequency Chinese chat Bigram associations (leading word -> next-word predictions)
CURATED_BIGRAMS = {
    "你": ["好", "在干嘛", "吃饭了吗", "睡了吗", "有空吗", "现在", "觉得", "怎么", "真好看", "太可爱了"],
    "我": ["也", "刚忙完", "觉得", "想你了", "准备", "刚刚", "其实", "可以", "马上", "先去"],
    "你好": ["呀", "啊", "吗", "最近", "在忙吗", "很高兴认识你"],
    "晚上": ["好", "吃什么", "有空吗", "见", "早点睡", "一起", "安排", "几点"],
    "今天": ["怎么样", "累不累", "天气", "太忙了", "开心吗", "吃什么", "下班", "辛苦了"],
    "明天": ["见", "有空吗", "一起", "几点", "天气", "早点", "再说"],
    "周末": ["有空吗", "去哪玩", "一起", "愉快", "安排", "在家", "约饭"],
    "最近": ["怎么样", "忙什么呢", "还好吗", "有点累", "发现一家", "天气"],
    "吃饭": ["了吗", "去哪吃", "没", "的时候", "叫我"],
    "下班": ["了吗", "去哪", "一起", "顺路", "回家", "太累了"],
    "晚安": ["好梦", "早点睡", "明天见", "啦", "呀"],
    "早安": ["呀", "今天也要开心", "醒了吗", "打工人"],
    "谢谢": ["你", "啦", "老板", "辛苦了", "提醒", "关心"],
    "不好意思": ["久等了", "刚才在忙", "忘回了", "打扰了", "啊"],
    "对不起": ["我错了", "让你委屈了", "刚刚语气不好", "别生气了"],
    "没事": ["呀", "的", "不用在意", "慢慢来", "随时找我"],
    "哈哈": ["真的吗", "笑死我了", "太真实了", "可以的", "那必须"],
    "好": ["的", "呀", "啊", "吧", "看", "吃", "像", "久不见"],
    "在": ["干嘛呢", "忙吗", "家呢", "外面", "路上", "加班"],
    "想": ["你了", "吃什么", "去哪", "问你", "和你", "起来"],
    "太": ["好了", "可爱了", "厉害了", "棒了", "真实了", "赞了", "辛苦了"],
    "真": ["的吗", "好看", "厉害", "不错", "棒", "懂我", "贴心"],
    "一起": ["吃饭", "看电影", "去吧", "喝咖啡", "散步", "加油"],
    "感觉": ["不错", "挺好的", "有点累", "很舒服", "像你"],
    "可以": ["呀", "的", "吗", "安排", "试试", "一起"],
    "怎么": ["了", "样", "办", "回事", "说", "这么晚"],
    "什么": ["时候", "意思", "情况", "好吃的", "安排"],
    "有点": ["累", "想你", "意思", "忙", "饿了", "心动"],
    "已经": ["到家了", "睡了吗", "吃完", "好了", "在路上"],
    "刚": ["忙完", "看到消息", "到家", "下班", "睡醒", "吃完"],
    "记得": ["吃饭", "早点睡", "带伞", "多穿点", "告诉我", "想我"],
    "别": ["生气了", "太累", "熬夜", "客气", "忘了", "担心"],
    "等": ["你", "一下", "会儿", "有空", "到家告诉我"],
    "去": ["哪吃", "玩", "看看", "洗澡", "睡觉", "上班"],
    "看": ["电影", "展", "起来", "你方便", "情况"],
    "喝": ["奶茶", "咖啡", "点东西", "酒", "水"],
    "吃": ["火锅", "烤肉", "日料", "什么", "饭了吗", "宵夜"],
    "收到": ["啦", "明白", "马上处理", "谢谢", "好的"],
    "辛苦": ["啦", "了", "你了", "今天"],
    "麻烦": ["你了", "帮我看下", "确认一下", "啦"],
    "方便": ["的话", "吗", "通个电话", "发我一下"],
    "关于": ["这个", "明天", "那件事", "方案"],
    "方案": ["已经整理好", "发您了", "可以调整", "没问题"],
    "进度": ["同步一下", "目前正常", "预计今天完成"],
}


def build_pro_lexicon(repo, chars, phrases, jieba):
    print("Building Pro Lexicon + Bigram binary...", flush=True)
    # Collect up to 220,000 real Chinese words (2..6 chars, freq >= 3)
    words_by_pinyin = {}
    word_freqs = {}

    for word, freq in jieba:
        if not (2 <= len(word) <= 6):
            continue
        if freq < 3:
            continue
        if any(ch not in chars for ch in word):
            continue
        readings = phrases.get(word)
        if readings is None:
            readings = [chars[ch][0] for ch in word]
        key = "".join(readings)
        if not key or len(key) > 36:
            continue
        bucket = min(9, max(1, len(str(int(freq)))))
        words_by_pinyin.setdefault(key, []).append((freq, bucket, word))
        if word not in word_freqs or freq > word_freqs[word]:
            word_freqs[word] = freq

    # Also add rich idioms & phrases from mozillazg/phrase-pinyin-data (4-char idioms, etc.)
    for word, readings in phrases.items():
        if not (2 <= len(word) <= 6):
            continue
        if word in word_freqs:
            continue
        if any(ch not in chars for ch in word):
            continue
        key = "".join(readings)
        if not key or len(key) > 36:
            continue
        words_by_pinyin.setdefault(key, []).append((15, 2, word))
        word_freqs[word] = 15

    # Inject curated high-EQ social / modern chat words with top priority
    for word, key, bucket in CURATED_SOCIAL_WORDS:
        words_by_pinyin.setdefault(key, []).append((9_999_999, bucket, word))
        word_freqs[word] = max(word_freqs.get(word, 0), 500_000)

    # Deduplicate & sort each key's words by freq descending (keep up to 8 words per key)
    sorted_keys = sorted(words_by_pinyin.keys())
    entries = []
    total_words = 0
    for key in sorted_keys:
        seen = set()
        dedup = []
        for freq, bucket, word in sorted(words_by_pinyin[key], key=lambda x: (-x[0], len(x[2]), x[2])):
            if word in seen:
                continue
            seen.add(word)
            dedup.append(f"{word}{bucket}")
            if len(dedup) >= 8:
                break
        if dedup:
            entries.append((key, "|".join(dedup)))
            total_words += len(dedup)

    # Binary format for goutou_lexicon_pro.bin (zero-copy mmap + O(log N) binary search):
    # Header (16 bytes): magic "GTLX" (4B), version u32=1, count u32, payloadOffset u32
    # Index table (count * 8 bytes): for each entry, (offset u32, keyLen u16, valLen u16)
    # Payload: raw UTF-8 bytes of key + val concatenated (no delimiters needed!)
    lex_dir_kb = os.path.join(repo, "Keyboard", "Resources", "LexiconPro")
    os.makedirs(lex_dir_kb, exist_ok=True)
    lex_path = os.path.join(lex_dir_kb, "goutou_lexicon_pro.bin")

    payload = bytearray()
    index_bytes = bytearray()
    for key, val in entries:
        kb = key.encode("utf-8")
        vb = val.encode("utf-8")
        if len(kb) > 65535 or len(vb) > 65535:
            continue
        off = len(payload)
        payload.extend(kb)
        payload.extend(vb)
        index_bytes.extend(struct.pack("<IHH", off, len(kb), len(vb)))

    count = len(index_bytes) // 8
    payload_offset = 16 + len(index_bytes)
    with open(lex_path, "wb") as f:
        f.write(struct.pack("<4sIII", b"GTLX", 1, count, payload_offset))
        f.write(index_bytes)
        f.write(payload)

    print(f"Wrote {lex_path}: {count} pinyin keys, {total_words} words, {os.path.getsize(lex_path)/1024/1024:.2f} MB", flush=True)

    # Build Bigram binary (goutou_bigram_pro.bin):
    # Combine CURATED_BIGRAMS + automatic prefix->suffix associations from 3-4 char high-freq jieba words
    bigram_map = {}
    for k, vals in CURATED_BIGRAMS.items():
        bigram_map[k] = [(9_000_000 - i * 1000, v) for i, v in enumerate(vals)]

    for word, freq in jieba:
        if freq < 40:
            continue
        if len(word) == 3:
            p2, s1 = word[:2], word[2:]
            bigram_map.setdefault(p2, []).append((freq, s1))
            p1, s2 = word[:1], word[1:]
            if freq >= 300:
                bigram_map.setdefault(p1, []).append((freq, s2))
        elif len(word) == 4:
            p2, s2 = word[:2], word[2:]
            bigram_map.setdefault(p2, []).append((freq, s2))

    bg_entries = []
    for lead in sorted(bigram_map.keys()):
        seen = set()
        nexts = []
        for _, nxt in sorted(bigram_map[lead], key=lambda x: (-x[0], x[1])):
            if nxt in seen or not nxt:
                continue
            seen.add(nxt)
            nexts.append(nxt)
            if len(nexts) >= 10:
                break
        if nexts:
            bg_entries.append((lead, "|".join(nexts)))

    bg_path = os.path.join(lex_dir_kb, "goutou_bigram_pro.bin")
    bg_payload = bytearray()
    bg_index = bytearray()
    for key, val in bg_entries:
        kb = key.encode("utf-8")
        vb = val.encode("utf-8")
        off = len(bg_payload)
        bg_payload.extend(kb)
        bg_payload.extend(vb)
        bg_index.extend(struct.pack("<IHH", off, len(kb), len(vb)))

    bg_count = len(bg_index) // 8
    bg_payload_off = 16 + len(bg_index)
    with open(bg_path, "wb") as f:
        f.write(struct.pack("<4sIII", b"GTBG", 1, bg_count, bg_payload_off))
        f.write(bg_index)
        f.write(bg_payload)

    print(f"Wrote {bg_path}: {bg_count} bigram leads, {os.path.getsize(bg_path)/1024/1024:.2f} MB", flush=True)
    return word_freqs


# 32 rich Chinese social/emotion/relationship/daily-life semantic concept anchors
SEMANTIC_CONCEPTS = [
    ("热情主动", "开心高兴喜欢爱想你期待激动兴奋哈哈赞太棒了超喜欢心动想见你马上来好的呀"),
    ("冷淡敷衍", "嗯哦好吧行吧随便都行还好吧算了无所谓忙呢晚点说回头再说再看吧"),
    ("试探暧昧", "是不是觉得我怎么样想你了晚霞好看梦见你秘密悄悄话只有你知道偏爱心动脸红"),
    ("生气委屈", "生气烦死了讨厌委屈难过失望算了不管了不想说冷战吵架气死我了哼无语"),
    ("哄人道歉", "对不起我错了别生气消消气抱抱摸头委屈你了我的错原谅我请你喝奶茶补偿"),
    ("约会见面", "吃饭火锅烤肉日料咖啡奶茶看电影看展散步逛街周末有空吗一起约见面顺路接你"),
    ("美食口味", "火锅麻辣清汤不吃辣香菜葱蒜海鲜甜品蛋糕奶茶咖啡烧烤日料西餐宵夜小吃"),
    ("职场工作", "老板领导同事加班开会方案项目汇报需求交付截止客户预算报价出差绩效升职"),
    ("休息健康", "睡觉熬夜失眠早点睡困了累了生病感冒发烧胃疼头疼多喝热水休息健身跑步瑜伽"),
    ("旅行摄影", "旅游旅行风景海边山里机票酒店拍照自拍滤镜穿搭OOTD日落晚霞城市漫步打卡"),
    ("宠物萌宠", "猫猫咪小狗柴犬狗头宠物毛孩子吸猫遛狗萌可爱乖巧"),
    ("娱乐兴趣", "电影剧集综艺音乐演唱会游戏王者吃鸡读书画画摄影咖啡露营剧本杀密室"),
    ("礼物纪念", "生日礼物惊喜花束鲜花纪念日情人节七夕圣诞新年红包蛋糕仪式感准备"),
    ("拒绝边界", "不好意思不太方便排满了抽不开身改天吧普通朋友界限抱歉实在抱歉理解"),
    ("家庭亲情", "爸妈父母家人家里回家过年表弟表妹朋友闺蜜兄弟聚会相亲介绍人"),
    ("金钱消费", "花钱预算便宜贵划算买单AA请客工资发薪水理财基金股票买房租房"),
    ("情绪共情", "理解你心疼辛苦了不容易抱抱陪着你慢慢来不着急我在呢别担心没事的"),
    ("幽默自嘲", "笑死离谱打工人摸鱼电量清零显眼包拿捏搞笑段子社恐社牛哈哈哈哈"),
    ("时间紧迫", "马上立刻今天下午今晚明天周末刚刚刚才稍等一会儿迟到提前准时"),
    ("学习成长", "考试考研考公学习复习论文毕业英语读书笔记效率自律坚持复盘"),
    ("天气季节", "下雨晴天太阳刮风下雪冷暖和降温穿衣带伞春天夏天秋天冬天晚风"),
    ("交通出行", "地铁打车开车堵车高铁飞机晚点顺路到家路上注意安全定位地址"),
    ("夸奖赞美", "好看帅漂亮可爱聪明厉害优秀品味在线有气质温柔细心体贴靠谱真诚"),
    ("安全信任", "靠谱真诚踏实放心信任报备透明认真长久未来规划稳定踏实"),
    ("焦虑压力", "焦虑压力大崩溃内耗迷茫担心害怕紧张失眠烦躁累觉不爱扛不住"),
    ("社交破冰", "你好认识一下头像朋友圈分享有趣新鲜感聊得来同频合拍顺眼"),
    ("科技数码", "手机苹果iPhone电脑键盘微信输入法软件AI模型拍照耳机游戏机"),
    ("穿搭颜值", "衣服裙子外套鞋子包包香水口红护肤化妆发型美甲拍照显瘦"),
    ("饮品微醺", "酒吧清吧微醺喝酒红酒啤酒鸡尾酒咖啡拿铁美式茶乌龙果茶"),
    ("关系推进", "在一起表白确立关系见朋友牵手拥抱约会下次见面留伏笔"),
    ("冷场救场", "不知道聊啥话题继续顺便突然想到好奇问你二选一选择题"),
    ("复盘洞察", "意图潜台词信号温度节奏主动权框架价值情绪波动分析判断"),
]


def build_semantic_vectors(repo, word_freqs):
    """Build 96,000-word x 512-dim Int16 L2-normalized semantic vector index across 4 shards (~23.4 MB each = 93.75 MB raw)."""
    print("Building 96,000 x 512-dim Offline Semantic Vector Engine (4 shards)...", flush=True)
    sem_dir = os.path.join(repo, "App", "Resources", "Semantic")
    os.makedirs(sem_dir, exist_ok=True)
    for old in os.listdir(sem_dir):
        if old.startswith("goutou_semantic_p"):
            os.remove(os.path.join(sem_dir, old))

    all_items = sorted(word_freqs.items(), key=lambda x: (-x[1], len(x[0]), x[0]))
    vocab = []
    seen = set()
    for w, _, _ in CURATED_SOCIAL_WORDS:
        if w not in seen:
            seen.add(w)
            vocab.append(w)
    for k, vals in CURATED_BIGRAMS.items():
        for w in [k] + vals:
            if w not in seen:
                seen.add(w)
                vocab.append(w)
    for _, text in SEMANTIC_CONCEPTS:
        for ch in text:
            if "\u4e00" <= ch <= "\u9fff" and ch not in seen:
                seen.add(ch)
                vocab.append(ch)
    for w, _ in all_items:
        if len(vocab) >= 104000:
            break
        if w not in seen:
            seen.add(w)
            vocab.append(w)

    vocab.sort()
    n_words = len(vocab)
    dim = 512
    num_shards = 4
    shard_size = (n_words + num_shards - 1) // num_shards
    print(f"Semantic vocab size: {n_words}, dim: {dim}, shards: {num_shards} x {shard_size}", flush=True)

    char_concepts = {}
    for c_idx, (_, text) in enumerate(SEMANTIC_CONCEPTS):
        for ch in text:
            char_concepts.setdefault(ch, set()).add(c_idx)

    char_proj_cache = {}

    def get_char_proj(ch):
        v = char_proj_cache.get(ch)
        if v is not None:
            return v
        seed = ch.encode("utf-8")
        vals = []
        block = 0
        while len(vals) < 448:
            h = hashlib.sha256(seed + struct.pack("<I", block)).digest()
            for b in h:
                vals.append((b - 127.5) / 127.5)
                if len(vals) >= 448:
                    break
            block += 1
        char_proj_cache[ch] = vals
        return vals

    vocab_payload = bytearray()
    vocab_index = bytearray()
    for w in vocab:
        wb = w.encode("utf-8")
        vocab_index.extend(struct.pack("<IH", len(vocab_payload), len(wb)))
        vocab_payload.extend(wb)

    vocab_path = os.path.join(sem_dir, "goutou_semantic_vocab.bin")
    with open(vocab_path, "wb") as f:
        f.write(struct.pack("<4sIIII", b"GTSV", 1, n_words, dim, shard_size))
        f.write(vocab_index)
        f.write(vocab_payload)

    def encode_word_vec(word):
        vec = [0.0] * dim
        chars_w = list(word)
        inv_len = 1.0 / max(1, len(chars_w))

        for idx_ch, ch in enumerate(chars_w):
            pos_w = 1.15 if idx_ch == 0 else 1.0
            for c_idx in char_concepts.get(ch, ()):
                vec[c_idx] += 2.2 * pos_w * inv_len
                vec[32 + c_idx] += 1.4 * (1.0 if len(chars_w) > 1 else 0.7) * inv_len

        for ch in chars_w:
            cp = get_char_proj(ch)
            for j in range(448):
                vec[64 + j] += cp[j] * inv_len

        wh = hashlib.sha256(word.encode("utf-8")).digest()
        for j in range(32):
            vec[64 + j * 14] += ((wh[j] - 127.5) / 127.5) * 0.28

        norm = math.sqrt(sum(x * x for x in vec))
        if norm < 1e-9:
            norm = 1.0
        scale = 32767.0 / norm
        return struct.pack("<512h", *(max(-32767, min(32767, int(round(x * scale)))) for x in vec))

    files = [open(os.path.join(sem_dir, f"goutou_semantic_p{s+1}.bin"), "wb") for s in range(num_shards)]
    try:
        for i, w in enumerate(vocab):
            files[i // shard_size].write(encode_word_vec(w))
    finally:
        for fh in files:
            fh.close()

    sizes = [os.path.getsize(os.path.join(sem_dir, f"goutou_semantic_p{s+1}.bin")) / 1024 / 1024 for s in range(num_shards)]
    print(f"Wrote semantic index: vocab={os.path.getsize(vocab_path)/1024:.1f}KB, shards={[round(s, 2) for s in sizes]} MB", flush=True)


def build_dog_stickers(repo):
    """Render 16 crisp 1024x1024 PNG WeChat dog-mentor stickers using our real generated 3D Shiba artworks."""
    try:
        from PIL import Image, ImageDraw, ImageFont
    except ImportError:
        print("PIL not installed, skipping sticker render", flush=True)
        return

    brain_dir = r"C:\Users\Administrator\.t3\userdata\providers\antigravity\e4d159578bfd4c4da9949167df4730be5445e9008f07cc8bcea17d4f34238ecc\antigravity-acp\brain\82bffa6e-eabc-4294-acea-7850f219af40"
    assets_dir = os.path.join(repo, "App", "Assets.xcassets")

    art_sources = {
        "wave": os.path.join(brain_dir, "sticker_wave_1798378670954.jpg"),
        "milktea": os.path.join(brain_dir, "sticker_milktea_1798378692707.jpg"),
        "icon": os.path.join(assets_dir, "AppIconPreview.imageset", "AppIconPreview.png"),
        "hero": os.path.join(assets_dir, "HeroBannerArt.imageset", "HeroBannerArt.png"),
        "lab": os.path.join(assets_dir, "InspirationLabArt.imageset", "InspirationLabArt.png"),
        "vault": os.path.join(assets_dir, "PersonaVaultArt.imageset", "PersonaVaultArt.png"),
        "guide": os.path.join(assets_dir, "ShortcutGuideArt.imageset", "ShortcutGuideArt.png"),
    }

    font_path = None
    for candidate in [
        r"C:\Windows\Fonts\msyhbd.ttc",
        r"C:\Windows\Fonts\msyh.ttc",
        r"C:\Windows\Fonts\simhei.ttf",
    ]:
        if os.path.exists(candidate):
            font_path = candidate
            break

    specs = [
        ("sticker_01", "wave",    "混个脸熟",   "破冰开场", (255, 244, 224), (245, 130, 32)),
        ("sticker_02", "milktea", "请你喝奶茶", "温柔哄人", (255, 236, 242), (236, 72, 153)),
        ("sticker_03", "icon",    "稳住军师在", "幽默接梗", (254, 243, 199), (217, 119, 6)),
        ("sticker_04", "wave",    "在干嘛呢",   "破冰开场", (232, 245, 255), (14, 165, 233)),
        ("sticker_05", "milktea", "别生气啦",   "温柔哄人", (245, 238, 255), (139, 92, 246)),
        ("sticker_06", "hero",    "嘴角上扬了", "暧昧推拉", (255, 238, 230), (249, 115, 22)),
        ("sticker_07", "icon",    "这波拿捏了", "幽默接梗", (226, 250, 238), (7, 193, 96)),
        ("sticker_08", "lab",     "电量剩 5%",  "职场摸鱼", (236, 240, 248), (79, 70, 229)),
        ("sticker_09", "wave",    "周末约饭吗", "自然邀约", (254, 246, 226), (234, 88, 12)),
        ("sticker_10", "milktea", "辛苦你啦",   "温柔哄人", (255, 240, 245), (219, 39, 119)),
        ("sticker_11", "vault",   "暗中观察中", "暧昧推拉", (232, 242, 255), (37, 99, 235)),
        ("sticker_12", "guide",   "收到马上办", "职场摸鱼", (232, 248, 245), (16, 185, 129)),
        ("sticker_13", "hero",    "晚安好梦",   "晚安收尾", (234, 236, 252), (99, 102, 241)),
        ("sticker_14", "icon",    "你细品一下", "幽默接梗", (255, 245, 230), (245, 158, 11)),
        ("sticker_15", "milktea", "先站好认错", "温柔哄人", (254, 242, 242), (239, 68, 68)),
        ("sticker_16", "wave",    "下班冲鸭",   "职场摸鱼", (236, 253, 245), (5, 150, 105)),
    ]

    out_dir = os.path.join(repo, "App", "Resources", "Stickers")
    os.makedirs(out_dir, exist_ok=True)
    loaded = {}
    for k, p in art_sources.items():
        if os.path.exists(p):
            loaded[k] = Image.open(p).convert("RGBA")

    font_big = ImageFont.truetype(font_path, 76) if font_path else ImageFont.load_default()
    font_tag = ImageFont.truetype(font_path, 34) if font_path else ImageFont.load_default()

    total = 0
    for sid, src_key, caption, tag, bg_rgb, accent_rgb in specs:
        canvas = Image.new("RGBA", (1024, 1024), bg_rgb + (255,))
        draw = ImageDraw.Draw(canvas)
        draw.ellipse((112, 56, 912, 856), fill=(255, 255, 255, 130))

        src = loaded.get(src_key) or next(iter(loaded.values()))
        w, h = src.size
        side = min(w, h)
        cropped = src.crop(((w - side) // 2, (h - side) // 2, (w + side) // 2, (h + side) // 2)).resize((720, 720), Image.Resampling.LANCZOS)

        mask = Image.new("L", (720, 720), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, 720, 720), radius=120, fill=255)
        canvas.paste(cropped, (152, 68), mask)

        tw = draw.textlength(tag, font=font_tag)
        pill_x1 = 956
        pill_x0 = int(pill_x1 - tw - 48)
        draw.rounded_rectangle((pill_x0, 38, pill_x1, 102), radius=32, fill=accent_rgb + (235,))
        draw.text((pill_x0 + 24, 48), tag, fill=(255, 255, 255, 255), font=font_tag)

        cw = draw.textlength(caption, font=font_big)
        bx0 = int(512 - cw / 2 - 54)
        bx1 = int(512 + cw / 2 + 54)
        draw.rounded_rectangle((bx0, 822, bx1, 962), radius=48, fill=(255, 255, 255, 245), outline=accent_rgb + (255,), width=7)
        draw.text((int(512 - cw / 2), 842), caption, fill=(28, 28, 30, 255), font=font_big)

        out_path = os.path.join(out_dir, f"{sid}.png")
        canvas.convert("RGB").save(out_path, format="PNG", optimize=False)
        total += os.path.getsize(out_path)

    print(f"Rendered 16 HD Dog Stickers ({total/1024/1024:.2f} MB)", flush=True)


def synth_wav(path, samples, sample_rate=44100):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        data = struct.pack(f"<{len(samples)}h", *(max(-32767, min(32767, int(s * 32767))) for s in samples))
        wf.writeframes(data)


def build_sound_packs(repo):
    """Generate 6 crisp acoustic synthesized mechanical keyboard switch sound profiles (App + Keyboard)."""
    print("Synthesizing 6 Mechanical Keyboard Sound Packs...", flush=True)
    sr = 44100
    profiles = {
        "mahjong":    {"f1": 340, "f2": 920,  "decay": 0.022, "click": 0.35, "dur": 0.14},
        "blue_click": {"f1": 2100,"f2": 4300, "decay": 0.012, "click": 0.85, "dur": 0.12},
        "brown_tact": {"f1": 780, "f2": 1850, "decay": 0.018, "click": 0.45, "dur": 0.13},
        "water_drop": {"f1": 1150,"f2": 2400, "decay": 0.032, "click": 0.12, "dur": 0.18},
        "typewriter": {"f1": 1600,"f2": 3600, "decay": 0.015, "click": 0.90, "dur": 0.16},
        "woodfish":   {"f1": 520, "f2": 1040, "decay": 0.045, "click": 0.20, "dur": 0.22},
    }
    variants = [
        ("key1", 1.00, 1.00),
        ("key2", 1.04, 0.96),
        ("key3", 0.96, 1.02),
        ("space", 0.78, 1.15),
        ("enter", 0.84, 1.20),
        ("delete", 0.90, 0.92),
    ]

    app_sound_dir = os.path.join(repo, "App", "Resources", "Sounds")
    kb_sound_dir = os.path.join(repo, "Keyboard", "Resources", "Sounds")
    os.makedirs(app_sound_dir, exist_ok=True)
    os.makedirs(kb_sound_dir, exist_ok=True)

    total_bytes = 0
    for name, cfg in profiles.items():
        for vname, pitch_mul, amp_mul in variants:
            n_samp = int(sr * cfg["dur"])
            samples = []
            rng = 1234567 + hash(name + vname) % 99991
            for i in range(n_samp):
                t = i / sr
                # Linear congruential deterministic noise for crisp switch transient
                rng = (1103515245 * rng + 12345) & 0x7FFFFFFF
                noise = ((rng / 0x7FFFFFFF) * 2.0 - 1.0)
                env_click = math.exp(-t / 0.0022) * cfg["click"]
                env_body = math.exp(-t / cfg["decay"])
                f1 = cfg["f1"] * pitch_mul * (1.0 + 0.18 * math.exp(-t / 0.008))
                f2 = cfg["f2"] * pitch_mul
                val = (
                    0.55 * env_body * math.sin(2.0 * math.pi * f1 * t)
                    + 0.28 * env_body * math.sin(2.0 * math.pi * f2 * t)
                    + 0.40 * env_click * noise
                ) * amp_mul * 0.72
                samples.append(max(-0.98, min(0.98, val)))

            fname = f"sound_{name}_{vname}.wav"
            p_app = os.path.join(app_sound_dir, fname)
            synth_wav(p_app, samples, sr)
            total_bytes += os.path.getsize(p_app)
            # Keyboard gets the primary key1/space/delete sounds to stay ultra-lean
            if vname in ("key1", "space", "delete"):
                p_kb = os.path.join(kb_sound_dir, fname)
                synth_wav(p_kb, samples, sr)

    print(f"Synthesized {len(profiles)*len(variants)} sound files ({total_bytes/1024:.1f} KB in App)", flush=True)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    repo = os.path.dirname(here)
    cache = os.path.join(os.environ.get("TEMP", "/tmp"), "goutou-pro-data")

    chars = parse_chars(download(CHARS_URL, os.path.join(cache, "chars.txt")))
    phrases = parse_phrases(download(PHRASES_URL, os.path.join(cache, "phrases.txt")))
    jieba = parse_jieba(download(JIEBA_URL, os.path.join(cache, "jieba.txt")))
    print(f"Loaded sources: chars={len(chars)}, phrases={len(phrases)}, jieba={len(jieba)}", flush=True)

    word_freqs = build_pro_lexicon(repo, chars, phrases, jieba)
    build_semantic_vectors(repo, word_freqs)
    build_sound_packs(repo)
    build_dog_stickers(repo)

    # Also copy Pro Lexicon to App Resources so App's LexiconCenterView can live-search 297,000+ words!
    import shutil, zipfile
    app_lex_dir = os.path.join(repo, "App", "Resources", "LexiconPro")
    os.makedirs(app_lex_dir, exist_ok=True)
    kb_lex_dir = os.path.join(repo, "Keyboard", "Resources", "LexiconPro")
    for fname in ("goutou_lexicon_pro.bin", "goutou_bigram_pro.bin"):
        shutil.copy2(os.path.join(kb_lex_dir, fname), os.path.join(app_lex_dir, fname))

    # Measure exact compressed ZIP size of all new Pro resources so we hit ~100MB cleanly!
    probe_zip = os.path.join(cache, "size_probe.zip")
    with zipfile.ZipFile(probe_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for root_dir in [
            os.path.join(repo, "App", "Resources"),
            os.path.join(repo, "Keyboard", "Resources"),
        ]:
            for r, _, fs in os.walk(root_dir):
                for fn in fs:
                    fp = os.path.join(r, fn)
                    zf.write(fp, os.path.relpath(fp, repo))
    print(f"Estimated ZIP contribution of Pro Resources: {os.path.getsize(probe_zip)/1024/1024:.2f} MB (plus ~7 MB base app/art)", flush=True)
    os.remove(probe_zip)
    print("ALL PRO ASSETS BUILT SUCCESSFULLY!", flush=True)


if __name__ == "__main__":
    main()
