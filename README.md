# MoonUsage

[![CI](https://github.com/Smozzz/MoonUsage/actions/workflows/ci.yml/badge.svg)](https://github.com/Smozzz/MoonUsage/actions/workflows/ci.yml)
[![MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

**Review public MoonBit functions across JS and Native before narrowing an API.**

如果只看 Native 下的 `moon ide analyze`，浏览器专用的 `preview()` 会显示零引用。MoonUsage 在两份独立的源码副本上运行全模块分析，把每个公开函数在两个后端的总引用数、测试引用数、原始行号和导出提示放在同一张表中。工具不更改函数，也不判断某个函数可以删除。

[申报书](PROPOSAL.md) · [示例源码](demo) · [示例输出](docs/demo.md) · [自动验证](https://github.com/Smozzz/MoonUsage/actions/workflows/ci.yml)

## 从真实示例开始

需要 [MoonBit 工具链](https://www.moonbitlang.com/download/) 和 Node.js 20 或更高版本。无需安装 npm 包。以下命令在仓库根目录执行。

```sh
moon build --target js
node usage.mjs demo
node usage.mjs demo --json
```

在 Windows 上使用 Moon 0.1.20261218、moonc v1.0.0-rc3 和 Node 24 验证过。示例中的 [consumer](demo/consumer/consumer.mbt) 使用条件编译，[测试文件](demo/consumer/consumer_test.mbt) 提供测试调用。下表的数字为「总数 / 其中测试数」。

| render 包中的函数 | JS | Native | 怎么读 |
|---|---:|---:|---|
| `preview` | 1/0 | 0/0 | 只在 JS 发现非测试引用 |
| `save` | 0/0 | 1/0 | 只在 Native 发现非测试引用 |
| `shared` | 2/1 | 2/1 | 两端都有非测试调用，不能把两列直接相加 |
| `verify` | 1/1 | 1/1 | 只见测试调用 |
| `spare` | 0/0 | 0/0 | 在本次检查范围内未见引用 |
| `public_version` | 0/0 | 0/0 | 声明在 `exports.mbt`，另附保留提示 |

`consumer::open_preview` 的声明只在 JS 存在，所以 Native 列显示破折号，结论为 `unknown`。这和 `render::preview` 不同，后者在 Native 下有定义且确实报告了零次引用。

要直接复核，可在 `demo` 目录分别执行 `moon ide analyze --target js` 和 `moon ide analyze --target native`，对照表格中的 L 行号。直接调用编译器可能更新生成的接口文件。使用 MoonUsage 时两个后端各自使用独立的临时目录。

## 检查自己的模块

```sh
node usage.mjs path/to/trusted-module
node usage.mjs path/to/trusted-module --json --strict
```

传入可信的独立模块根目录，须有 `moon.mod` 且支持上述两个后端。只在本机分析。默认输出 Markdown。`--json` 输出版本、源文件摘要、命令、诊断以及每项的签名和行号。摘要覆盖本次拷贝的相对路径与文件内容，便于核对同一份输入。

在每份临时副本上，MoonUsage 先运行 `moon check --target <js 或 native> --frozen --quiet`，通过后再运行该端的 `moon ide analyze`。任一端编译检查失败，程序会指出出错的后端并退出，不输出对照表或 JSON。这样能防止编译错误使分析器漏掉整个调用方包，造成零引用的假象。

| 退出码 | 含义 |
|---|---|
| 0 | 生成了报告。仍需阅读 `unknown` 和 `skipped` |
| 1 | 调用失败、报告结构损坏、模块不支持或没有可比较的函数 |
| 2 | 使用 `--strict` 时存在不确定项或跳过项。报告仍会输出 |

## 判断依据和限制

- [解析器](parse.mbt) 从 `// Values` 中读取单行、非泛型、ASCII 名称的顶层 `pub fn`。不支持多模块、依赖外部模块的工程、构建钩子、符号链接和依赖额外资源的构建。当前复制范围为可见目录下的模块和包清单、`.mbt` 和 `.mbt.md`，跳过 `_build` 与 `node_modules`。临时目录隔离构建文件，运行时应只选择自己信任的代码。
- [清单检查](manifest.mjs)区分声明与行注释、字符串和文件名。模块清单中的非空依赖块、构建规则和构建钩子会被拒绝。同模块内的包可以命名为 `pre_build`，目录名含空格时可通过导入别名使用。建议使用 `moon.mod` 和 `moon.pkg`，旧版包清单能否编译取决于本机工具链。
- [分类器](review.mbt) 先按包和函数名合并，再校验声明。只在两个后端都恰有一条可靠且签名相同的记录时分类。测试数不得大于总数。判断某一端是否有非测试引用只看该端总数是否大于测试数。
- `js-only` 和 `native-only` 只描述两个已检查后端的非测试引用。另一端仍可能有测试调用。导出提示独立于引用状态。
- `no-internal-use` 只表示两份上游报告的计数均为零。实测 Moon 0.1.20261218 的 `moon ide analyze` 可能漏计同包调用。例如在同一个包内让 `caller()` 调用 `called()`，报告仍可能把 `called()` 记为零。修改接口前还要核对同包源码和模块外调用方。
- 缺项、签名变化、别名、重复声明及异常计数归为 `unknown`。如果函数名缺失，或 `pub fn` 关键字间或函数名两侧出现异常空白，解析器会报告后端和行号并停止分类，避免漏读另一条声明。计数列前的对齐空白不影响解析。
- 方法、泛型、异步函数、类型及重导出不在首版核对范围内。输出格式依赖 Moon 工具链，解析器能检测部分缺段和截断，不能证明任意外部文本完整。
- 两份报告须覆盖相同的包。比如 JS 端检查整个 `demo`，Native 端只检查 `render`，工具会指出 Native 报告缺少 `demo/preview/consumer` 并停止分类。即使某个包没有公开函数，也可能调用其他包的接口，因此核对范围时会保留这类包。若两个后端本来就构建不同的包集合，首版也会保守地停止。
- 若独立复用构建出的 `review(js, native)`，调用方负责传入同一份源码、同版工具链、无路径过滤、执行成功的两份完整输出。两边恰好遗漏同一包时，单靠包名无法发现。返回值是 JSON 字符串。建议直接用 CLI 去除人工配对步骤。

## 测试与来源

```sh
node scripts/check.mjs
```

该命令执行格式、类型、警告、MoonBit 单测、构建与端到端检查。[单元测试](review_wbtest.mbt)覆盖跨包同名和计数边界，[章节测试](sections_wbtest.mbt)覆盖残缺声明、属性和缩进，[CLI 测试](test/cli.test.mjs)调用真实工具链并校验示例工程的接口文件。[清单与编译检查测试](test/manifest.test.mjs)同时验证合法配置能通过、真实依赖和钩子会被拦截、编译错误不会生成不完整的报告。

单独验证一次跨后端变化时，先在仓库根目录执行 `moon build --target js`，再执行以下命令。

```sh
node --test --test-name-pattern="Native caller" test/cli.test.mjs
```

测试先确认示例中的 `preview()` 只有 JS 调用，再在临时副本中加入一个仅对 Native 生效的调用。两端正常调用数应从 1 和 0 变成 1 和 1，分类从 `js-only` 变为 `both`。原始示例保持不变。

## 参考项目与许可

- [moonbitlang/moon](https://github.com/moonbitlang/moon) 使用 [Apache-2.0](https://github.com/moonbitlang/moon/blob/main/LICENSE)。需求来自 [Issue #2675](https://github.com/moonbitlang/moon/issues/2675) 的条件编译场景。MoonUsage 调用本机的 `moon ide analyze`，依据[官方输出样例](https://www.moonbitlang.com/updates/2026/03/10/index)和 [moon ide 文档](https://docs.moonbitlang.com/en/latest/toolchain/moonide/index.html)解析使用次数。分析器、跨后端比较和示例均独立实现，未移植编译器代码，也未解决上游的全部工作区问题。
- [moonbitlang/core](https://github.com/moonbitlang/core) 使用 [Apache-2.0](https://github.com/moonbitlang/core/blob/main/LICENSE)。使用工具链附带的标准库处理字符串、集合和 JSON。源码包不附带工具链或标准库副本。

AI 辅助参与方案、编码、文档和测试。可通过仓库提交历史、复现示例和测试核查实现。采用 [MIT](LICENSE) 许可。
