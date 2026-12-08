# mac-tools

自己动手做的三个轻量 macOS 原生小工具，纯 Swift 编写，无第三方依赖，一个工具一个文件夹。

| 文件夹 | 工具 | 做什么 |
|---|---|---|
| [`clipboard-history/`](./clipboard-history/) | 剪贴板历史 | 常驻菜单栏，快捷键呼出拷贝过的文字、图片和文件，打字搜索并直接粘贴（自动跳过密码管理器） |
| [`finder-plus/`](./finder-plus/) | 访达增强 | 访达右键菜单：新建文件、打开终端、拷贝路径、剪切粘贴、图片转格式与缩放等 |
| [`mail-translate/`](./mail-translate/) | 邮件翻译 | Apple Mail 扩展：调用系统本地翻译做段落双语对照，外加 HTML 邮件深色模式 |
| `release/` | 出包脚本 | 统一的 Developer ID 签名、苹果公证与 `.dmg` 安装盘制作脚本 |

## 界面预览

<p>
  <img src="https://hanbin.life/images/software/clipboard-history.png" width="420" alt="剪贴板历史设置界面">
  <img src="https://hanbin.life/images/software/finder-plus.png" width="480" alt="访达增强设置界面">
  <img src="https://hanbin.life/images/software/mail-translator.png" width="430" alt="邮件翻译设置界面">
</p>

## 直接下载安装包

不想自己编译的话，可以直接下载已用开发者证书签名并通过苹果公证的 `.dmg` 安装盘，拖进「应用程序」即可使用：

- 下载页：<https://hanbin.life/software/>
- 系统要求：Apple 芯片的 Mac（M1 及以后），macOS 26 或更新

## 从源码编译

需要安装 Xcode（用到其中的 `swiftc`，不需要建 Xcode 工程）。每个工具的详细说明、权限要求与自测命令见各自文件夹里的 `README.md`。

- 编译并安装到本机 `/Applications`：进入对应工具文件夹运行 `./build.sh install`
- 只编译不安装：进入对应工具文件夹运行 `./build.sh`
- 签名公证并制作 `.dmg`：`SKIP_BLOG=1 ./release/release.sh <工具文件夹>`（需自行配置钥匙串中的 Developer ID 证书与 `notary` 公证凭据）

编译产物（`build/`、`dist/`）和安装盘（`*.dmg`、`*.zip`）不进仓库，随时可以重新生成。

## 许可协议

[MIT License](./LICENSE)
