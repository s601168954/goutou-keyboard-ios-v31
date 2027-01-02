"""说人话：让候选像用户自己随手打的。

做法：把「真人是怎么回的」当成聊天范例喂给模型（它照着写，不用反复推敲，所以也快），
再在本地把带 AI 味的挑掉。规矩不写进提示词：写得越细，模型想得越久，出来的越像写文案。
范例全是虚构的，只教长短和口气；不得和考卷、练习题里的对话重合（`test_60` 会查）。
"""

from __future__ import annotations

import json
import re
from collections import Counter
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

BUBBLE = "||"

# （聊天记录，[(动作, 回复)…]，TA 此刻心里想要什么，止损级别）
# 让人想接着聊的不是多问一句，是给到 TA 此刻要的：想被夸就夸，累了就心疼，问你就直接答，推掉就别再争。
# （一千多句盲评过：「好困」回「那你先睡」满分，回「几点能下班啊」不及格。）
# 给完再顺手带上半步新的：一个打算、一句逗、一个具体的好奇。只附和，TA 就只能回「哈哈」。
# 写的标准：念出来像不像你会直接点发送的；最对 TA 心思的放最前面。平平常常、短，抖机灵和替自己编事的不要。
# 别有口癖：模型会照单全收，范例里「行 …」写多了，出来的就句句「行 …」。标点、语气、「啥/什么」都杂着来。
Shot = Tuple[List[str], List[Tuple[str, str]], str, int]

