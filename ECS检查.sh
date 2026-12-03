#!/usr/bin/env bash
# 在部署后的 Ubuntu ECS 上执行，只读取状态，不安装或修改服务。
set -u

WEBUI_CHECK_PORT="${1:-8080}"
WEBUI_CHECK_BODY="$(mktemp)"
trap 'rm -f "$WEBUI_CHECK_BODY"' EXIT

printf '\n检查时间：\n'
date --iso-8601=seconds

printf '\n初始化状态：\n'
cloud-init status --long || true

printf '\n应用安装进程：\n'
ps -eo pid,etimes,pcpu,pmem,args | grep '[p]ip install open-webui' || true

printf '\n安装日志末尾：\n'
if [ -f /var/log/open-webui-bootstrap.log ]; then
  tail -n 50 /var/log/open-webui-bootstrap.log
else
  printf '安装日志尚未生成。\n'
fi

printf '\n应用服务状态：\n'
systemctl status open-webui.service --no-pager -l || true

printf '\nSSH 和应用监听端口：\n'
ss -lntp | grep -E ":22[[:space:]]|:${WEBUI_CHECK_PORT}[[:space:]]" || true

printf '\n应用日志末尾：\n'
journalctl -u open-webui.service --no-pager -n 30 || true

printf '\n系统盘空间：\n'
df -h /

printf '\n本机应用健康检查：\n'
WEBUI_CHECK_HTTP_CODE="$(curl --silent --show-error --max-time 10 \
  --output "$WEBUI_CHECK_BODY" --write-out '%{http_code}' \
  "http://127.0.0.1:${WEBUI_CHECK_PORT}/health")"
WEBUI_CHECK_CURL_EXIT=$?
printf 'HTTP 状态码：%s\n' "$WEBUI_CHECK_HTTP_CODE"
cat "$WEBUI_CHECK_BODY"
printf '\n'

if [ "$WEBUI_CHECK_CURL_EXIT" -eq 0 ] &&
   [ "$WEBUI_CHECK_HTTP_CODE" = "200" ] &&
   systemctl is-active --quiet open-webui.service &&
   python3 -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1])).get("status") is True else 1)' "$WEBUI_CHECK_BODY"; then
  printf '结果：应用已就绪，可通过输出的 site_url 测试网页。\n'
  exit 0
fi

printf '结果：应用尚未就绪，请结合初始化状态、安装进度和服务日志判断。\n'
exit 1
