# 腕记

个人用的 Apple Watch 全天录音应用。手表负责长时间录音，iPhone 在本地转写、搜索和回听，再用你自己的云端大模型做高光、小时总结和当日回顾。

交互按已经验证过的全天录音用法来做：手表轻点开始，录音中再点一下标记，长按约 1 秒结束，上下滑动查看同步和表盘。这不是 Auday 的复制品，也不使用它的模型或界面素材。

## 现在能做什么

- Apple Watch 上轻点开始全天录音，放下手腕后继续录
- 录音中轻点标记，长按结束；上下滑动查看同步状态和当前时间
- 几乎完全安静的片段不保存音频，但保留时间位置；标记前后的声音会留下
- 片段经 WatchConnectivity 同步到 iPhone，带校验和确认；手表同步页可以立即同步
- iPhone 用 Apple 本地语音模型转写，按小时整理，可回听、改字、删除某一小时
- 日子页用 24 根柱子表示每小时有多少值得回看的内容
- 关键词搜索原话、总结和当日回顾
- 填写自己的 OpenAI 兼容 API 后，生成高光、小时总结和当日回顾，也可以提问
- 按天导出 Markdown
- 可设置原音保留 7 天、30 天或一直保留；只删除已经转写过的音频

## 生成工程

```bash
xcodegen generate
open WristLog.xcodeproj
```

在 Xcode 里给 `WristLog` 和 `WristLogWatch` 选好自己的 Team，然后分别装到 iPhone 和 Apple Watch。

## 真机检查

模拟器不能证明息屏长录、续航和来电打断。iPhone 模拟器也跑不了 Apple 的本地长录音识别模型，转写要在真机上验。装到真表后至少看这些：

1. 开始录音后放下手腕，过一分钟再抬腕，时长仍在走
2. 录音中轻点能留下标记，长按约 1 秒才结束
3. 录音过程中打一个电话，确认中断后的状态提示，以及已录片段还在
4. 停录后打开 iPhone 上的腕记，确认片段到达并能转写
5. 填入 API Key 后，等该小时结束，确认出现总结

录音前请告知在场的人，并遵守当地对录音的要求。

## 验证

```bash
xcodegen generate
xcodebuild test -scheme WristLog -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```