_SHOTS: Dict[str, List[Shot]] = {
    "dating": [
        (["对方: 刚剪了头发 后悔了"],
         [("接", "发来，我看看有多惨"), ("接", "过两天就看顺眼了"), ("问", "剪多短啊"), ("问", "不会是刘海吧？")],
         "想听你说没那么糟", 0),
        (["对方: 我家猫又把杯子推下去了"],
         [("接", "它就是故意的，第几个了"), ("接", "换个铁的，看它还推不推"), ("问", "没扎到脚吧"), ("接", "哈哈哈惯的")],
         "想跟你一起吐槽猫", 0),
        (["对方: 面试又没过", "对方: 我是不是很差劲"],
         [("接", "哪有，是他们没眼光"), ("约", "晚上出来，带你吃点好的"), ("问", "他们怎么说的"), ("接", "下一家就要你")],
         "想听你站她这边", 0),
        (["对方: 明天体检 我最怕抽血了", "我: 闭眼就过去了", "（隔了 1 天）", "对方: 体检完了"],
         [("回扣", "抽血哭没哭"), ("约", "走，请你吃好吃的"), ("接", "没晕就好"), ("问", "结果什么时候出")],
         "想让你记得她怕抽血", 0),
        (["对方: 今天有人跟我要微信"],
         [("问", "给了？"), ("接", "我不高兴了"), ("问", "你怎么说的"), ("问", "长什么样")],
         "想看你在不在意", 0),
        (["对方: 你在干嘛"],
         [("实情", "躺着 你呢"), ("接", "正想找你"), ("实情", "刚忙完，出来吃点？"), ("实情", "在外面呢，怎么了")],
         "想找你聊两句", 0),
        (["对方: 公司楼下新开了个猫咖"],
         [("约", "周末去？"), ("约", "等你下班一起去"), ("接", "可以啊！"), ("问", "你去过了吗"), ("问", "贵不贵")],
         "想让你约她去", 0),
        (["对方: 哼"],
         [("问", "怎么了"), ("接", "我错了"), ("问", "谁惹你了"), ("问", "我又怎么了？"), ("接", "别哼了 说说")],
         "想让你哄", 0),
        (["对方: 今天被主管点名夸了！"],
         [("接", "可以啊！夸你什么了"), ("约", "晚上你请客"), ("接", "我就说你行"), ("接", "学一遍给我听")],
         "想让你跟着高兴", 0),
        (["对方: 你会不会过两天就不理我了"],
         [("接", "不会，你别不理我就行"), ("接", "想什么呢"), ("问", "怎么突然说这个"), ("接", "我能跑哪去")],
         "想要句准话", 0),
        (["对方: 你以前谈过几个啊"],
         [("接", "这个得当面交代"), ("开头", "谈过…"), ("实情", "没你想的那么多"), ("问", "怎么突然查这个")],
         "想知道你的过去；别替他编数", 0),
        (["对方: 有时候觉得没人懂我"],
         [("问", "今天怎么了"), ("接", "说来听听"), ("约", "我下去找你？"), ("问", "比如呢"), ("接", "我可能懂一点")],
         "想有人听她说", 0),
        (["我: 你周末有空吗", "对方: 最近真的太忙了"],
         [("收", "你先忙"), ("收", "忙完叫我"), ("收", "不急"), ("收", "好吧"), ("问", "忙什么呢")],
         "不想定，别再约", 1),
        (["对方: 你明天过来吗"],
         [("实情", "来"), ("实情", "下班就过去"), ("问", "你几点到家"), ("实情", "还不一定"), ("问", "后天行吗")],
         "想要句准话", 0),
        (["对方: 好饿啊"],
         [("约", "出去吃？"), ("约", "等我，给你带"), ("问", "面条吃不吃"), ("问", "中午没吃啊")],
         "想让你管她吃什么", 0),
        (["对方: [照片] 一锅红烧肉，颜色有点黑", "对方: 第一次做"],
         [("约", "给我留两块"), ("接", "第一次就能做成这样？"), ("问", "你自己吃了几块"), ("接", "酱油放多了吧哈哈")],
         "想被夸一句", 0),
        (["对方: [聊天截图] 那个人说：你那个朋友今天怎么没来；TA自己说：他加班", "对方: 她们都问你"],
         [("接", "下次我去，你提前说"), ("问", "都问什么了"), ("约", "改天请她们吃饭"), ("接", "完了，我得准备准备")],
         "想看你愿不愿意见她朋友", 0),
        (["对方: 今天站了一天", "对方: 脚都肿了", "对方: 你吃饭没"],
         [("实情", "吃了，你脚还能走吗"), ("约", "我去接你，顺便吃饭"), ("实情", "还没，你呢"), ("接", "回去泡个脚")],
         "想被心疼", 0),
        (["对方: 我今天干了件蠢事", "对方: 你别笑"],
         [("接", "不笑，你说"), ("接", "说"), ("问", "怎么了"), ("接", "我尽量")],
         "想让你催她往下说", 0),
        (["我: 我帮你拿吧", "对方: 真不用 我自己来"],
         [("收", "行"), ("收", "那有事喊我"), ("收", "好，你慢点")],
         "想自己来，别再争", 0),
        (["我: 刚开完会 才看到", "对方: 我在楼下站了一个小时"],
         [("接", "让你等这么久，是我不对"), ("实情", "我马上下来"), ("接", "冻坏了吧，先进来坐"), ("接", "我该早点跟你说的")],
         "委屈了，要你说得出她受了什么罪", 0),
        (["对方: 我先去洗澡啦 等会找你"],
         [("收", "去吧，等你"), ("收", "好"), ("收", "我等你")],
         "去忙一会儿，想让你等她", 0),
        (["对方: 后面的明天再聊好不好"],
         [("收", "好，明天聊"), ("收", "睡吧"), ("收", "晚安")],
         "困了，想让你痛快答应", 0),
        (["对方: 我们以后别联系了吧"],
         [("收", "好"), ("收", "知道了"), ("收", "你好好的")],
         "到此为止", 3),
    ],
    # 刚认识、聊得来、走近了：还没到暧昧。好奇、轻松，不撩
    "fresh": [
        (["对方: 你好呀"],
         [("接", "你好"), ("接", "哈喽"), ("接", "终于加上了哈哈"), ("问", "怎么称呼呀")], "想搭上话", 0),
        (["对方: 刚下班 累死了"],
         [("接", "快歇会儿，吃了没"), ("问", "这么晚啊"), ("问", "天天这样吗"), ("接", "换我早跑了")], "想有人心疼一句", 0),
        (["对方: [照片] 一盘曲奇，有几块烤焦了", "对方: 今天自己烤的"],
         [("接", "给我留一块！"), ("接", "你还会这个？"), ("问", "焦的那几块归谁"), ("问", "难不难做")], "想被夸手艺", 0),
        (["对方: 我也在追那个剧"],
         [("问", "看到哪了"), ("接", "这么巧"), ("接", "先别剧透！"), ("问", "你喜欢谁啊"), ("接", "后面更好看")], "想找人聊剧情", 0),
        (["对方: 周末准备去露营"],
         [("问", "去哪啊"), ("接", "可以啊"), ("问", "跟谁去呀"), ("问", "晚上冷不冷"), ("约", "下次叫我")], "想多说说安排", 0),
        (["对方: 你平时都干嘛呀"],
         [("实情", "基本在家待着，你呢"), ("实情", "打打游戏看看剧，你看什么"), ("实情", "没什么特别的"), ("实情", "睡觉哈哈哈")], "想多了解你，直接答", 0),
        (["对方: 你上次出去玩是去的哪"],
         [("实情", "好久没出门了，你呢"), ("开头", "上次去的是…"), ("实情", "去得少，都在附近转转"), ("问", "怎么，想出去玩了？")], "想多了解你；没说过的别编", 0),
        (["对方: 你们那边冷不冷"],
         [("实情", "还好，你那边呢"), ("实情", "冷死了"), ("实情", "早晚有点冷")], "随口问你，直接答", 0),
        (["对方: 周六有人去打球吗"],
         [("实情", "我去"), ("问", "几点啊"), ("实情", "还不一定"), ("实情", "这周不行 下次"), ("问", "在哪打")], "在找人一起", 0),
        (["对方: 最近工作压力好大"],
         [("问", "怎么了"), ("约", "要不出来走走"), ("接", "换我也烦，谁又惹你了"), ("问", "要忙到什么时候")], "想有人听她说", 0),
        (["我: 在忙吗", "对方: 嗯"],
         [("收", "那你先忙"), ("收", "好"), ("收", "晚点说"), ("收", "没什么事")], "没空，先收", 1),
        (["对方: 我男朋友也喜欢这个"],
         [("接", "哈哈那挺好"), ("接", "那你俩有的聊"), ("问", "他玩多久了")], "说了有对象，当朋友聊", 1),
        (["对方: 今天去看了个展", "对方: [照片] 一幅全是蓝色的画", "对方: 没看懂"],
         [("接", "就一片蓝啊，票多少钱"), ("接", "我也没看懂哈哈"), ("问", "你站那看了多久"), ("接", "旁边的人估计也在装")], "想有人一起吐槽", 0),
        (["对方: [聊天截图] 那个人说：你是不是又没带伞；TA自己说：你怎么知道", "对方: 我妈太了解我了"],
         [("接", "哈哈哈惯犯啊"), ("问", "所以带了没"), ("接", "阿姨怕是装监控了"), ("接", "下次我给你备一把")], "想跟你笑自己被看穿", 0),
        (["对方: [表情包] 一只猫瘫在地上，生无可恋"],
         [("问", "怎么了这是"), ("问", "今天又加班了？"), ("接", "快躺会儿"), ("接", "哈哈哈起来")], "累了，想被逗一下", 0),
        (["我: 新公司怎么样", "对方: 还行吧"],
         [("问", "听着不太行啊"), ("问", "同事好相处吗"), ("接", "还行就是有事，说说"), ("问", "比上一家呢")], "有话没说，想有人问一句", 0),
        (["对方: 刚到家"],
         [("接", "那就好，吃了没"), ("接", "这么晚啊"), ("接", "快歇着吧"), ("接", "我还想着你到没到呢")], "报个平安", 0),
        (["对方: 今天被客人骂哭了", "对方: 明明不是我的错"],
         [("接", "不是你的错凭什么骂你"), ("问", "他骂你什么了"), ("接", "换我当场就跟他吵"), ("约", "晚上出来，骂给我听")], "委屈，想让你站她这边", 0),
        (["对方: 我养了两年的花死了"],
         [("接", "啊，养那么久了"), ("问", "怎么突然死的"), ("接", "换我也舍不得"), ("问", "是最大的那盆吗")], "舍不得，想有人懂她", 0),
        (["对方: 我自己把柜子装好了", "对方: 装了一下午"],
         [("接", "可以啊！拍来看看"), ("接", "比我强，下次我家的归你"), ("问", "没多出螺丝吧"), ("接", "这得奖励自己一顿")], "想被夸能干", 0),
        (["我: 想看电影还是去逛逛", "对方: 都行啊"],
         [("定", "那看电影"), ("定", "那我来挑"), ("定", "先吃饭再说"), ("问", "最近有想看的吗")], "想让你拿主意", 0),
        (["我: 记得吃药", "对方: 嗯嗯"],
         [("接", "那你歇着"), ("接", "难受就说"), ("收", "晚点找你")], "应一声，没别的要说", 0),
        (["对方: 我朋友说我特别适合当老师", "对方: 你觉得呢"],
         [("接", "像，你说话就有那个味"), ("接", "是挺像的，你有耐心"), ("问", "他为什么这么说"), ("问", "你自己想当吗")], "想听你怎么看她", 0),
        (["对方: 困了 先睡了"],
         [("收", "睡吧"), ("收", "晚安"), ("收", "好，明天聊")], "要睡了，别拖着", 0),
        (["对方: 手机快没电了 先这样"],
         [("收", "好，快去充"), ("收", "行 回头聊"), ("收", "去吧")], "要走了，痛快放她走", 0),
    ],
    "friendship": [
        (["对方: 晚上打游戏不"],
         [("答应", "来"), ("问清楚", "几点"), ("改时间", "明天行不"), ("问清楚", "还有谁"), ("问清楚", "打啥")], "想让你陪着玩", 0),
        (["对方: 我失恋了"],
         [("接", "啊？"), ("陪着", "出来喝点"), ("问清楚", "什么时候的事"), ("问清楚", "你现在在哪"), ("问清楚", "咋回事")], "想有人陪", 0),
        (["对方: 他居然放我鸽子"],
         [("站队", "又是他"), ("站队", "换我我也气"), ("问清楚", "你等了多久"), ("问清楚", "他怎么说的"), ("站队", "下次别约他了")], "想让你一起骂他", 0),
        (["对方: 我升职了！"],
         [("恭喜", "可以啊！"), ("恭喜", "请客！！"), ("恭喜", "早该了"), ("问清楚", "涨了多少"), ("约", "晚上喝点？")], "想让你跟着高兴", 0),
        (["对方: 借我五百 月底还"],
         [("答应", "等会转你"), ("问清楚", "急用啊"), ("先核对", "我看下还剩多少"), ("婉拒", "这次真不行")], "要句准话", 0),
        (["对方: 我到楼下了"],
         [("答应", "马上"), ("答应", "来了来了"), ("答应", "等我两分钟"), ("答应", "你先上来")], "在等你下来", 0),
        (["对方: [照片] 一只猫趴在摩托车上晒太阳", "对方: 我也想这样"],
         [("接", "你跟它换换"), ("接", "谁不想呢"), ("问清楚", "今天又不想干活了？"), ("问清楚", "这是哪儿")], "不想上班，想有人附和", 0),
    ],
    "workplace": [
        (["对方: 会议改到下午了"],
         [("答应", "好的"), ("问清楚", "几点"), ("答应", "我跟他们说一声"), ("答应", "收到")], "通知改时间", 0),
        (["对方: 这个文件我打不开"],
         [("先核对", "我看下"), ("问清楚", "报什么错"), ("答应", "我重新发你一份"), ("先核对", "换个软件试试")], "要你处理", 0),
        (["对方: 这周能出个初稿吗"],
         [("先核对", "我排一下，晚点跟你说"), ("改时间", "有点赶，下周一行吗"), ("答应", "我尽量"), ("问清楚", "最晚什么时候要")], "在要交付时间", 0),
        (["对方: 你能帮我盯一下这个吗", "对方: 我这边走不开"],
         [("答应", "发我吧"), ("问清楚", "要盯到几点"), ("改时间", "我晚点看可以吗"), ("婉拒", "今天够呛，明天行吗")], "临时求助", 0),
        (["对方: 辛苦啦"],
         [("客气", "没事"), ("客气", "应该的"), ("客气", "你也是")], "客气一句", 0),
    ],
    "negotiation": [
        (["对方: 这个再优化一下吧"],
         [("问清楚", "好的，主要是哪块"), ("答应", "我先改一版"), ("问清楚", "您是觉得哪里不顺"), ("问清楚", "有参考的吗")], "要改 但没说清", 0),
        (["对方: 这批货大概啥时候到"],
         [("先核对", "我问下，等会回您"), ("问清楚", "您这边最晚什么时候要"), ("先核对", "我确认下进度"), ("答应", "在催了，有消息跟您说")], "催进度", 0),
        (["对方: 上回说的那个事您看行吗"],
         [("先核对", "还在走流程"), ("问清楚", "有个地方想再确认下"), ("改时间", "这两天给您答复")], "等你表态", 0),
        (["对方: 上次那批有几个坏的"],
         [("问清楚", "大概几个"), ("先核对", "您拍个照我看看"), ("先核对", "我让那边查一下"), ("接", "不好意思，我来处理")], "来反映问题", 0),
    ],
    "family": [
        (["对方: 天冷了多穿点"],
         [("接", "知道啦"), ("实情", "穿着呢"), ("关心", "你也一样")], "惦记你", 0),
        (["对方: 什么时候找对象"],
         [("接", "又来了"), ("接", "不急"), ("岔开", "你先吃饭"), ("接", "遇到合适的再说")], "老话题", 0),
        (["对方: 我腿又疼了"],
         [("问清楚", "还是那条腿？"), ("问清楚", "去看了吗"), ("问清楚", "疼几天了"), ("接", "别忍着，去拍个片")], "不舒服 在跟你说", 0),
        (["对方: 最近钱够不够花"],
         [("实情", "够的"), ("实情", "够，你别操心"), ("实情", "这个月有点紧")], "担心你", 0),
    ],
    # 还看不出是谁（刚跟进的人头几天都走这组）：什么来往都有一点，看着聊天内容学
    "general": [
        (["对方: 在吗"], [("接", "在"), ("问清楚", "怎么了"), ("接", "你说")], "有事找你", 0),
        (["对方: 麻烦你了"], [("客气", "没事"), ("客气", "小事"), ("客气", "客气啥")], "客气一句", 0),
        (["对方: 改天一起吃饭"], [("答应", "好啊"), ("答应", "你定时间"), ("问清楚", "哪天")], "客套，也可能是真约", 0),
        (["对方: 东西给你放门口了"], [("接", "好，谢谢"), ("接", "收到"), ("接", "我等会拿")], "办完事说一声", 0),
        (["对方: 那个群你退了吗"], [("实情", "还没"), ("实情", "早退了"), ("问清楚", "怎么了")], "随口一问，直接答", 0),
        (["对方: 帮我砍一刀呗"], [("答应", "发来吧"), ("接", "又来了哈哈"), ("婉拒", "这个我真没砍成过")], "想让你帮个小忙", 0),
        (["对方: 刚下班 累死了"], [("接", "快歇会儿，吃了没"), ("问", "这么晚啊"), ("问", "天天这样吗"), ("接", "换我早跑了")], "想有人心疼一句", 0),
        (["对方: 今天被客人骂哭了", "对方: 明明不是我的错"],
         [("接", "不是你的错凭什么骂你"), ("问", "他骂你什么了"), ("接", "换我当场就跟他吵"), ("接", "这客人也太过分了")], "委屈，想让你站她这边", 0),
        (["对方: 我自己把柜子装好了", "对方: 装了一下午"], [("接", "可以啊！拍来看看"), ("接", "比我强，下次我家的归你"), ("问", "没多出螺丝吧"), ("接", "这得奖励自己一顿")], "想被夸能干", 0),
        (["对方: [照片] 楼道里堆着几个快递箱", "对方: 有你的吗"], [("实情", "有，我马上拿"), ("实情", "没我的"), ("问清楚", "上面写的谁")], "想问清是谁的", 0),
        (["对方: [聊天截图] 那个人说：你是不是又没带伞；TA自己说：你怎么知道", "对方: 我妈太了解我了"],
         [("接", "哈哈哈惯犯啊"), ("问", "所以带了没"), ("接", "阿姨怕是装监控了"), ("接", "下次我给你备一把")], "想跟你笑自己被看穿", 0),
        (["我: 我帮你拿吧", "对方: 真不用 我自己来"], [("收", "行"), ("收", "那有事喊我"), ("收", "好，你慢点")], "想自己来，别再争", 0),
        (["我: 想看电影还是去逛逛", "对方: 都行啊"], [("定", "那看电影"), ("定", "那我来挑"), ("问", "最近有想看的吗")], "想让你拿主意", 0),
        (["对方: 困了 先睡了"], [("收", "睡吧"), ("收", "晚安"), ("收", "好，明天聊")], "要睡了，别拖着", 0),
    ],
}

