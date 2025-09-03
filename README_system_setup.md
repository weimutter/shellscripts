# system_setup.sh — 使用说明

说明
本说明针对脚本 [`system_setup.sh`](system_setup.sh:1)。

功能
- 检测 Linux 发行版并选择合适包管理器
- 建议并可创建交换文件（swap）
- 安装软件：Docker、Miniconda、Nginx、Certbot、NVM（交互选择）
- 添加新用户并配置 SSH 公钥、sudo 权限、docker 组
- 一些实用函数：获取内存、计算 swap、大部分操作会启用并启动相应服务

要求
- 必须以 root 身份运行（脚本会检测并退出）
- 需要能访问互联网（安装软件包/下载脚本）
- 目标系统应支持脚本中使用的包管理器之一（apt/dnf/zypper）

快速使用
```bash
# 以 root 运行（或 sudo）
sudo bash system_setup.sh
```

交互行为
- 启动后会检测当前 swap 状态，并提示是否创建或调整 swap
- 进入软件选择菜单，逐项选择要安装的软件（可多选）
- 是否添加新用户会有提示，创建用户时会要求输入用户名和 SSH 公钥

主要函数（实现概览）
- detect_distro：识别发行版并设置 DISTRO, VERSION
- get_pkg_commands：根据 DISTRO 设置 PKG_UPDATE / PKG_INSTALL / PKG_REMOVE
- calculate_swap_size / get_system_memory / setup_swap：计算并创建 swap
- install_docker / install_miniconda / install_nginx / install_certbot / install_nvm：软件安装逻辑
- setup_new_user：创建用户、配置 sudoers、写入 authorized_keys 并禁止密码登录
- install_software：交互式的软件选择菜单

注意事项（安全）
- 脚本会修改系统配置（/etc/fstab、/etc/sudoers.d、/etc/profile.d、/etc/ssh/sshd_config 等），请确保在可恢复环境中执行或先备份重要配置
- 创建 swap 会写入 /etc/fstab，若需回滚请手动删除对应行并 swapoff
- 创建用户后会写入无密码 sudoers，若不需要请在创建后手动删除 /etc/sudoers.d/<user>

故障排查
- 若某一步安装失败，检查网络、包管理器日志和系统日志（例如 journalctl 或 /var/log/apt/term.log）
- Docker 启动失败：查看 systemctl status docker 与 journalctl -u docker
- SSH 配置修改导致无法登录：使用控制台或恢复模式，用备份还原 /etc/ssh/sshd_config

可定制项
- 脚本顶部定义了颜色与一些变量，安装包行为可在各个 install_* 函数中调整
- 若需要非交互执行，可进一步改造脚本以接受命令行参数或环境变量

参考文件
- 脚本：[`system_setup.sh`](system_setup.sh:1)
- 相关脚本（仓库中）：[`configure_ssh.sh`](configure_ssh.sh:1)

许可证
MIT（示例脚本，使用前请自行审阅并负责运行后果）