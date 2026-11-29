# mac-tools

我自己做的 macOS 小工具，一个工具一个文件夹。

| 文件夹 | 工具 | 做什么 |
|---|---|---|
| `mail-translate/` | 邮件翻译 | Apple Mail 里用系统翻译做双语对照，外加邮件深色模式 |
| `finder-plus/` | 访达增强 | 访达右键：新建文件、打开终端、拷贝路径、图片处理、发送到 Sooty 等 |
| `clipboard-history/` | 剪贴板历史 | 快捷键呼出剪贴板历史并粘贴 |
| `release/` | 出包 | 签名、公证、做成 .dmg 安装盘的统一脚本 |

每个工具的用法和编译方法见各自文件夹里的 `README.md`。

- 编译并安装到本机：进到工具文件夹里运行 `./build.sh install`
- 打包分享：`release/release.sh <工具文件夹>`

编译产物（`build/`、`dist/`）和安装盘（`*.dmg`、`*.zip`）不进仓库，随时可以重新生成。
