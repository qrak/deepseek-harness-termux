# deepseek-harness-termux

**在 Android / Termux 上运行完整的 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)(`@deepseek-ai/dsh`)。**

[English](README.md) | 简体中文

---

`deepseek-harness-termux` 是原始 [Vengisk/deepseek-harness-termux](https://github.com/Vengisk/deepseek-harness-termux) 移植项目的公开 fork,由 [qrak](https://github.com/qrak) 维护。它是一个社区维护的兼容层,把官方 `@deepseek-ai/dsh` 智能体框架移植到基于 [Termux](https://termux.com/) 的 Android 环境。官方 npm 包面向 glibc Linux,依赖的原生模块在 Android 的 Bionic libc 上无法编译或行为异常。本项目直接给相关源码打补丁,让这些功能在 Termux 上可用,而不是禁用它们。

补丁由 `diff -u` 针对 DSH `0.4.0-rc.1` 依赖集的干净 npm tarball 生成(`@deepseek-ai/dsh@0.4.0-rc.1`、`node-addon-require-builtin@0.1.10`、`@deepseek-ai/node-addon-system@0.1.2`)。修改 `DSH_VERSION` 之前必须重新验证补丁。

## 功能状态

| 组件 | 状态 | 说明 |
|---|---|---|
| `dsh web` | ✅ 正常 | 在 Termux Node + 已打补丁的依赖栈上启动;已在隔离安装中验证 |
| 终端 (PTY) | ✅ 正常 | `node-pty` 可在 Termux 编译,默认 shell 解析为 `${PREFIX}/bin/bash` |
| 子进程工具 | ✅ 正常 | Android 使用 Linux 进程检查器 |
| 会话持久化 | ✅ 正常 | 默认使用 JSONL,可选 SQLite 也已打补丁;`node-addon-system` 的 flock 绑定已为 Android 编译 |
| 内部模块访问 | ✅ 已修复 | `node-addon-require-builtin` 没有 Android 二进制;改用 Node 的 `--expose-internals` 回退 |
| 大会话 | ✅ 可用 | `dsh` shebang 和别名设置 `--max-old-space-size=3072` |
| Glob / grep | ✅ 正常 | `@vscode/ripgrep` 没有 android-arm64 平台包时回退到系统 `rg` |
| Bash 沙箱 | ⚠️ 有限 | Android 上使用 `proot` 作为部分实现的运行器;`bwrap` 与 Landlock 不可用 |
| 图片附件 | ✅ 正常 | 安装与当前 sharp 版本匹配的 `@img/sharp-wasm32` |
| 原生文件打开 / 定位 | ✅ 正常 | 通过 `termux-open`(来自 `termux-tools`)打开 |
| 目录选择器 | ✅ 正常 | DSH 0.4 在 Android 上自动选择应用内浏览器选择器 |
| 移动端 UI | ✅ 正常 | DSH 0.4 自带响应式 Web 布局;不安装第三方移动端插件 |

## 系统要求

- **Termux** — 请从 [F-Droid](https://f-droid.org/en/packages/com.termux/) 安装(Play Store 版本不受支持)
- **arm64**(aarch64)设备 — 预编译原生模块只提供 android-arm64
- **Node.js `^24.22.3` 或 `>=26.13.1`**(`@deepseek-ai/dsh@0.4.0-rc.1` 的引擎要求);Termux `nodejs` 提供 26.x
- **本机编译工具链**(方案一):

  ```bash
  pkg update -y && pkg upgrade -y
  pkg install -y nodejs npm clang binutils make python patch git proot ripgrep termux-tools ndk-sysroot
  ```

  `install.sh` 会自动安装缺失的软件包;只有需要手动控制包列表时才需要先执行上面的命令。
- **网络连接** — 用于下载依赖包

## 安装

### 方案一 — 本机编译(install.sh)

使用 Termux clang 编译 `node-pty` 和一个小型 `flock` N-API 插件,安装固定版本的 DSH 与 sharp WebAssembly 回退,并应用全部补丁:

```bash
git clone https://github.com/qrak/deepseek-harness-termux.git
cd deepseek-harness-termux
bash install.sh
```

安装脚本是幂等的:已安装的匹配 DSH 版本、已构建的原生模块和已应用的补丁都会复用。它还会:

- 安装上面的 Termux 系统软件包;
- 固定安装 `@deepseek-ai/dsh@0.4.0-rc.1`(只有同时重新验证补丁集时,才通过 `DSH_VERSION` 修改);
- 安装与当前 sharp 版本匹配的 `@img/sharp-wasm32`;
- 使用 Termux Node 头文件编译 `node-pty`,并把 `@deepseek-ai/node-addon-system` 的 `flock.c` 编译成 android-arm64 平台包;
- 校验 `node-pty`、`sharp`、`flock`、`ripgrep` 解析与 `proot`;
- 修改 `lib/bin.js` 的 shebang,让 `dsh` 自动带 `--expose-internals --max-old-space-size=3072`,并向 `~/.bashrc` 或 `~/.zshrc` 追加 `dsh` 别名,不覆盖已有配置。

安装完成后 `dsh` 可直接使用:安装后的 `bin.js` shebang 已带 `--expose-internals --max-old-space-size=3072`,别名则覆盖交互式 shell。

### 方案二 — 预编译原生模块(可选,无需编译)

> [!IMPORTANT]
> 旧的上游 release `v0.1.0-termux.1`(DSH `0.1.0-rc.6`)仍是 **obsolete** 且与 DSH `0.4.0-rc.1` **不兼容**;本仓库当前 release 是 `v0.4.0-rc.1-termux.1`。如需在可用的方案一安装基础上本地构建:
>
> ```bash
> MODES=layered bash scripts/build-prebuilt.sh
> npm i -g --allow-scripts="file:$PWD/dsh-termux.tgz" ./dsh-termux.tgz   # 精简版(已验证)
> ```
>
> **精简版**是已验证的方案二路径;**全量版** `dsh-termux-full.tgz` 仍属实验性/未验证(测试中它的 `npm i -g` 安装停滞)。优先使用方案一或精简版。

无需编译:`node-pty` 与 `flock` 插件已为 android-arm64 预编译,补丁由安装脚本应用。

```bash
npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz   # 精简版(已验证)
npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz   # 全量版(实验性)
dsh web
```

在 npm 12(Termux npm 12.2.3)中,远程 tarball 与 lifecycle scripts 默认被阻止;上面的命令传入了所需参数。旧版 npm 可以省略这些参数。

精简版在安装时从 registry 拉取 DSH 并应用补丁;全量版打包完整目录树,但目前尚未验证。两种模式的要求(`patch`、`ripgrep`)、postinstall 步骤与维护者重建流程见 [`prebuilt/README.zh-CN.md`](prebuilt/README.zh-CN.md)。

## 使用

启动 Web UI:

```bash
dsh web
```

DSH 访问 Node.js 内部模块(用于 HMR 和 profile 解析),因此需要 `--expose-internals`。Android 上 Node 默认 V8 堆上限约 1.1 GiB,对大会话不够,因此安装后的 `dsh` 命令与可选的 shell 别名同时设置 `--max-old-space-size=3072`。手动调用脚本时使用:

```bash
node --expose-internals --max-old-space-size=3072 "$(npm root -g)/@deepseek-ai/dsh/lib/bin.js" web
```

## 补丁

| 补丁 | 包 | 作用 |
|---|---|---|
| [`01-terminal-bash-android-shell.patch`](patches/01-terminal-bash-android-shell.patch) | `dsh-terminal-bash` | 解析 Termux 上存在的 shell 二进制(Android 没有 `/bin/bash`) |
| [`02-session-persistence-jsonl-link-rename.patch`](patches/02-session-persistence-jsonl-link-rename.patch) | `dsh-session-persistence-jsonl` | `link(2)` 返回 `EACCES`/`EPERM` 时回退为原子 `rename(2)` |
| [`03-subprocess-local-android.patch`](patches/03-subprocess-local-android.patch) | `dsh-subprocess-local` | 进程检查、终端活动与进程组存活判断把 `android` 当作 `linux` |
| [`04-native-command-termux-open.patch`](patches/04-native-command-termux-open.patch) | `dsh-native-command` | Android 上用 `termux-open` 打开/定位路径,并启用原生路径操作 |
| [`05-sandbox-local-proot-runner.patch`](patches/05-sandbox-local-proot-runner.patch) | `dsh-sandbox-local` | 为 Android 增加 `proot` 运行器(部分强制) |
| [`06-util-ripgrep-android.patch`](patches/06-util-ripgrep-android.patch) | `dsh-util-ripgrep` | `@vscode/ripgrep` 没有 android-arm64 平台包时回退到系统 `rg` |
| [`07-node-addon-system-flock-android.patch`](patches/07-node-addon-system-flock-android.patch) | `node-addon-system` | 允许 Android 平台插件包;`install.sh` 会编译其 `flock.c` 绑定 |
| [`08-node-addon-require-builtin-expose-internals.patch`](patches/08-node-addon-require-builtin-expose-internals.patch) | `node-addon-require-builtin` | 桌面原生绑定不可用时,改用 Node 的 `--expose-internals` 访问内部模块 |
| [`09-session-persistence-sqlite-link-rename.patch`](patches/09-session-persistence-sqlite-link-rename.patch) | `dsh-session-persistence-sqlite` | `link(2)` 被拒绝时回退为原子 `rename(2)`;适用于可选 SQLite 提供方 |
| [`10-attachment-local-android-fsync-link.patch`](patches/10-attachment-local-android-fsync-link.patch) | `dsh-attachment-local` | 容忍祖先目录 fsync 被拒绝;`link(2)` 被拒绝时用 `rename(2)` 或复制回退发布图像和文件 |

ripgrep 报错的原因与恢复步骤见 [`docs/termux-ripgrep-fix.md`](docs/termux-ripgrep-fix.md)。

## 兼容性说明

- **平台识别**:Termux 上 `process.platform` 是 `android`,因此把上游 `platform === "linux"` 分支扩展到接受 `android`(仅限 Linux 实现确实适用的位置)。
- **Bash 沙箱**:`bubblewrap` 需要的 user namespace 与挂载权限被 Android 拒绝,Landlock 也没有 Android 包。补丁后的沙箱提供方选择 `proot` 并标记为 `partial`:工作区与临时目录绑定可用,但不保证只读强制。没有 `proot` 时沙箱返回 `SandboxUnavailableError`,不会崩溃。
- **原生模块**:`node-pty` 针对 Termux 编译;`node-addon-system` 的 flock 插件编译到本地 android-arm64 平台包。DSH 仅 Windows 代码路径会加载 `koffi`,Termux 不构建它。
- **`--expose-internals`**:`node-addon-require-builtin` 只提供桌面平台原生绑定。补丁回退到 Node 的 `--expose-internals`;安装脚本把该参数写入 `dsh` 的 shebang 和别名,并同时写入 `--max-old-space-size=3072`。
- **大会话**:Android 上 Node 默认堆上限约 1.1 GiB。安装脚本在 `dsh` shebang 和别名中加入 `--max-old-space-size=3072`;如需不同上限,用 `NODE_OPTIONS=--max-old-space-size=<MiB>` 覆盖。
- **worker 内部模块访问**:没有原生绑定时,显式清空 `execArgv` 且加载 profile 解析引导的 worker 线程(实验性 inspector 包)需要自行传入 `--expose-internals`;当前补丁集不会给这些 worker 添加该参数。
- **Termux 路径**:`termux-open`(来自 `termux-tools`)通过 Android VIEW intent 打开文件和目录。
- **文件关联**:Android 不向 DSH 提供桌面式应用列表;打开/定位使用默认的 `termux-open` intent。
- **响应式 UI**:DSH 0.4 自带窄屏布局(rail/drawer);安装脚本不额外安装第三方移动端 UI 插件。

## 项目结构

```
deepseek-harness-termux/
├── README.md
├── README.zh-CN.md
├── LICENSE
├── install.sh
├── docs/
│   └── termux-ripgrep-fix.md
├── scripts/
│   ├── build-prebuilt.sh
│   └── fix-dsh-glob-rg.sh
├── prebuilt/
│   ├── package.json
│   ├── install.js
│   ├── bin/dsh
│   ├── README.md
│   └── README.zh-CN.md
└── patches/
    ├── 01-terminal-bash-android-shell.patch
    ├── 02-session-persistence-jsonl-link-rename.patch
    ├── 03-subprocess-local-android.patch
    ├── 04-native-command-termux-open.patch
    ├── 05-sandbox-local-proot-runner.patch
    ├── 06-util-ripgrep-android.patch
    ├── 07-node-addon-system-flock-android.patch
    ├── 08-node-addon-require-builtin-expose-internals.patch
    ├── 09-session-persistence-sqlite-link-rename.patch
    └── 10-attachment-local-android-fsync-link.patch
```

## 致谢

- **[DeepSeek AI](https://github.com/deepseek-ai)** — [deepseek-harness](https://github.com/deepseek-ai/deepseek-harness) 智能体框架。
- **[Vengisk](https://github.com/Vengisk)** — 原始 [deepseek-harness-termux](https://github.com/Vengisk/deepseek-harness-termux) Termux 移植项目。
- **Termux 社区** — Android 终端环境。
- **node-pty**、**koffi**、**sharp** 的维护者。

## 许可证

MIT — 与原版 [deepseek-harness](https://github.com/deepseek-ai/deepseek-harness) 相同。见 [LICENSE](LICENSE)。

---

*原始 [Vengisk/deepseek-harness-termux](https://github.com/Vengisk/deepseek-harness-termux) 移植项目的公开 fork,由 [qrak](https://github.com/qrak) 维护 — 非 DeepSeek 官方产品。*
