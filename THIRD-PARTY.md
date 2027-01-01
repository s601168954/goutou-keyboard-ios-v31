# 第三方数据与代码

## 九键拼音词库

`Keyboard/pinyin-chars.tsv` 与 `Keyboard/pinyin-words.tsv` 由 [`tools/fetch-pinyin-data.py`](tools/fetch-pinyin-data.py)
从下面三份 **MIT 许可** 的数据生成（生成结果入库，构建时不需要联网）：

| 来源 | 用它的哪部分 | 许可 |
|---|---|---|
| [fxsjy/jieba](https://github.com/fxsjy/jieba)（`jieba/dict.txt`） | 词语 + 词频 —— 候选的**常用度排序**全靠它 | MIT |
| [mozillazg/pinyin-data](https://github.com/mozillazg/pinyin-data)（`pinyin.txt`） | 单个汉字 → 拼音（含多音字） | MIT |
| [mozillazg/phrase-pinyin-data](https://github.com/mozillazg/phrase-pinyin-data)（`pinyin.txt`） | 词语 → 拼音，修正多音字（银行 yín háng） | MIT |

## 语言模型与整句词库（v5.0.21 起）

`Keyboard/Resources/LexiconPro/*.bin` 由 [`tools/build-lm-assets.py`](tools/build-lm-assets.py) 生成，来源是 LCCC-base（MIT）、KdConv 与 CrossWOZ（Apache-2.0）、[rime-wanxiang](https://github.com/amzxyz/rime-wanxiang)（CC-BY-4.0，© amzxyz 及贡献者，有改动）、pinyin-data（MIT）。署名、用法和风险见 [`docs/LM_CORPUS_AND_LICENSES.md`](docs/LM_CORPUS_AND_LICENSES.md)。

（v5.0.15–v5.0.20 用过的 letiantian/Pinyin2Hanzi（MIT）已不再使用。）

## 拼音词库的生成方式

生成脚本做了三件事：去声调统一成 ASCII 拼音；用词频给候选排序；把结果压成两份 TSV
（`#rank` 行是全局常用度排序，用来把不同音节的候选字混排）。

## 军师人格与上游基础项目

- 本项目初始最小工程骨架参考自上游项目 [`wennnjieee/goutou-keyboard-ios`](https://github.com/wennnjieee/goutou-keyboard-ios)（基于 `tiantianlaolao/ios-cicd-no-mac` 的 CI 思路）。
- 军师实战指南与知识库参考源自 [`shengjidaguai-china/goutoujunshi`](https://github.com/shengjidaguai-china/goutoujunshi)（`Keyboard/GoutouSkill.md` 与 `SkillKB` 离线索引）。
- `v5.0.13` 深度整合的 30 篇「高手实战」Skill 方法论体系（`tools/master_skills/*.md`）在经典关系心理学、谈判学与沟通学研究基础上，调研并致谢以下开源社区项目的方法论框架启发（全部正文与正反对话范例均为独立原创编写，未直接拷贝受版权保护原文）：
  - [`YixiaJack/dating-master-skill`](https://github.com/YixiaJack/dating-master-skill)（MIT — Grice 语用学、Spence 信号博弈与依恋分析框架）
  - [`863401402/she-love-me`](https://github.com/863401402/she-love-me)（MIT — 双阈值关系危险预警与止损红线思路）
  - [`WUMING-H/love-reply`](https://github.com/WUMING-H/love-reply)（MIT — 微信口语长度指标、中文潜台词陷阱与策略差异化双闸门思路）
  - [`Stanley-baby/love-expert`](https://github.com/Stanley-baby/love-expert)（MIT — 模糊关系五步博弈与废物测试实战分类）
  - [`cozer-1024/openclaw-relationship-coach`](https://github.com/cozer-1024/openclaw-relationship-coach)（MIT — 聊天四步法与女生类型细分视角）
  - [`lgl1996521/love-advise-skill`](https://github.com/lgl1996521/love-advise-skill)（MIT — 社交软件黄金窗口与表白时机清单）
  - [`replyher/replyher-skill`](https://github.com/replyher/replyher-skill)（MIT — 纯正文零标签回复输出规范）
  - [`nelonmelons/dating-coach-skill`](https://github.com/nelonmelons/dating-coach-skill)（MIT — 证据分级约会与翻车恢复框架）
  - 其余公开社区实战框架灵感参考（仅参考分类维度与方法论思路，不复刻原文）：`Mayuqi-crypto/HowToGetAlongWithGirls`（三级止损模型与翻车急救场景）、`yubowen123/guanxi-skills`（长期关系冲突五分型）、`ddyuan-spec/dating-coach-skill`（反朋友区前提与请客双向投资）、`a16689525392-prog/Claude-Code-skill`（主导式语言与六级调情升级梯）。
- 上述第三方及上游部分归各自原作者所有；本仓库中新增与重构的全部代码、界面、架构、提示词系统与原创资源均受根目录 [`LICENSE`](LICENSE) 保护（**保留所有权利，禁止二开、分发与商用**）。
