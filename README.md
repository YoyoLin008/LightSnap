<p align="center">
  <img src="docs/images/icon.png" width="108" alt="LightSnap 应用图标">
</p>
<h1 align="center">LightSnap</h1>
<p align="center">一款原生 macOS 截图工具。边滚动边预览长图，给步骤加上说明，再把截图贴在窗口旁。</p>
<p align="center">
  <a href="https://github.com/YoyoLin008/LightSnap/releases/latest"><strong>下载 LightSnap</strong></a> ·
  <a href="docs/guide.md">使用手册</a> ·
  <a href="README.en.md">English</a> ·
  <a href="LICENSE">MIT</a>
</p>

![在「山海手记」示例页滚动截图，右侧实时预览已拼接的三段内容](docs/images/scrolling.png)

<p align="center">框选正文，按 <kbd>S</kbd>，慢慢滚动。右侧可以看到已拼接的内容和像素高度。<br>
<a href="docs/images/stitched.png">查看完整长图 · 1200 × 3000</a></p>

## 第一次截图

1. 在 [Releases](https://github.com/YoyoLin008/LightSnap/releases/latest) 下载适用于 **Apple 芯片、macOS 15 及以上** 的 ZIP。解压后将 LightSnap 拖入「应用程序」并打开。更新前请从菜单栏退出旧版。
2. 按提示在「系统设置 → 隐私与安全 → 录屏与系统录音」里开启 LightSnap，按系统提示重新打开。
3. 按 **⌘⇧3**，在任一显示器上拖动框选，或单击蓝框中的窗口、菜单栏、程序坞。移到桌面空白处可以选中整块屏幕。
4. 按 **回车** 复制，**空格** 保存，或按 **Esc** 取消。默认以 PNG 保存到桌面。关闭设置窗口后，菜单栏图标和快捷键仍可使用。

> 下载包使用本地临时签名，未经 Apple 公证。macOS 可能阻止直接打开，你也可以[从源码构建](#从源码构建)。更新或重新编译后，系统可能要求重新授权。

如果 ⌘⇧3 已被系统占用，打开 **LightSnap → 快捷键**，点击「开始截图」右边的组合键，按下想用的新组合。也可以直接点设置窗口里的「开始截图」。

## 给截图加上步骤

按 **N**，在图片上点一下放置序号，直接输入说明。按回车或点别处确认。留空就只显示数字。拖动序号时，说明文字会跟着移动。

![用两条带文字的序号和箭头说明如何选择 PNG 并导出](docs/images/annotations.png)

## 把参考图贴在手边

选好区域后按 **P**，截图会浮在其他窗口上方。拖动图片换位置，滚轮或触控板缩放。鼠标移入时，关闭按钮贴着图片左上角，底部滑条可以调整不透明度。移出后控件自动隐藏。

<p align="center"><img src="docs/images/pin.png" width="680" alt="贴图悬停效果，左上角可关闭，底部可调不透明度"></p>

演示页面为自绘示例。长图拼接、序号标注和贴图控件均由 LightSnap 生成。

## 常用操作

| 想做什么 | 怎么操作 |
| --- | --- |
| 取色 | 框选前移动鼠标查看放大镜、HEX 和 RGB。按 **H** 复制 HEX，**R** 复制 RGB，**Z** 复制自定义格式。 |
| 选窗口 | 单击窗口可保留透明圆角。按住 **⇧** 依次选择多个窗口，回车合成。 |
| 截长图 | 框选后按 **S** 手动滚动，再按一次可自动滚动。按 **E** 继续编辑，回车复制，空格保存。 |
| 画图 | 选区内用 **A** 画箭头、**R** 画矩形、**T** 写字、**M** 打马赛克。按 **⌘Z** 撤销。 |
| 提取文字 | 按 **O** 识别中英文、条形码和二维码。结果窗口支持中英翻译，首次使用可能需要下载语言包。 |
| 录屏和录音 | 用选区工具栏录制局部，或从菜单栏录制全屏、系统声音和麦克风。视频为 MP4，单独录音为 M4A。 |

<details>
<summary>查看快捷键设置界面</summary>

![在设置里录入截图快捷键和标注快捷键](docs/images/shortcuts.png)

</details>

更多操作见[使用手册](docs/guide.md)，包括多显示器切换、长图拼接技巧、贴图缩放和快捷键冲突处理。

## 权限与隐私

LightSnap 在本机处理截图、拼接和文字识别，没有内置上传或使用统计。手动滚动只需录屏权限。自动滚动需要额外的「辅助功能」权限，录制麦克风时才会请求麦克风权限。

## 从源码构建

使用 macOS 15 或以上版本，以及包含 macOS 15 或更新 SDK 的 Xcode 或 Command Line Tools。

```sh
git clone https://github.com/YoyoLin008/LightSnap.git
cd LightSnap
./build.sh
open build/LightSnap.app
```

脚本会按当前 Mac 的处理器架构编译、签名并验证应用，然后运行回归测试。导出 GIF 时需要另外安装 ffmpeg。

## 参与开发

欢迎提交 [Issue](https://github.com/YoyoLin008/LightSnap/issues) 或 Pull Request。反馈问题时请注明 macOS 版本、LightSnap 版本、复现步骤和预期结果。若涉及多屏或缩放，请附上显示器排列和缩放设置，截图前请移除私人内容。

- [截图与选区](Sources/Capture.swift) · [长图拼接](Sources/Stitch.swift) · [贴图](Sources/Pin.swift) · [快捷键](Sources/Shortcut.swift)
- [回归测试](Sources/Tests.swift) 可以用 `build/LightSnap.app/Contents/MacOS/LightSnap --test` 单独运行。

本项目采用 [MIT 许可证](LICENSE)。
