# configure_ssh.sh — 使用说明

说明
本仓库包含用于 Debian 12+ / Ubuntu 的可选初始化脚本，以及少量独立的运维小工具。

脚本一览
- `setup_debian_ubuntu_optional.sh`：Debian 12+ / Ubuntu 通用交互式初始化脚本（可选执行）。
  - 展示本机 IPv4/IPv6、IPv6 网关、IPv6 前缀（尽量从路由表推断，兼容 /64 /96 /128）及地址空间数量（理论值）
  - 给出临时配置 IPv6 的命令示例
  - 可选功能：swap（RAM<=8G 且大小=RAM*1，上限 8G，检查磁盘空间）、创建普通用户并写入 SSH 公钥（不改 sshd_config）、Docker（官方脚本）、nvm（最近 3 版本可选）、Miniconda、Go、Rust
  - 用法：
    ```bash
    sudo -i
    ./setup_debian_ubuntu_optional.sh
    ```

- `configure_ssh.sh`：配置 SSH 端口/keepalive/Fail2ban。用法：`bash configure_ssh.sh -p 2222 -y`
- `ipv6_random_curl.sh`：/64 随机 IPv6 地址发起 curl 访问。用法：`sudo ./ipv6_random_curl.sh -p 2001:db8:1234:abcd -u https://example.com --count 1`

功能
- 自定义 SSH 监听端口（Port）
- 配置 SSH keepalive（ClientAliveInterval / ClientAliveCountMax / TCPKeepAlive）
- 备份并修改 /etc/ssh/sshd_config
- 尝试开放防火墙端口（ufw / firewall-cmd）
- 安装并配置 fail2ban，创建 SSH jail 并支持白名单
- 重启 ssh 和 fail2ban 服务

要求
- 在支持 sudo 的系统上运行（脚本会在非 root 时自动 sudo）
- 推荐 systemd 系统（脚本也尝试兼容 sysvinit 的 service 命令）
- 可用的包管理器之一以便自动安装 fail2ban（apt/yum/dnf/pacman），否则需要手动安装

用法
```bash
bash configure_ssh.sh [options]
```
或使用可执行权限直接运行：
```bash
./configure_ssh.sh [options]
```

可用参数
- -p, --port PORT           设置 SSH 端口（默认 22）
- -w, --whitelist LIST      fail2ban 白名单，逗号分隔的 IP 或网段（例如 1.2.3.4,10.0.0.0/8）
- --no-keepalive            不修改 keepalive 设置
- --interval SECONDS        设置 ClientAliveInterval（默认 60）
- --count NUM               设置 ClientAliveCountMax（默认 99999）
- -y, --yes                 自动确认（跳过交互）
- -h, --help                显示帮助

行为细节
- 脚本会备份原始文件到 /etc/ssh/sshd_config.bak.TIMESTAMP
- 使用 upsert 方式添加或替换 sshd_config 中的 Port 和 keepalive 条目
- 若检测到 ufw 或 firewall-cmd，会尝试开放新端口
- 安装 fail2ban 后会在 /etc/fail2ban/jail.d/sshd_local.conf 写入 jail，包含 ignoreip（默认包含 127.0.0.1 和 ::1），若提供白名单参数会附加
- 脚本会尝试重启或重载 fail2ban 与 ssh 服务

重要提示（安全）
- 在远程操作时：先不要关闭当前 SSH 会话；在另一终端测试新端口连接：
```bash
ssh -p NEWPORT user@host
```
- 若重启 ssh 失败，可用备份还原：
```bash
sudo cp /etc/ssh/sshd_config.bak.TIMESTAMP /etc/ssh/sshd_config
sudo systemctl restart sshd
```
将 TIMESTAMP 替换为脚本输出的时间戳。

示例
- 修改端口并交互确认：
```bash
bash configure_ssh.sh -p 2222
```
- 修改端口、添加白名单并自动确认：
```bash
bash configure_ssh.sh -p 2222 -w 1.2.3.4,10.0.0.0/8 -y
```
- 仅修改 keepalive：
```bash
bash configure_ssh.sh --interval 120 --count 200 -y
```

故障排查
- fail2ban 未安装：请手动安装或确保系统包管理器可用
- 防火墙规则未生效：检查 ufw status 或 firewall-cmd --list-ports
- SSH 无法重启：查看 journalctl -u sshd 或 /var/log/auth.log 获取详细错误

文件
- 脚本文件：[`configure_ssh.sh`](configure_ssh.sh:1)
- 本说明文件：[`README.md`](README.md:1)

其他
- `ipv6_random_curl.sh`：在 /64 IPv6 网段内随机生成地址，通过 `curl --interface` 发起请求；支持定时/循环调用与日志输出。

systemd 定时任务（可选）
1. 复制示例配置：`sudo cp systemd/ipv6-random-curl.env.example /etc/default/ipv6-random-curl`
2. 编辑配置并填写 `--prefix`、`--url`、`--iface`：`sudo nano /etc/default/ipv6-random-curl`
3. 安装并启用定时器：
```bash
sudo cp systemd/ipv6-random-curl.service /etc/systemd/system/
sudo cp systemd/ipv6-random-curl.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now ipv6-random-curl.timer
```
4. 查看运行情况：`systemctl status ipv6-random-curl.timer` 或 `journalctl -u ipv6-random-curl.service`

许可证
本仓库脚本按 MIT 风格使用，用户自行负责在目标主机上的安全和合规性。
