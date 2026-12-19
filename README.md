# 腕记

个人用的 Apple Watch 全天录音原型。手表负责长时间录音，iPhone 在本地转写，再用你自己的云端大模型做小时总结和当日回顾。

这不是 TalkTuck 或 Auday 的复制品，只借用它们已经验证过的分工：手表先把声音留下来，手机再整理。

## 现在能做什么

- 在 Apple Watch 上开始全天录音，放下手腕后继续录
- 录音按约 10 秒一段保存为 16 kHz 单声道 AAC
- 点一下标记当前时刻，长按结束
- 片段经 WatchConnectivity 同步到 iPhone，带 SHA-256 校验和确认
- iPhone 用 Apple 本地语音模型转写
- 填写自己的 OpenAI 兼容 API 后，按小时总结，并在第二天生成回顾
- 没有手表时，可以在 iPhone 里导入音频，先验证转写和总结

## 生成工程

```bash
xcodegen generate
open WristLog.xcodeproj
```

在 Xcode 里给 `WristLog` 和 `WristLogWatch` 选好自己的 Team，然后分别装到 iPhone 和 Apple Watch。

## 真机检查

模拟器不能证明息屏长录、续航和来电打断。iPhone 模拟器也跑不了 Apple 的本地长录音识别模型，转写要在真机上验。装到真表后至少看这些：

1. 开始录音后放下手腕，过一分钟再抬腕，时长仍在走
2. 录音过程中打一个电话，确认中断后的状态提示，以及已录片段还在
3. 停录后打开 iPhone 上的腕记，确认片段到达并能转写
4. 填入 API Key 后，等该小时结束，确认出现总结

录音前请告知在场的人，并遵守当地对录音的要求。

## 验证

```bash
xcodegen generate
xcodebuild test -scheme WristLog -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```
