# 邮件翻译（MailTranslator）

Apple Mail 的翻译扩展：打开外文邮件时，把译文直接写进正文，原文和译文对照显示。

翻译用的是 macOS 自带的翻译，全部在本机完成。扩展没有联网权限，邮件内容不会发到任何地方。

## 用法

1. 打开“应用程序”里的 **MailTranslator**（显示名是“邮件翻译”），在里面选目标语言和样式，并下载来信语言的语言包（每种语言下载一次）。
2. 打开 Mail → 设置 → 扩展，勾选“邮件翻译”。
3. 之后打开外文邮件，正文上方会出现一条横幅，译文跟在每段原文下面。点横幅上的“设置”可以切换显示方式或重新翻译。

## 深色模式

把邮件里写死的白底黑字换成深色配色，类似浏览器的 Dark Reader。对所有 HTML 邮件生效，不只是翻译过的；图片不变。

- **跟随系统外观**（默认）：系统是深色时邮件才变深色，切换外观时自动跟着变。
- **始终深色** / **关闭**。
- 底色可以在 App 里改。

邮件自己已经适配了深色外观的，“跟随系统”时不会再动它。没有翻译、只做了深色处理的邮件不显示横幅。

## 编译

需要 Xcode（用的是其中的 `swiftc`，不需要工程文件）。

```bash
./build.sh            # 只编译，产物在 build/
./build.sh install    # 编译并装到 /Applications，向系统登记扩展
```

改了扩展的代码后，重新 `./build.sh install`，再退出并重开 Mail。

## 不经过 Mail 测试

```bash
./build/mt-cli Tests/order-html.eml --html /tmp/out.html   # 翻译一封测试邮件，把正文存成网页
./build/mt-cli Tests/order-html.eml --segments             # 只看会被切成哪些段落
```

`mt-cli` 读的是和 App 同一份设置。设环境变量 `MT_HOME=某个目录` 可以换一份设置和缓存。

## 代码结构

```
Sources/Shared/   主程序和扩展共用
  Config.swift      设置、路径、日志
  MIME.swift        解析邮件原文，只替换正文那一部分
  HTML.swift        HTML 分词、切段落、把译文插回去
  Lang.swift        语言判断
  Dark.swift        深色模式：解析颜色、换算成深色配色、改写样式
  Translator.swift  调用系统翻译
  Engine.swift      缓存、后台翻译任务、让 Mail 刷新
Sources/Ext/      Mail 扩展（横幅、弹出面板）
Sources/App/      设置界面（SwiftUI）
Sources/CLI/      命令行测试工具
```

## 数据放在哪

`~/Library/Application Support/MailTranslator/`

- `config.json` 设置
- `cache/` 译文缓存，30 天没用过的会自动清掉
- `mt.log` 日志

## 工作原理

Mail 允许扩展充当“邮件解密器”：显示每封邮件前把原文交给扩展，扩展可以返回一份处理过的邮件来代替显示。这里借这个接口，把正文切成段落、翻译、再把译文插回去。

深色模式不能像浏览器插件那样在页面里跑脚本（Mail 的邮件页面不运行脚本），所以是在改写邮件时静态处理：样式里的每个颜色改成 `var(--mt-N, 原颜色)`，再在页首加一个样式块，在 `@media (prefers-color-scheme: dark)` 里给这些变量定义深色值。浅色外观下变量没有定义，显示的还是原来的颜色。

Mail 的调用是同步的，所以扩展最多等几秒（可调），先显示已翻完的部分；剩下的在后台翻完后让 Mail 刷新一次，第二次直接读缓存。签名或加密的邮件不处理。
