#!/bin/bash
# B1-4 生产换包·只读基线取证（零写入）
set -u
D=/data/html/ryd-utc-admin
echo ===WHOAMI===
id
echo ===DIR_PERMS===
ls -ld "$D" "$D/dist"
test -w "$D" && echo PARENT_WRITABLE || echo PARENT_NOT_WRITABLE
test -w "$D/dist" && echo DIST_WRITABLE || echo DIST_NOT_WRITABLE
echo ===LIVE_ANCHOR_SHA===
sha256sum "$D/dist/index.html" "$D/dist/assets/index.314b3540.js" "$D/dist/assets/index.94df3758.css"
echo ===LIVE_BYTES===
stat -c '%n %s' "$D/dist/index.html" "$D/dist/assets/index.314b3540.js" "$D/dist/assets/index.94df3758.css"
echo ===LIVE_FILE_COUNT===
find "$D/dist" -type f | wc -l
echo ===DISK===
df -h /data | tail -1
echo ===NGINX_MASTER===
ps -eo pid,lstart,cmd | grep 'nginx: master' | grep -v grep
echo ===VHOST_SHA===
sha256sum /usr/local/openresty/nginx/conf/servers/ryd-utc.conf
echo ===HTTP_INDEX===
curl -s -o /tmp/b14p-index-body.html -w 'HTTP=%{http_code}\n' 'http://127.0.0.1:8000/' -H 'Host: utc.nlxq.net'
sha256sum /tmp/b14p-index-body.html
rm -f /tmp/b14p-index-body.html
echo ===OLD_JS_HTTP===
curl -s -o /dev/null -w 'HTTP=%{http_code}\n' 'http://127.0.0.1:8000/assets/index.314b3540.js' -H 'Host: utc.nlxq.net'
echo ===BACKUP_DIRS===
ls -d "$D"/dist.pre-* "$D"/dist.old-* "$D"/dist.bak* 2>/dev/null
echo ===BACKUP_20261226_INDEX===
sha256sum "$D/dist.pre-G2-20261226/index.html" 2>/dev/null || echo NO_20261226_BACKUP
echo ===STAGING_NAME_FREE===
test -e "$D/dist.new-b14" && echo STAGING_NAME_OCCUPIED || echo STAGING_NAME_FREE
test -e "$D/dist.pre-G2-20261230" && echo BACKUP_NAME_OCCUPIED || echo BACKUP_NAME_FREE
test -e "$D/dist.old-G2-20261230" && echo OLD_NAME_OCCUPIED || echo OLD_NAME_FREE
echo ===DONE===