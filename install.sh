#!/bin/bash
# ptunnel-ng ICMP tunnel server bootstrap
# target: Alibaba Cloud Linux / CentOS / RHEL / Ubuntu / Debian (x86_64)
set -u

step() { echo "==> $*"; }

step "[1/6] 检查系统"
. /etc/os-release 2>/dev/null || true
echo "    os=${PRETTY_NAME:-unknown} arch=$(uname -m)"
if [ "$(id -u)" -ne 0 ]; then
  echo "    ERROR: 需要 root，请用 sudo 运行"; exit 1
fi

step "[2/6] 安装编译依赖"
if command -v dnf >/dev/null 2>&1; then
  dnf -y install gcc make autoconf automake git tar >/dev/null 2>&1
elif command -v yum >/dev/null 2>&1; then
  yum -y install gcc make autoconf automake git tar >/dev/null 2>&1
elif command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null 2>&1
  apt-get install -y -qq gcc make autoconf automake git tar >/dev/null 2>&1
else
  echo "    ERROR: 没有找到包管理器"; exit 1
fi
for t in gcc make autoconf automake git; do
  command -v "$t" >/dev/null 2>&1 || { echo "    ERROR: 缺少 $t"; exit 1; }
done
echo "    依赖就绪"

step "[3/6] 拉取 ptunnel-ng 源码"
rm -rf /opt/ptunnel-ng
if ! git clone --depth 1 https://github.com/utoni/ptunnel-ng /opt/ptunnel-ng >/tmp/ptclone.log 2>&1; then
  echo "    ERROR: git clone 失败，看 /tmp/ptclone.log"; tail -5 /tmp/ptclone.log; exit 1
fi
cd /opt/ptunnel-ng || exit 1

step "[4/6] 编译"
./autogen.sh >/tmp/ptbuild.log 2>&1 || { echo "    ERROR: autogen 失败"; tail -20 /tmp/ptbuild.log; exit 1; }
./configure >>/tmp/ptbuild.log 2>&1 || { echo "    ERROR: configure 失败"; tail -20 /tmp/ptbuild.log; exit 1; }
make >>/tmp/ptbuild.log 2>&1 || { echo "    ERROR: make 失败"; tail -20 /tmp/ptbuild.log; exit 1; }
install -m 755 src/ptunnel-ng /usr/local/bin/ptunnel-ng
echo "    $(/usr/local/bin/ptunnel-ng -h 2>&1 | head -1)"

step "[5/6] 配置 systemd 服务"
cat > /etc/systemd/system/ptunnel.service <<'UNIT'
[Unit]
Description=ptunnel-ng ICMP tunnel server
After=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/ptunnel-ng -s
Restart=always
RestartSec=3
AmbientCapabilities=CAP_NET_RAW
CapabilityBoundingSet=CAP_NET_RAW

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable ptunnel >/dev/null 2>&1 || true
echo "    已启用（未立即启动）"

step "[6/6] 检查 ICMP 入站"
if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
  firewall-cmd --permanent --add-protocol=icmp >/dev/null 2>&1
  firewall-cmd --reload >/dev/null 2>&1
  echo "    firewalld 已放行 icmp"
elif command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p icmp --icmp-type echo-request -j ACCEPT 2>/dev/null || \
  iptables -I INPUT -p icmp --icmp-type echo-request -j ACCEPT
  echo "    iptables 已放行 icmp echo-request"
fi

echo
echo "INSTALL_OK"
echo "启动命令：systemctl start ptunnel && systemctl status ptunnel"
echo "客户端（回校后）：ptunnel-ng -p <服务器IP> -lp 1080 -da 127.0.0.1 -dp 22"