# 规矩越少越好：要求写进提示词，模型就开始推敲、憋金句，又慢又像 AI。该怎么回靠范例教，挑哪句靠本地规则。
INTRO = "你在替用户打字回微信，发出去就是他本人说的，要像他随手打的。"
REL_ROMANTIC = "你俩是「{rel}」，可以有温度、可以逗，但不油腻、不越界。"
REL_FRESH = "你俩{rel}，还没到暧昧。轻松自然就好，可以开玩笑，别撩、别叫得太亲。"
REL_OTHER = "你俩是「{rel}」，不是恋爱关系，严禁暧昧、撩人、过度亲昵，守住{rel}的分寸。"
REL_UNKNOWN = "还不清楚对方是谁，看聊天内容判断：是公事就按公事回，是熟人就随意点。严禁暧昧。"
# 只给私聊：先弄明白 TA 要什么，给的时候带上一点新东西。光附和（「哈哈那确实」）单看一句挺好，连着三轮就把天聊死了。
# 别再往这里加规矩，写得越细它想得越久；只在某种时候才要紧的，用下面 ASKED / LULL 这样碰上了才说的一句。
AIM = (
    "先想 TA 说这几句心里最想要什么，就给 TA 那个：想被夸就夸，累了就心疼，问你就直接答，话没说完就让 TA 说下去，不想聊就收住。"
    "给的时候带点新东西：一个打算、一句逗、一个具体的好奇都行，别光附和。"
)
ASKED = "TA 这几句里有问你的：第一条先正面答上，再带一句别的，没说过的细节别编。别反问回去，别打岔。"
# 「两次都去哪」「你谈过几个」：真答案只有用户自己知道。以前会替他编「千岛湖」，发出去就露馅
ASKED_OPEN = (
    "TA 问的要是他自己的事、上面又没写过（去过哪、是谁、多久、多少、什么牌子），真答案只有他知道，绝不能替他编一个："
    "先写不编也说得通的，再给一条开头让他自己接着打，用…结尾，比如「上次去的是…」。凡是你猜的，tag 一律写「猜」。要是在商量怎么安排，就直接出主意。"
)
DODGED = "你前面打听的那件事，TA 没答、反过来问你：就是不想说。别再问、也别解释为什么问，痛快放过，回到 TA 自己愿意聊的那件事上。"
LULL = "TA 只应了一声，这个话头快说完了。别再跟着附和：从前面聊过的事里挑一个没说完的接着聊，或者约 TA、起个新的。"
STYLE = (
    "顺着对方刚说的接，别把 TA 的话再说一遍，也别指挥 TA；问什么先答什么。连着发了好几条的，当一口气说完的来接，不用每条都回。"
    "一条就一句话，句末不打句号；真有两件事才用 || 隔成两个气泡。"
    "对方难受、生气、拒绝时不开玩笑，报喜时不泼冷水。"
)
NO_FABRICATION = "没说过的时间、地点、金额、经历严禁编造，推辞就直说，别替他编借口，也别写 XX。对方问他在干嘛、去不去、好不好，就写几种不同的实情让他挑。"
OUTPUT = "只输出 JSON，格式和前面的一样。"
TAIL = "（想到就写，别推敲，给 4 条不一样的，越短越好，最顺口的放最前面）"
TAIL_SOCIAL = "（先写 TA 想要什么（10 字内），再随手写 4 条不一样的，越短越好，最对 TA 心思的放最前面）"
TAIL_COACHED = "（先写 TA 想要什么（10 字内），再随手写 4 条：每条 4~12 个字，至少用上两种招，只接 TA 这几句，别说放谁身上都行的话；最对 TA 心思的放最前面）"
TAIL_OPENING = "（先写 TA 这时候最乐意看到哪一类消息（10 字内），再写 4 句开场：每句 4~12 个字，有由头，TA 看了马上有话回；别说在吗、早安这种空话，没说过的事别编）"
BLIND = "TA 发的{what}你看不到内容：别假装知道，只写放在什么{what}后面都说得通的。"
INCOMING_ONE = "对方最新一句：{text}"
INCOMING_MANY = "对方刚连着发了 {n} 条，都还没回："
TABOO = "【雷区】{taboo}。碰到就直说、推掉或换一个，别答应，也别只回个「行」。"
I_SPOKE_LAST = "现在轮到对方：最后一句是我自己说的，对方还没回。要写的是「再补一句」：承接我刚说的，不重复、不催、不假装对方刚说了话。"


