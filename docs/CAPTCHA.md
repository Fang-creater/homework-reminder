# 验证码识别：借鉴与现状

## 参考的项目

[dee1024/pytorch-captcha-recognition](https://github.com/dee1024/pytorch-captcha-recognition)（★1227，2018–2020）
是一个**训练流程**：

- 用 `ImageCaptcha` **自己生成**验证码（数字/大写字母），文件名即标签；
- 一个端到端 CNN（4 个字符位置 × one-hot 分类，不需要切割/预处理）；
- 用自己的数据训练，在自己的同款验证码上 4 位纯数字能到 99.99%，字母混合约 96%；
- 仓库**不包含训练好的模型**（没有 `model.pkl`），也不包含华科的验证码样本。

结论：**它的准确性来自「训练数据和被测验证码是同一套生成器」**。直接拿它的代码/思路不能识别 HUSTPass 的验证码，
因为字体、颜色、干扰方式都不一样；要做得好，必须用**真实 HUSTPass 验证码 + 标签**训练，或者复刻出同样的生成器。

## 我们实际看到的 HUSTPass 验证码

抓 `https://pass.hust.edu.cn/cas/code` 的样本：**GIF，90×58，白底、4 位纯数字、每个数字颜色不同、
带轻微旋转/粘连和细小干扰**（例如 `8 6 ? 1` 上面还有个很小的干扰字符）。所以它是「彩色数字」型，不是字母。

## 当前版本已经做的改进（不需要训练）

- 预处理变体从 4 个扩到 7 个：放大 4×、灰度+对比度、**提高饱和度**（白底彩色数字更突出）、
  3 档二值化阈值、反色；
- 多候选（每个变体取 topCandidates(3)）按置信度排序；
- **数字纠错**：`O→0, I/L→1, S→5, B→8, G→6, Z→2, A→4, T→7`，HUSTPass 是纯数字，这一步能救回不少 OCR 误识；
- 长度 4 优先；识别失败仍然回退手输，不会死循环提交。
- 相关代码：`Core/CaptchaOCR.swift`，采集脚本：`tools/captcha_collect.py`。

## 若要真正用上那个 CNN（下一步）

1. **采集真实样本**：`python tools/captcha_collect.py --count 3000`（`/cas/code` 公开，不需要登录）；
2. **打标签**：仓库作者的建议也是「上万级数量/打码平台」；我们可以先用当前 OCR 自动标一遍、人工只检查不确定的样本；
3. **训练**：用它的 `captcha_cnn_model.py` 结构（或更小模型），在 PyTorch CPU 上训练 15 个 epoch；
4. **转 Core ML**：`coremltools` 在 macOS 上转换（用 GitHub Actions 的 macOS runner 跑一次即可），
   把 `.mlmodel` 加进 App；
5. **集成**：`CaptchaOCR` 先跑 Vision 变体，置信度低时用 Core ML 模型兜底；
6. 需要你确认：是否愿意让我批量采集 HUSTPass 验证码样本（只是图片，不含账号信息）+ 是否接受用自动标注 + 人工抽检。

> 现在直接上模型没有意义：没有 HUSTPass 的真实样本/标签，训练出来的模型只是「另一个 ImageCaptcha 识别器」。
