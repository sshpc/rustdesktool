# RustDesk Server Tool

一个交互式的 RustDesk Server 安装脚本，现在同时支持：

- Linux：使用官方发布的 Linux 预编译包安装 `hbbs` / `hbbr`
- macOS：由于官方发布页没有提供 macOS Server 二进制，本脚本会拉取官方源码并在本机编译，然后用 `launchd` 托管服务

仓库地址：
[https://github.com/sshpc/rustdesktool](https://github.com/sshpc/rustdesktool)

## 支持情况

### Linux

- 发行版：Ubuntu、Debian、CentOS、Rocky、AlmaLinux、Alpine
- 架构：`amd64`、`arm64`
- 服务管理：`systemd`

### macOS

- 架构：Intel(`amd64`) / Apple Silicon(`arm64`)
- 服务管理：`launchd`
- 安装方式：从官方 `rustdesk/rustdesk-server` 源码编译

## macOS 说明

截至官方 `rustdesk-server` `1.1.15` 发布版本，发布页提供的是 Linux zip/deb 资产，没有 macOS Server 预编译包。

因此这个脚本在 macOS 上会：

1. 下载 `rustdesk/rustdesk-server` 对应版本源码
2. 本机执行 `cargo build --release`
3. 安装生成的 `hbbs` / `hbbr`
4. 写入 `launchd` plist 到 `/Library/LaunchDaemons`

### macOS 前置依赖

先安装这些依赖：

```bash
xcode-select --install
brew install rust git
```

说明：

- 建议用普通用户运行脚本，脚本在需要写系统目录时会自动调用 `sudo`
- 首次编译 RustDesk Server 可能需要几分钟

## 使用方法

### 1. 克隆仓库

```bash
git clone https://github.com/sshpc/rustdesktool.git
cd rustdesktool
chmod +x rustdesktool.sh
```

### 2. 启动脚本

```bash
./rustdesktool.sh
```

如果你希望直接以 root 方式运行 Linux 安装，也可以：

```bash
sudo ./rustdesktool.sh
```

## 发布后的一键使用链接

如果你把这个仓库上传到你自己的 GitHub，例如：

```text
https://github.com/<你的用户名>/<你的仓库名>
```

那么可以像原项目一样提供这种一键使用方式。

### 标准链接

```bash
curl -fsSL https://raw.githubusercontent.com/<你的用户名>/<你的仓库名>/main/rustdesktool.sh -o rustdesktool.sh && chmod +x ./rustdesktool.sh && ./rustdesktool.sh
```

### 国内加速链接

```bash
curl -fsSL https://gh.ddlc.top/https://raw.githubusercontent.com/<你的用户名>/<你的仓库名>/main/rustdesktool.sh -o rustdesktool.sh && chmod +x ./rustdesktool.sh && ./rustdesktool.sh
```

```bash
curl -fsSL https://gh-proxy.com/https://raw.githubusercontent.com/<你的用户名>/<你的仓库名>/main/rustdesktool.sh -o rustdesktool.sh && chmod +x ./rustdesktool.sh && ./rustdesktool.sh
```

说明：

- 这里用 `curl` 而不是 `wget`，因为 macOS 默认自带 `curl`
- 上传到 GitHub 后，把 `<你的用户名>` 和 `<你的仓库名>` 替换成真实值即可
- 如果你的默认分支不是 `main`，需要把链接里的 `main` 改成实际分支名

## 菜单功能

- `Install`
- `Uninstall`
- `View status`
- `View public key`
- `Start service`
- `Stop service`
- `Update script`

说明：

- 这个分支里 `Update script` 已禁用，避免把本地的 macOS 适配改回上游原版脚本

## 安装目录

默认安装目录：

```text
/usr/local/rustdesk-server
```

公钥位置：

```text
/usr/local/rustdesk-server/id_ed25519.pub
```

日志目录：

```text
/usr/local/rustdesk-server/logs
```

## 服务文件位置

### Linux

```text
/usr/lib/systemd/system/RustDeskHbbs.service
/usr/lib/systemd/system/RustDeskHbbr.service
```

### macOS

```text
/Library/LaunchDaemons/com.rustdesk.hbbs.plist
/Library/LaunchDaemons/com.rustdesk.hbbr.plist
```

## 客户端配置

RustDesk 客户端中设置：

- ID Server：你的服务器 IP 或域名
- Relay Server：你的服务器 IP 或域名
- API Server：留空
- Key：服务端生成的公钥

## 端口

请确保这些端口已放行：

- `21115/tcp`
- `21116/tcp`
- `21116/udp`
- `21117/tcp`
- `21118/tcp`
- `21119/tcp`

作用说明：

- `21115`：NAT 测试
- `21116/tcp`：TCP 打洞与连接
- `21116/udp`：ID 注册与心跳
- `21117`：Relay 服务
- `21118` / `21119`：Web 相关端口

## 官方项目

- RustDesk Server: [https://github.com/rustdesk/rustdesk-server](https://github.com/rustdesk/rustdesk-server)
- RustDesk Client: [https://rustdesk.com/download](https://rustdesk.com/download)