class Prompt(str):
    """系统提示词 + 聊天范例。平时就是普通字符串，真正发请求时把 `shots` 插在中间。"""

    shots: List[Tuple[str, str]]

    def __new__(cls, text: str, shots: Sequence[Tuple[str, str]] = ()) -> "Prompt":
        obj = super().__new__(cls, text)
        obj.shots = list(shots)
        return obj


def incoming(texts: Sequence[str]) -> str:
    """TA 刚说的、还没回的：一条就一句话，连着好几条就排出来，当一口气说的。"""
    if len(texts) < 2:
        return INCOMING_ONE.replace("{text}", texts[-1] if texts else "")
    return INCOMING_MANY.replace("{n}", str(len(texts))) + "\n" + "\n".join(f"{i}. {t}" for i, t in enumerate(texts, 1))


def unseen(texts: Sequence[str]) -> str:
    """有没有看不到内容的图、听不到的语音；有就说清楚，别让模型装懂。"""
    for t in texts:
        if _has("unheard", t):
            return BLIND.replace("{what}", "语音")
        if _has("unseen", t):
            return BLIND.replace("{what}", "图")
    return ""


def shot_turns(group: str) -> List[Tuple[str, str]]:
    turns: List[Tuple[str, str]] = []
    for lines, replies, analysis, stop in _SHOTS[group]:
        # 先写 TA 想要什么，再写回复：想清楚了，写出来的才对得上
        answer = {
            "analysis": analysis,
            "replies": [{"tag": tag, "text": text} for tag, text in replies[:4]],
            "stop_loss_level": stop,
        }
        just_said: List[str] = []
        for line in reversed(lines):
            if not line.startswith("对方: "):
                break
            just_said.insert(0, line[4:])
        turns.append(("最近微信记录：\n" + "\n".join(lines) + "\n" + incoming(just_said), json.dumps(answer, ensure_ascii=False)))
    return turns


# 活教材顶上以后，这几道专教特殊情况的老范例还留着：陌生人打招呼、问到他自己的事、说不想联系
ALWAYS = {
    "dating": ("你以前谈过几个啊", "我们以后别联系了吧"),
    "fresh": ("你上次出去玩是去的哪", "我男朋友也喜欢这个", "你好呀"),
}


def special_turns(group: str) -> List[Tuple[str, str]]:
    keep = ALWAYS.get(group)
    return [t for t, s in zip(shot_turns(group), _SHOTS[group]) if keep is None or s[0][-1].split(": ", 1)[-1] in keep]


def shot_texts() -> List[str]:
    """所有范例里出现过的句子（查重用）。"""
    return [x for shots in _SHOTS.values() for lines, replies, _, _ in shots for x in [*(ln.split(": ", 1)[1] for ln in lines if ": " in ln), *(r[1] for r in replies)]]


def scene_group(scene: str, romantic: bool) -> str:
    if romantic:
        return "dating"
    return scene if scene in _SHOTS and scene != "dating" else "general"


def relation_rule(relationship: str, group: str) -> str:
    rule = {"dating": REL_ROMANTIC, "fresh": REL_FRESH, "general": REL_UNKNOWN}.get(group, REL_OTHER)
    return rule.replace("{rel}", relationship)


# ---------------------------------------------------------------- 生成后的收拾与把关
# 规则都写成数据：手机端（Shared/GoutouVoice.swift）读 `export()` 出来的同一份，两边挑出来的才一样。
# 只用 Python 和 ICU 都认的正则写法。

