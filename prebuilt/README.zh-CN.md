# dsh-termux — 预编译 Termux 部署方案(方案二)

[English](README.md) | 简体中文

---

将打过补丁的 [`@deepseek-ai/dsh`](https://github.com/deepseek-ai/deepseek-harness)
0.4.0-rc.1 全局安装到 Termux,**完全无需编译**:原生模块(`node-pty` 以及
`node-addon-system` 的 flock 绑定)已为 **android-arm64** 预编译(N-API,跨 Node
版本 ABI 稳定),不需要 `clang`、`make`,也不用等待数分钟的编译。

> [!IMPORTANT]
> 旧的上游 release `v0.1.0-termux.1`(DSH `0.1.0-rc.6`)已过时(**obsolete**)且与 DSH `0.4.0-rc.1` **不兼容**;本仓库发布的是 `v0.4.0-rc.1-termux.1`。如果 `releases/latest` 仍指向旧 release,请使用方案一(`bash install.sh`);完成后可在该安装基础上构建并安装本地 tarball(`MODES=layered bash scripts/build-prebuilt.sh`,然后 `npm i -g --allow-scripts="file:$PWD/dsh-termux.tgz" ./dsh-termux.tgz`)。
>
> **精简版**已端到端验证;**全量版** `dsh-termux-full.tgz` 仍属实验性/未验证(测试中它的 `npm i -g` 安装停滞)。优先使用方案一或精简版。

在 npm 12(Termux npm 12.2.3)中,远程 tarball 与 lifecycle scripts 默认被阻止;下面的安装命令传入了所需参数。旧版 npm 可以省略这些参数。

## 安装 — 两种模式

### 全量模式(完全自包含,体积较大,实验性/未验证)

```bash
npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux-full.tgz
dsh web
```

把**整个打过补丁的 dsh + node_modules**(含原生模块与 sharp wasm)打包成一个
自包含产物,普通 `npm i -g` 即可,无需 postinstall。与参考的 `dsh-termux` 包
行为一致。全量版目前属于**实验性/未验证**:这个大包的 npm 安装在测试中停滞;
优先使用方案一或精简版。

### 精简模式(体积小,已验证)— 推荐

```bash
npm i -g --allow-remote=all --allow-scripts="https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz" https://github.com/qrak/deepseek-harness-termux/releases/latest/download/dsh-termux.tgz
dsh web
```

postinstall 从 npm registry 拉取 `@deepseek-ai/dsh@0.4.0-rc.1`(npmjs→npmmirror
自动回退)、安装匹配版本的 sharp WebAssembly 回退、应用内置补丁、放入预编译原生
模块。产物小;安装时需要联网。**推荐的精简版(方案二)**(已端到端验证)。

## postinstall 做的事(精简模式)

1. `npm install -g --ignore-scripts --omit=dev @deepseek-ai/dsh@0.4.0-rc.1`(只下载,不编译)
2. 安装与当前 sharp 版本匹配的 `@img/sharp-wasm32`(图片附件需要)
3. 应用 `patches/` 里的 Termux 源码补丁
4. 放入预编译原生模块:
   - `node-pty/build/Release/pty.node`
   - `@deepseek-ai/node-addon-system-android-arm64/bin/system.node`(flock 绑定)
5. 校验 node-pty、sharp 与 flock,再修改 `dsh/lib/bin.js` 的 shebang,让 `dsh`
   命令自动带上 `--expose-internals`

整个流程幂等——重复安装会重新应用补丁并重新放置原生模块(npm 会先重新解包 `dsh`)。

## 环境要求

- **arm64(aarch64)** 的 Termux——本包只提供 android-arm64 二进制
- Node.js `^24.22.3` 或 `>=26.13.1` 以及 npm(与 `@deepseek-ai/dsh` 的 Node 要求
  一致;Termux:`pkg install nodejs npm`)
- `patch`(`pkg install patch`)——精简模式应用源码补丁时需要
- `ripgrep`(`pkg install ripgrep`)——glob/grep 工具需要
- 可选:`proot`(`pkg install proot`)——启用 Android 上部分实现的 bash 沙箱运行器

## 维护者:重建预编译包

在一台 arm64 Termux 设备上执行:

```bash
# 1. 先得到一份可用的打补丁安装(顺便把 node-pty/flock 编译出来)
bash install.sh
# 2. 打包(默认两种模式都打)
DSH_DIR="$(npm root -g)/@deepseek-ai/dsh" bash scripts/build-prebuilt.sh
#    MODES=layered 或 MODES=full 只打其中一种
# 3. 在本仓库代码发布新 release 后,用户即可从上面的 releases/latest/download
#    地址安装(在此之前请安装本地 .tgz)
```

原生模块是 N-API,跨 Node 版本 ABI 兼容;当补丁、node-pty 或内置依赖变化时重新
构建。只有在重新验证补丁集之后,才同步更新 `install.js` 里的 `DSH_VERSION`。

## 说明

- `dsh` 命令(由 `@deepseek-ai/dsh` 自身安装,或由全量包内置)通过修改后的
  shebang 自动带上 `--expose-internals`。
- 两种模式都**不会**安装移动端 UI 插件;DSH 0.4 自带响应式 Web 布局。
