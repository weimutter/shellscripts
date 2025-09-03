# configure_ssh.sh — 使用说明

说明
本仓库包含用于配置 SSH 端口和保持连接的脚本：[`configure_ssh.sh`](configure_ssh.sh:1)。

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

许可证
本脚本按 MIT 风格使用，用户自行负责在目标主机上的安全和合规性。