PATTERNS: Dict[str, str] = {
    # 安慰套话：只在恋爱、朋友、一般关系里扣。对老板说「辛苦了」、叫爸妈「早点睡」都很正常
    "comfort": r"辛苦了|早点(?:休息|睡)|好好(?:休息|照顾)|注意(?:身体|休息)|多喝(?:热)?水|别太(?:累|晚|拼)|照顾好自己|慢慢来|抱抱|心疼你"
    r"|会好(?:起来)?的|一切都会|没关系的|互相(?:靠|撑|陪)|(?:^| )我(?:一直|都)?在(?:呢|的|这|呀)?(?: |$)|我听着",
    # 「我陪你聊会」「跟我说说」真人也会说，只轻轻扣
    "there": r"我(?:会|一直)?陪(?:着)?你(?:聊|待|坐|到|说说话| |$)|(?:硬|自己|一个人)(?:在)?(?:扛|撑|憋)|说给我听|跟我说说",
    "bookish": r"犒劳|功不可没|顺其自然|你值得|治愈|满满的|仪式感|一番|不妨|难免|毕竟|可谓|格外|倍感|惬意|奢侈|松弛"
    r"|情绪价值|理解你|尊重你|陪伴|温柔以待|未来可期|名不虚传|也(?:算)?是一种|不失为",
    "lecture": r"说明(?:你|他|她|人家|这)|这证明|意味着|本来就是|生活就是|总会(?:好|过去|有)",
    "either_or": r"(?:是|去|来).{2,6}还是.{2,8}$",
    "body_joke": r"胖|长肉|减肥|体重|[几十百]斤|显老|年纪|大龄|丑|黑了|皱纹|痘",
    "modal": r"[呀呢哦啦喔~～]",
    # 私聊里的套路话：五千多句标注里反复被认出来、又没有一句得满分的（同事说「我记下了」很正常，所以只管私聊）
    "stock": r"^你猜|^不告诉你|(?:记|收|存)(?:下|着)了?$|账上|[你我]负责|(?:^|[ ，])我认(?:了|罚|输|栽)?$|憋着|不许|不准|批准",
    # 「我叫XX」「我叫【你名字】」：留着空让用户自己填，不能当成品给
    "blank": r"[XxＸ]{2,}|某某|[【】]|[\[［(（](?:你|我|他|她)?的?(?:名字|姓名|称呼|昵称|地点|地址|时间|城市|店名)|你名字",
    "hurt": r"难过|难受|想哭|哭了|感冒|发烧|住院|好疼|头疼|头好痛|胃疼|失恋|分手|去世|没考过|没过|被骂|委屈|崩溃|想家|撑不住|不想活|压力好大",
    "care": r"病|感冒|发烧|疼|痛|难受|吐|晕|哭|睡不着|想家|受伤|摔|住院",
    "brush_off": r"^(?:在忙|忙|有事|没空|睡了|先睡了|累了|嗯+|哦+|好的?|行吧?|随便|再说)[。.!！~～ ]*$|太忙|没空|下次吧|再说吧|改天吧|不想动|先这样|先忙",
    "dead_end": r"^(?:(?:好|行|嗯|哦|对|是|收到|知道了|没事|那就好|挺好|不错|真好|我也是|可以)(?:的|啊|呀|吧|嘞)?[ 　]*)+$"
    r"|^.{0,3}(?:就好|就行)$|^总算.{1,5}了$|^(?:好|行|嗯)?[ ]?(?:那)?你(?:先)?(?:忙|睡|歇着|休息|去)吧?$|^那不.{1,3}了$",
    "question": r"[?？吗么呢]$|[没不]$|啥|什么|咋|怎么|哪|几|多久|多少|谁",
    # 在问我：得先答上，光反问一句最招人烦（「我问你呢，又问我」）
    # 「还没」「我还在加班呢」「别这样嘛」「不知道吃啥」不是在问
    "asks_me": r"(?:[?？]|吗|了没有?|了不|[^还也都就真我你从]没|[^我才并也还都就要可偏从]不|(?:方便|有空|在家|在忙|[到吃睡醒起完班]了)嘛"
    r"|(?:你|人|然后|结果|后来|他|她|它|照片|图)呢)[啊呀]?[~～!！\s]*$"
    r"|^(?!.*(?:不知道|不晓得|忘了|忘记|没想好|随便|没什么|没啥|无所谓|怎么说呢))(?:.*你.{0,10}(?:啥|什么|咋|怎么|哪|几|多久|多少|谁)"
    r"|.*(?:有没有|是不是|会不会|能不能|要不要|想不想|好不好|行不行|去不去|喜不喜欢)"
    r"|.*(?:啥|什么|干嘛|哪[儿里个家天种些部款]?|谁|多久|多少|(?<!好)几[点个次天])(?:的|啊|呀|呢|了|你|来着|时候|度)*[~～!！\s]*$"
    r"|.*(?:几点|几号|多久|哪天|什么时候).{0,3}$|.*(?:啥|什么|哪|谁|几).*来着|(?:那|所以)?(?:为什么|为啥|咋|怎么))",
    # 问的是具体是哪、是谁、多少，不是「去不去」。「怎么了」「在干啥」「怎么办」不算
    "asks_open": r"(?:(?<![干忙])(?:啥|什么)|咋|怎么|哪(?!怕|有)|(?<!好)几|多久|多少|多大|多高|谁)(?!了|办|样|意思)",
    "answer_start": r"^(?:还?没|有|在|是|不|会|能|行|好|对|嗯|哪有|刚|正|都|就|早)",
    # 光应一声、没给新内容的：不是不想聊，是上一句没东西可接
    "lull": r"^(?:哈+|嘿+|呵+|嘻+|是(?:啊|呀|的|吧)?|对(?:啊|呀|的)?|确实|真的|笑死(?:我了)?|\[表情\]|[，,。.!！~～…\s\U0001F300-\U0001FAFF])+$",
    "bye": r"晚安|先睡|睡了|去睡|先忙|去忙|先下|拜拜|回头聊|明天(?:再)?聊|先这样",
    "unheard": r"^\[语音",
    "unseen": r"^\[(?:图片|动画表情|表情|视频)\]$",
}
QUIPS: List[str] = [
    r"(.{2,4})归\1",
    r"(.{2,3})就(?:说|是|直说)?\1",
    r"(.{2,3}).{1,4}还是\1",
    r"(.{1,2})[^ ]{1,5}不(?:太|怎么)?\1",
    r"不是.{1,8}(?:而是|[ ,，]是|就是)",
    r"(?:没事|不怕|不要紧|无所谓|不重要|没关系).{1,8}就(?:行|好|够了)$",
    r"藏不住的$",
    r"负责(?:逗|哄|陪|让|照顾|开心|貌美)",
]
JOKING_TAGS = ("逗", "调侃", "打趣", "吐槽", "自嘲", "装傻", "损", "玩笑", "接梗", "反怼", "回嘴")
FUNCTION_CHARS = "的了吗呢吧啊呀哦嗯是在就都也还不没有这那个和跟你我他她它们一么什怎几多大小上下来去到说想要会能可以好真太很再又才把给让被得着过里后前时候天年月日点今明昨现"
WORK_GROUPS = ("workplace", "negotiation")
SOCIAL_GROUPS = ("dating", "fresh", "friendship")
WANT_FIRST_GROUPS = SOCIAL_GROUPS + ("general",)  # 先写 TA 想要什么再回的
TOO_AI = 4
# 挑选就一条：照模型自己排的先后。两千多句盲评试过长短、常不常见、两份像不像、复述、动作错开，加哪一样都更差；
# 每一遍的头一句最准，越往后越水。本地只拦硬伤、去重，和下面这一条：
ASKED_ENOUGH = 3.0  # 已经连着问了两句，问句往后挪几位，不然成查户口了
LAST_RESORT = 10.0  # TA 在问你，光反问的、替你猜的：别的都用完了才轮到

