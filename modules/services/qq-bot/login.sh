set -eu
status=0
python3 -I "$PAIR" || status=$?
case "$status" in
  0) ;;
  10) systemctl restart podman-neronet.service ;;
  *) exit "$status" ;;
esac
for _ in {1..60}; do
  if curl -fsS -m 2 -o /dev/null http://127.0.0.1:5099/ 2>/dev/null; then
    echo 'NeroNet  http://127.0.0.1:15199/'
    secret=/var/lib/neronet/bot/webui-initial-password.txt
    if test -s "$secret"; then
      echo '管理页初始密码（请在页面内更改）'
      runuser -u neronet -- cat "$secret"
      echo
    fi
    echo '在管理页的运行总览中显示二维码，确认账号后扫码。请勿分享二维码或密码。'
    exit 0
  fi
  sleep 1
done
echo '管理页尚未就绪。'
exit 1
