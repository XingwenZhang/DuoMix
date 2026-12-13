<img src="Artwork/DuoMix.png" width="96" height="96" alt="DuoMix 波形图标" align="right">

# DuoMix 调音台

在 Mac 上分别调节微信、浏览器和其他应用的音量。比如接微信电话时，把微信调到 50%，让 YouTube 保持原声。整个过程在本机完成，无需安装虚拟声卡。

**仅限个人非商业用途，免费使用，禁止商用。** 详见 [使用许可](LICENSE)。

## 构建和安装

需要 macOS 14.2 或更新版本，已在 Apple 芯片的 Mac 上测试。请安装支持 Core Audio 进程抽头的 Xcode 命令行工具。若未安装，可在终端执行 `xcode-select --install`。

```sh
git clone https://github.com/XingwenZhang/DuoMix.git
cd DuoMix
zsh build.sh
open DuoMix.app
```

也可以下载源码 ZIP，解压后进入项目目录运行 `zsh build.sh`。构建脚本会为当前 Mac 的架构生成本地签名的 `DuoMix.app`。将它拖到「应用程序」后即可从聚焦搜索打开。更新时请先退出旧版。

关闭窗口后，点击菜单栏的竖滑杆图标可再次打开调音台。按 ⌘Q 完全退出。

## 一边通话一边看视频

1. 让微信和看视频的浏览器都使用系统默认输出。先把系统总音量调到舒服的水平，再播放视频。
2. 先试微信 50% 和浏览器 100%。如果需要提高视频音量，右键点击浏览器那一行，先试 150%，再试 200%。滑杆中线是原声，右半段最高约 +15.6 dB。放大时会限制峰值，已经接近满幅的声音提升有限。
3. 首次调节正在播放的应用时，请允许系统音频录制。拒绝后可在「系统设置 → 隐私与安全性 → 屏幕与系统录音」中检查 DuoMix，然后退出重开。更新本地签名的版本后可能需要重新授权。
4. 可选的「微信通话补偿」默认关闭。选中浏览器后，检测到微信进程正在使用麦克风时，浏览器目标音量变为滑杆读数的 1.5 倍，最高 600%。微信停止使用麦克风后撤销补偿。语音消息也可能触发。如果微信没有报告输入活动，请手动调节。此功能无法关闭微信自身的自动压低策略。
5. 点喇叭图标切换静音，右键应用行可选固定音量。「恢复原声」清除所有应用的音量偏好和通话补偿。「应用混音」开关可暂时旁路所有应用调节。系统总音量、麦克风输入和提示音是系统设置，退出之后仍保留。

## 状态与限制

- 「等待播放」表示未检测到对应的输出进程。浏览器音量影响该浏览器的所有标签页。Safari 如由 WebKit 进程发声，留意列表中的 WebKit。需要单独控制 YouTube 时，可以用一个浏览器专门播放它。
- 「等待声音或授权」表示暂时没有收到有效声音。如果正在播放却无声，请先关闭应用混音恢复直通，然后检查权限，重新连接或重开。
- 「放大中」显示目标增益。「峰值保护」表示声音接近满幅，实际增益会降低。请勿一开始就拖到最右端，尤其是在使用耳机时。
- 列表基于 Core Audio 当前可见的音频进程。暂停后保留本次运行中调过音量的应用。轮询发现新应用会有短暂延迟，短促提示声可能先按原音量播放。多设备输出、独占设备、受保护内容及部分虚拟音频设备可能无法调节。设备不提供软件音量控制时请使用设备按键。
- 仅处理本机音频，不保存或上传音频。麦克风滑杆控制系统输入增益，不会将麦克风声音回放。应用调节使用私有 Core Audio 进程抽头，退出时释放。应用音量和补偿目标保存在本机偏好设置。

## 源码和测试

在项目目录运行 `zsh test.sh`。离线测试覆盖增益、静音、峰值保护、声道布局、滑杆映射和等待授权时的界面状态。实际通话、耳机和外接显示器的输出需要在目标设备上验证。

- `Sources/Mixer.m` 识别音频进程、创建私有音频路由、跟踪设备并应用补偿。
- `Sources/Render.h` 在音频回调内完成增益渐变和双声道联动峰值限制。
- `Sources/Panel.swift` 和 `Sources/Model.swift` 管理窗口、设备和偏好。
- [Apple 的 Core Audio 进程音频与权限说明](https://developer.apple.com/documentation/CoreAudio/capturing-system-audio-with-core-audio-taps)

图标使用 Core Graphics 绘制。修改 `Artwork/Icon.swift` 后，在项目目录执行以下命令即可重新生成图标。

```sh
mkdir -p .build/DuoMix.iconset
swift -module-cache-path .build/modules Artwork/Icon.swift .build/DuoMix.iconset Artwork/DuoMix.icns
cp .build/DuoMix.iconset/icon_128x128.png Artwork/DuoMix.png
```


## 使用许可

个人可以免费学习、构建、修改和自用。禁止商用，包括企业内部业务使用、付费服务和集成到商业产品中。许可不授予再分发权。完整条款见 [LICENSE](LICENSE)。

Free for personal, non-commercial use only. Commercial use is prohibited.