_RE = {name: re.compile(pattern) for name, pattern in PATTERNS.items()}
_QUIP_RE = [re.compile(pattern) for pattern in QUIPS]
_FUNCTION_CHARS = set(FUNCTION_CHARS)
_EDGE_PUNCT = "。，、；：,.;:"
GUESS = "猜"  # 模型自己标的：这条是替用户猜的，往后放
STARTER = "…"  # 用它结尾的是半句开头，留给用户自己填完；手机填进输入框时会去掉它


def _has(name: str, text: str) -> bool:
    return bool(_RE[name].search(text))


def _plain(text: str) -> str:
    return re.sub(r"[^\w]", "", str(text or ""))


def _shared_run(a: str, b: str) -> int:
    """最长的一段连续相同文字。"""
    best, prev = 0, [0] * (len(b) + 1)
    for ca in a:
        row = [0] * (len(b) + 1)
        for j, cb in enumerate(b, 1):
            if ca == cb:
                row[j] = prev[j - 1] + 1
                best = max(best, row[j])
        prev = row
    return best


def polish(text: str) -> str:
    """收拾标点：去掉句号和多余的标点，太长的拆成两个气泡。只动标点，不改字；逗号和空格照它写的留着，真人也是混着用。"""
    bubbles: List[str] = []
    for raw in re.sub(r"[.。]{3,}|…+", STARTER, str(text or "")).split(BUBBLE):
        line, joint = "", " "
        for piece in re.split(r"([，,。；;]+)", raw):
            if piece and piece[0] in "，,。；;":
                joint = "，" if piece[0] in "，," else " "
                continue
            part = piece.strip(" " + _EDGE_PUNCT)
            if not part:
                continue
            if not line:
                line = part
            elif len(line) + len(part) <= 11:
                line += joint + part
            else:
                bubbles.append(line)
                line = part
        if line:
            bubbles.append(line)
    bubbles = [re.sub(r"[!！]{2,}", "！", b) for b in bubbles]
    if len(bubbles) > 2:
        bubbles = [bubbles[0], " ".join(bubbles[1:])]
    return BUBBLE.join(bubbles)


def typing_habits(own: Sequence[str]) -> Dict[str, Any]:
    """用户自己怎么打标点、说「什么」还是「啥」。军师写的不算；样本不够的那一项就不管。"""
    texts = [t for t in (str(x or "").strip() for x in own) if t and not t.startswith("[")]
    halves = [t for t in texts if re.search(r"[\u4e00-\u9fff][，, ]+[\u4e00-\u9fff]", t)]
    asks = [t for t in texts if _has("question", t)]
    out: Dict[str, Any] = {"swap": []}
    if len(halves) >= 6:
        out["comma"] = sum(bool(re.search(r"[，,]", t)) for t in halves) / len(halves)
    if len(asks) >= 6:
        out["mark"] = sum(bool(re.search(r"[?？]$", t)) for t in asks) / len(asks)
    for formal, casual in (("什么", "啥"), ("怎么", "咋")):
        a, b = sum(formal in t for t in texts), sum(casual in t for t in texts)
        if a + b >= 4 and not (a and b):  # 只用其中一种的人，突然换一种就不像他了
            out["swap"].append((casual, formal) if a else (formal, casual))
    return out


def dress(text: str, habits: Optional[Dict[str, Any]]) -> str:
    """换成用户自己的打字习惯：收到的人看惯了他怎么打标点、怎么说话。"""
    if not habits:
        return text
    for old, new in habits.get("swap") or []:
        text = text.replace(old, new)
    bubbles = text.split(BUBBLE)
    comma, mark = habits.get("comma"), habits.get("mark")
    for i, b in enumerate(bubbles):
        if comma is not None and comma >= 0.7:
            b = re.sub(r"(?<=[\u4e00-\u9fff]) +(?=[\u4e00-\u9fff])", "，", b)
        elif comma is not None and comma <= 0.3:
            b = re.sub(r"[，,]", " ", b)
        if mark is not None and mark >= 0.7 and _has("question", b) and re.search(r"[\u4e00-\u9fff]$", b):
            b += "？"
        elif mark is not None and mark <= 0.3:
            b = re.sub(r"[?？]+$", "", b) or b
        bubbles[i] = b
    return BUBBLE.join(bubbles)


def smell(text: str, last_other: str = "", group: str = "dating", roomy: bool = False) -> Tuple[int, List[str]]:
    """AI 味扣分：0 最像人，到 `TOO_AI` 就不用。返回（扣分，原因）。

    `roomy`：照着活教材写的，说得具体就会长一点，长度放宽三个字。
    """
    bubbles = [b for b in str(text or "").split(BUBBLE) if b.strip()]
    flat = " ".join(bubbles)
    last = str(last_other or "")
    why: List[Tuple[int, str]] = []
    work = group in WORK_GROUPS
    longest = max((len(_plain(b)) for b in bubbles), default=0) - (3 if roomy else 0)
    if longest > (18 if work else 14):
        why.append((3, "单个气泡太长"))
    elif longest > (14 if work else 11):
        why.append((1, "偏长"))
    if len(_plain(flat)) > (26 if work or roomy else 20):
        why.append((2, "整条太长"))
    pieces = [len(_plain(c)) for c in re.split(r"[\s，,。；;！!？?]+", flat) if _plain(c)]
    if len(pieces) == 2 and min(pieces) >= 5 and not _has("question", flat):  # 「答一句，再问一句」不算
        why.append((1 if roomy else 3 if max(pieces) - min(pieces) <= 3 else 2, "半句配半句"))
    elif len(pieces) >= 3:
        why.append((2, "一口气三段"))
    if _has("blank", flat):
        why.append((9, "留了空"))
    if any(r.search(flat) for r in _QUIP_RE):
        why.append((4, "金句腔"))
    if _has("either_or", flat):
        why.append((2, "二选一反问"))
    if not work and group != "family":
        if _has("comfort", flat):
            why.append((4, "安慰套话"))
        elif _has("there", flat):
            why.append((1, "陪伴腔"))
    if group in SOCIAL_GROUPS and _has("stock", flat):
        why.append((4, "套路话"))
    if _has("bookish", flat):
        why.append((3, "书面词"))
    if _has("lecture", flat):
        why.append((3, "讲道理"))
    if group == "dating" and _has("body_joke", flat) and not _has("body_joke", last):
        why.append((4, "拿长相体重开玩笑"))
    echo = _shared_run(_plain(flat), _plain(last))
    if echo >= 4 or (echo == 3 and 2 * echo >= len(_plain(flat))):
        why.append((2, "复述对方的话"))
    if len(_RE["modal"].findall(flat)) >= 2:
        why.append((1, "语气词堆着"))
    return sum(points for points, _ in why), [reason for _, reason in why]


