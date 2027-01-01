# 语言模型的语料与许可证

`Keyboard/Resources/LexiconPro/` 下四个文件由 [`tools/build-lm-assets.py`](../tools/build-lm-assets.py) 生成。仓库里只有统计结果（词、词频、2/3 元概率），不含任何原始对话。

许可证为 2027-01-01 在各上游仓库核对的结果。

| 来源 | 用了什么 | 许可证 |
|---|---|---|
| [LCCC-base](https://github.com/thu-coai/CDial-GPT)（[数据](https://huggingface.co/datasets/thu-coai/lccc)） | 训练集，约 682 万段中文闲聊，统计 2/3 元 | MIT |
| [KdConv](https://github.com/thu-coai/KdConv) | 训练集，计数权重 2 | Apache-2.0 |
| [CrossWOZ](https://github.com/thu-coai/CrossWOZ) | 训练集，计数权重 3 | Apache-2.0 |
| [rime-wanxiang](https://github.com/amzxyz/rime-wanxiang) | `zi`、`jichu`、`duoyin` 三个词典：词、读音、词频 | **CC-BY-4.0，须署名并注明有改动** |
| [pinyin-data](https://github.com/mozillazg/pinyin-data)、[phrase-pinyin-data](https://github.com/mozillazg/phrase-pinyin-data) | 字、词读音 | MIT |

**rime-wanxiang 署名**：词典数据 © amzxyz 及 rime-wanxiang 贡献者，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 使用；本项目去掉声调、筛选词条、重新计算频率并转成二进制。

**论文引用**：LCCC — Wang et al., *A Large-Scale Chinese Short-Text Conversation Dataset*, NLPCC 2020（[arXiv:2008.03946](https://arxiv.org/abs/2008.03946)）。

## 要知道的风险

- LCCC 的原文来自公开社交平台。作者按 MIT 发布，同时声明用途是促进对话研究，且不保证内容都清洗干净。自用没有问题；若要上架或商用，先找懂行的人看一遍。
- 训练前去掉了网址、邮箱、@ 名字、5 位以上数字和联系方式。

## 防止作弊

- 各语料的验证集、测试集不参与训练；开发集 `eval-dev.tsv` 里的句子从训练语料中剔除。
- 考卷 `eval-open.tsv` 生成时从不读取；CI 用 `check_overlap.py` 检查整句重合率，超过 3% 就失败。

## 要不要换成 librime

结论：**现在不换**。

| | 现在的引擎 | librime |
|---|---|---|
| 许可证 | 自有 | BSD-3-Clause，可用 |
| 接入成本 | 无 | 要交叉编译 C++ 及 Boost、LevelDB、marisa、OpenCC 等依赖 |
| 键盘内存 | Linux 上实测约 82MB（含测试程序，真机未测） | 未测；万象的语法模型文件自身有 287MB，键盘扩展基本放不下 |
| 个人词库、联系人名、跳过首选降权 | 已做好 | 要重写一层 |

什么时候重新考虑：真机试用后九键首选仍明显不够用，并且已经确认瓶颈在解码器，不在语料。
