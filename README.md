<h1 align="center">LightSnap</h1>
<p align="center">一款原生 macOS 截图工具。边滚动边预览长图，给步骤加上说明，再把截图贴在窗口旁。</p>
<p align="center">
  <a href="https://github.com/YoyoLin008/LightSnap/releases/latest"><strong>下载 LightSnap</strong></a> ·
  <a href="docs/guide.md">使用手册</a> ·
  <a href="README.en.md">English</a> ·
  <a href="LICENSE">MIT</a>
</p>

![LightSnap 1.5 编辑器，用两条序号说明和箭头标出更换截图快捷键的位置](docs/images/editor.png)

<p align="center">在 LightSnap 的「快捷键」窗口截图上，按 <kbd>N</kbd> 添加步骤，按 <kbd>A</kbd> 画箭头。下方是实际编辑时的工具栏。</p>

## 第一次截图

**切换语言**　打开 LightSnap，在设置窗口左下角点地球旁的菜单，选择「跟随系统」「简体中文」或 English。选择会立即生效并自动保存。

1. 在 [Releases](https://github.com/YoyoLin008/LightSnap/releases/latest) 下载适用于 **Apple 芯片、macOS 15 及以上** 的 ZIP。解压后将 LightSnap 拖入「应用程序」并打开。更新前请从菜单栏退出旧版。
2. 按提示在「系统设置 → 隐私与安全 → 录屏与系统录音」里开启 LightSnap，按系统提示重新打开。
3. 按 **⌘⇧3**，在任一显示器上拖动框选，或单击蓝框中的窗口、菜单栏、程序坞。移到桌面空白处可以选中整块屏幕。
4. 点工具栏上蓝色的「✓ 复制」或按 **回车** 复制，按 **空格** 保存，按 **Esc** 取消。默认以 PNG 保存到桌面。关闭设置窗口后，菜单栏图标和快捷键仍可使用。

> 下载包使用本地临时签名，未经 Apple 公证。macOS 可能阻止直接打开，你也可以[从源码构建](#从源码构建)。更新或重新编译后，系统可能要求重新授权。

如果 ⌘⇧3 已被系统占用，打开 **LightSnap → 快捷键**，点击「开始截图」右边的组合键，按下想用的新组合。也可以直接点设置窗口里的「开始截图」。

<details>
<summary>查看「快捷键」设置窗口</summary>

![LightSnap 的全局截图快捷键和各个标注工具的按键设置](docs/images/shortcut-settings.png)

</details>

## 给截图加上步骤

想做出页首的标注效果，可以直接在选区里操作，也可以打开 LightSnap，点左下角的「编辑图片…」载入已有截图。

1. 按 **N**，在图片上点一下放置序号，直接输入说明。按回车或点别处确认，留空只显示数字。
2. 再点一下放置下一个序号。按 **A**，从说明旁边拖向要指出的按钮。
3. 按 **V** 可以拖动序号和说明。按 **回车** 复制完成的图片，或按 **P** 把它贴在屏幕上。

## 把参考图贴在手边

框选后按 **P** 或点图钉，截图会在原位浮起，边框短暂亮起。拖到另一块显示器时，LightSnap 根据屏幕上报的物理尺寸调整显示比例，让图片看起来尽量一样大。

用滚轮或触控板缩放。鼠标移入时，点左上角的 × 关闭，或拖动底部滑条调整不透明度。移出后控件自动隐藏。

右键点贴图，可以选固定的不透明度、复制原图，或点「编辑副本」继续标注。

<p align="center"><img src="docs/images/pin-menu.png" width="764" alt="在刚标注好的快捷键截图上打开贴图右键菜单，当前不透明度为 100%"></p>

## 滚动截取长文

框选正文，按 **S**，在选区内慢慢滚动。每次移动小半屏，等侧边预览里的像素高度增加再继续。按 **E** 编辑长图，按 **回车** 复制，或按 **空格** 保存。

[查看手册长图（584 × 1872）](docs/images/guide-capture.png) · 这张长图由 [LightSnap 的拼接代码](Sources/Stitch.swift) 合并 12 张在 macOS「文本编辑」中滚动阅读手册时截取的窗口画面。

<details>
<summary>预览高度没变，出现「请慢滚」怎么办？</summary>

下图是实机滚动过快时的提示。右侧预览还停在 378 像素。往回滚一点，让当前内容和上一屏有重叠，再继续向下滚动。

![LightSnap 长截图选区、侧边预览和「请慢滚，或回滚到重叠处」提示](docs/images/scroll-overlap.png)

</details>

## 常用操作

| 想做什么 | 怎么操作 |
| --- | --- |
| 取色 | 框选前移动鼠标查看放大镜、HEX 和 RGB。按 **H** 复制 HEX，**R** 复制 RGB，**Z** 复制自定义格式。 |
| 选窗口 | 单击窗口可保留透明圆角。按住 **⇧** 依次选择多个窗口，回车合成。 |
| 截长图 | 框选后按 **S** 手动滚动，再按一次可自动滚动。按 **E** 继续编辑，回车复制，空格保存。 |
| 画图 | 选区内用 **A** 画箭头、**R** 画矩形、**T** 写字、**M** 打马赛克。按 **⌘Z** 撤销。 |
| 提取文字 | 按 **O** 识别中英文、条形码和二维码。结果窗口支持中英翻译，首次使用可能需要下载语言包。 |
| 录屏和录音 | 用选区工具栏录制局部，或从菜单栏录制全屏、系统声音和麦克风。视频为 MP4，单独录音为 M4A。 |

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