def is_brush_off(last_other: str) -> bool:
    """对方在敷衍或推掉：这时候短短收住才对。"""
    return _has("brush_off", str(last_other or "").strip())


def _is_joke(tag: str) -> bool:
    return any(t in str(tag or "") for t in JOKING_TAGS)


def mood_cost(text: str, tag: str, last_other: str, group: str) -> float:
    """时机不对：TA 难受时开玩笑，TA 在敷衍时还追问。"""
    last, tag = str(last_other or ""), str(tag or "")
    cost = 2.0 if _has("hurt", last) and _is_joke(tag) else 0.0
    if group in SOCIAL_GROUPS and is_brush_off(last) and _has("question", str(text or "")) and tag not in ("收", "逗"):
        cost += 2.0
    return cost


def _gist(text: str) -> set:
    return {ch for ch in _plain(text) if ch not in _FUNCTION_CHARS}


def says_the_same(a: set, b: set) -> bool:
    """实义字大半一样，就是在说同一件事。"""
    return min(len(a), len(b)) >= 2 and len(a & b) >= 0.6 * min(len(a), len(b))


def _says_it_again(a: Dict[str, Any], picked: Sequence[Dict[str, Any]]) -> bool:
    if a["text"].endswith(STARTER) and any(x["text"].endswith(STARTER) for x in picked):  # 留给自己填的，一条就够
        return True
    for x in picked:
        short, full = sorted((a["_plain"], x["_plain"]), key=len)
        if says_the_same(a["_gist"], x["_gist"]) or (len(short) >= 2 and short in full):
            return True
    return False


def choose(
    cards: Sequence[Dict[str, Any]],
    last_other: str,
    group: str,
    limit: int = 3,
    pinned: int = 0,
    ask_streak: int = 0,
    roomy: bool = False,
) -> List[Dict[str, Any]]:
    """从写好的候选里拿三条：照先后来，拦掉 AI 腔和时机不对的，同一个意思只留一条。`pinned`：前几条已经上屏，不能动。"""
    pool = []
    asked = group in WANT_FIRST_GROUPS and is_asking_me(last_other)
    for i, c in enumerate(cards):
        text, tag = str(c.get("text") or ""), str(c.get("tag") or "")
        cost = i + mood_cost(text, tag, last_other, group) * 2
        if GUESS in tag or (asked and _only_asks_back(text)):
            cost += LAST_RESORT
        if group in SOCIAL_GROUPS and ask_streak >= 2 and _has("question", text.replace(BUBBLE, " ").strip()):
            cost += ASKED_ENOUGH
        pool.append(dict(c, _smell=smell(text, last_other, group, roomy)[0], _cost=cost, _gist=_gist(text), _plain=_plain(text)))
    picked, rest = pool[:pinned], pool[pinned:]
    # 像人的不够 3 条就少给，也不拿 AI 腔凑数；一条都没有时留下最轻的那条
    clean = [c for c in rest if c["_smell"] < TOO_AI] or ([] if picked else sorted(rest, key=lambda c: c["_smell"])[:1])
    alike: List[Dict[str, Any]] = []
    for c in sorted(clean, key=lambda c: c["_cost"]):
        if len(picked) < limit:
            (alike if _says_it_again(c, picked) else picked).append(c)
    picked += alike[: max(0, limit - len(picked))]  # 意思不一样的凑不满三条，才拿换个说法的补
    if picked and not pinned and picked[0]["text"].endswith(STARTER):  # 半句开头不能直接发，不摆第一个
        whole = next((c for c in picked if not c["text"].endswith(STARTER) and c["_cost"] < LAST_RESORT), None)
        if whole:
            picked.remove(whole)
            picked.insert(0, whole)
    return [{k: v for k, v in c.items() if not k.startswith("_")} for c in picked]


def is_asking_me(last_other: str) -> bool:
    """TA 刚说的几句里有没有在问我。"""
    return any(_has("asks_me", line.strip()) for line in str(last_other or "").splitlines() if not line.strip().startswith("["))


_DODGE_RE = re.compile(
    r"问(?:这|那|这个|那个)?.{0,4}(?:干嘛|干啥|干什么|做什么|做啥)|(?:干嘛|干啥|怎么)(?:问|打听)(?:这|那|起|我)|别打听|查户口|不告诉|^保密|(?<!都)不想说(?!话)|不报|问(?:这|那)么(?:多|细)"
)
_RETOLD_RE = re.compile(r"[问叫让]我|我说|[他她]说|跟我说")  # 「室友问我周六干嘛」是在转述别人的话
_THROWN_BACK_RE = re.compile(r"^(?:咋了|怎么了|咋|干嘛|干啥)(?:[ ，,？?]|$)")


def is_dodging(said: Sequence[str], mine: str) -> bool:
    """TA 不想说我打听的事：「问这干嘛」「不告诉你」；或者我刚问完，TA 只反问一句「咋了」。`mine`：TA 说这几句之前，我最后说的那句。"""
    asked = _has("question", mine.strip()) or bool(re.search(r"嘛$|多[大高重]", mine.strip()))
    return any((_DODGE_RE.search(t.strip()) and not _RETOLD_RE.search(t)) or (asked and _THROWN_BACK_RE.search(t.strip())) for t in said)


def is_lull(said: Sequence[str], mine: str) -> bool:
    """TA 只应了一声，又不是在答我的问题、也不是在道别：这个话头快说完了。`mine`：TA 应这一声之前，我最后说的那句。"""
    return len(said) == 1 and _has("lull", said[0].strip()) and not _has("question", mine.strip()) and not _has("bye", mine)


def _only_asks_back(text: str) -> bool:
    """光反问、没回答：「你都带啥」。「还没，你呢」是答完再问，不算。"""
    flat = str(text or "").replace(BUBBLE, "，").strip()
    if len([p for p in re.split(r"[\s，,。；;！!]+", flat) if _plain(p)]) != 1:
        return False
    return _has("question", flat) and not _has("answer_start", flat)


def good_enough_first(card: Dict[str, Any], last_other: str, group: str, roomy: bool = False) -> bool:
    """快的那份头一句写完就先上屏：没有 AI 腔、时机也对、问的答上了就行，不用等写齐。"""
    text = str(card.get("text") or "")
    if text.endswith(STARTER) or GUESS in str(card.get("tag") or "") or (group in WANT_FIRST_GROUPS and is_asking_me(last_other) and _only_asks_back(text)):
        return False
    return smell(text, last_other, group, roomy)[0] < 2 and mood_cost(text, str(card.get("tag") or ""), last_other, group) == 0


def tactic_only(cue: str) -> str:
    """秘籍只借思路：例句、字数要求全去掉，免得把它的书面腔带进来。"""
    s = re.sub(r"「[^」]*」|（[^）]*）|\([^)]*\)", "", str(cue or ""))
    keep = [p for p in re.split(r"[，。；]", s) if p.strip() and not re.search(r"\d+\s*[~～\-]?\s*\d*\s*字|例句|正例", p)]
    return "，".join(keep)[:80]


def habit_line(own_messages: Sequence[str], same_person: bool = True) -> str:
    """用户本人平时怎么打字：长短、语气词、常挂嘴边的短词。样本太少就不说，免得学歪。

    `same_person=False`：这些话是对别人说的，只看长相，口头禅不带——对对象常说的「老婆」绝不能混进给别人的回复。
    """
    texts = [t for t in (str(x or "").strip() for x in own_messages) if t and not t.startswith("[")]
    if len(texts) < 15:
        return ""

    def rate(pattern: str) -> float:
        return sum(bool(re.search(pattern, t)) for t in texts) / len(texts)

    sizes = sorted(len(_plain(t)) for t in texts)
    bits = [f"一条大概 {max(1, sizes[len(sizes) // 2])} 个字"]
    haha, modal = rate("哈哈"), rate("[呀呢哦啦嘛]$")
    bits.append("爱用「哈哈」" if haha >= 0.12 else ("几乎不发「哈哈」" if haha <= 0.02 else ""))
    bits.append("爱带语气词" if modal >= 0.25 else ("很少带语气词" if modal <= 0.06 else ""))
    bits.append("会打句号" if rate("。$") >= 0.3 else "")
    if same_person:
        short = Counter(t for t in texts if len(_plain(t)) <= 3 and not re.search(r"[0-9A-Z]", t))
        pet = [t for t, n in short.most_common(6) if n >= 3]
        bits.append("常说 " + " / ".join(pet) if pet else "")
    return "用户平时：" + "，".join(b for b in bits if b)


# ---------------------------------------------------------------- 给手机端的同一份数据

# 两边都要算出一样结果的样例。改了规则就重新导出：python tools/export-voice.py
_VECTOR_TEXTS: List[Tuple[str, str, str]] = [
    ("没事，陪妈妈要紧，改天再约", "周六我妈突然要来", "dating"),
    ("嘴硬归嘴硬，笑可是藏不住的", "谁要你管", "dating"),
    ("卖相不重要 好吃就行", "卖相有点惨哈哈哈", "dating"),
    ("人麻了说明你使了全力", "人麻了", "dating"),
    ("想家就说想家", "突然有点想家", "dating"),
    ("舍不得睡还是舍不得我", "都一点了", "dating"),
    ("这个行听着不太行", "行 你忙你的吧", "dating"),
    ("你是去看海还是看人头", "国庆去的 人巨多", "dating"),
    ("吃面还是吃饭", "饿了", "dating"),
    ("吃完就躺 不怕长肉", "吃了", "dating"),
    ("我在", "睡不着", "dating"),
    ("我在公司", "你在哪", "dating"),
    ("我陪你去", "没人陪我去", "dating"),
    ("我陪你聊会儿", "睡不着", "friendship"),
    ("早点睡", "我还在收拾", "family"),
    ("辛苦了", "方案改完了", "workplace"),
    ("辛苦了", "今天好累", "dating"),
    ("分人", "你对谁都这么好吗", "dating"),
    ("手还抖吗", "人麻了", "dating"),
    ("行||烤肉先欠着", "周六我妈突然要来", "dating"),
    ("合同我这边改不了 得走流程 我先去问问法务那边的意见再回您", "能改吗", "negotiation"),
    ("好呀好呀 那周六见啦", "周六见", "dating"),
    ("晚上庆祝一下！！！", "我升职了", "friendship"),
    ("行 你先忙", "在忙", "fresh"),
    ("我也想去。下次叫我", "周末去露营", "fresh"),
    ("好，，那你忙；。", "先忙了", "friendship"),
    ("我叫XX 你呢", "怎么称呼", "fresh"),
    ("这句我记下了", "你真好", "dating"),
    ("好 记下了", "周五前给我", "workplace"),
    ("上次去的是...", "你上次去的哪", "fresh"),
    ("说来话长……||改天聊", "怎么了", "friendship"),
]


def export() -> Dict[str, Any]:
    cards = [
        {"tag": "逗", "text": "挤瘦了没"}, {"tag": "问", "text": "哪个沙滩"}, {"tag": "接", "text": "到家就好"}, {"tag": "收", "text": "好"},
        {"tag": "回扣", "text": "那只鸭子到家没"}, {"tag": "约", "text": "下次带我去"}, {"tag": "接", "text": "累了就瘫着，我隔空给你盖被子"},
        {"tag": "问", "text": "明天几点起"}, {"tag": "接", "text": "快歇会儿"}, {"tag": "约", "text": "下次去也带我"},
    ]
    picks = []
    for group, last, streak in (
        ("dating", "到家啦", 0), ("dating", "到家啦", 2), ("fresh", "到家啦", 2), ("dating", "在忙", 0),
        ("dating", "头好痛", 0), ("friendship", "今天累死了\n到家啦", 0), ("workplace", "到家啦", 2),
    ):
        rows = [{"tag": c["tag"], "text": polish(c["text"])} for c in cards]
        got = choose(rows, last, group, ask_streak=streak)
        picks.append({"group": group, "last": last, "ask_streak": streak, "expect": [c["text"] for c in got]})
    # TA 在问你：光反问的、替你猜的往后放，半句开头只留一条、不摆第一个
    asked = [
        {"tag": "问", "text": "你都去哪"}, {"tag": "猜", "text": "去的千岛湖"}, {"tag": "开头", "text": "上次去的是…"}, {"tag": "开头", "text": "去的是…"},
        {"tag": "实情", "text": "好久没出门了，你呢"}, {"tag": "实情", "text": "都在附近转转"},
    ]
    for group, last in (("fresh", "你上次出去玩是去的哪"), ("workplace", "上次开会是在哪"), ("fresh", "刚到家")):
        picks.append({"group": group, "last": last, "ask_streak": 0, "cards": asked, "expect": [c["text"] for c in choose(asked, last, group)]})
    return {
        "prompt": {
            "intro": INTRO, "rel_romantic": REL_ROMANTIC, "rel_fresh": REL_FRESH, "rel_other": REL_OTHER, "rel_unknown": REL_UNKNOWN,
            "aim": AIM, "style": STYLE, "no_fabrication": NO_FABRICATION, "output": OUTPUT, "tail": TAIL, "tail_social": TAIL_SOCIAL,
            "taboo": TABOO, "i_spoke_last": I_SPOKE_LAST, "blind": BLIND, "incoming_one": INCOMING_ONE, "incoming_many": INCOMING_MANY,
            "asked": ASKED, "asked_open": ASKED_OPEN, "lull": LULL,
        },
        "shots": {group: [list(turn) for turn in shot_turns(group)] for group in _SHOTS},
        "patterns": PATTERNS,
        "quips": QUIPS,
        "joking_tags": list(JOKING_TAGS),
        "asked_enough": ASKED_ENOUGH,
        "last_resort": LAST_RESORT,
        "function_chars": FUNCTION_CHARS,
        "work_groups": list(WORK_GROUPS),
        "social_groups": list(SOCIAL_GROUPS),
        "want_first_groups": list(WANT_FIRST_GROUPS),
        "too_ai": TOO_AI,
        "vectors": {
            "lines": [{"text": t, "last": last, "group": g, "polished": polish(t), "smell": smell(polish(t), last, g)[0]} for t, last, g in _VECTOR_TEXTS],
            "cards": cards,
            "picks": picks,
        },
    }
