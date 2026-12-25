#!/usr/bin/env bash
# Nomi 一键安装: 管理中心+本机 agent 同机安装。两条源码路径任选:
#  A) 本地源码包 (不依赖 GitHub): NOMI_LOCAL_TARBALL=/path/nomi.tar.gz sudo -E bash install.sh
#     可选 NOMI_LOCAL_BACKUP=/path/nomi-backup.nomibak 从本地加密备份恢复; 无需 token。
#  B) GitHub 私密仓库 (默认 simple003/nomi, NOMI_REPO 可覆盖): 交互输入 token 拉取。
#     token 用 fine-grained 且仅限该仓库: 只获取源码/恢复用 Contents: Read 即可;
#     启用自动同步 (默认关) 必须 Contents: Read and write, token 存本机 /etc/nomi-panel.env (0600)。
# 前置: Node.js >= 18 与 tar 须预装 (脚本只检查不自动安装系统软件)。
set -euo pipefail
umask 077
REPO="${NOMI_REPO:-simple003/nomi}"; BRANCH="${NOMI_BRANCH:-main}" # 个人仓库默认值, NOMI_REPO 可覆盖
LOCAL_TARBALL="${NOMI_LOCAL_TARBALL:-}"; LOCAL_BACKUP="${NOMI_LOCAL_BACKUP:-}"
[ "$(id -u)" = "0" ] || { echo "请以 root 权限运行: sudo bash install.sh" >&2; exit 1; }
if [ -z "$LOCAL_TARBALL" ]; then
  command -v curl >/dev/null || { echo "缺少 curl，请先用发行版包管理器预装后重试 (或改用 NOMI_LOCAL_TARBALL 本地源码包)" >&2; exit 1; }
fi
if [ -n "$LOCAL_TARBALL" ] && [ ! -f "$LOCAL_TARBALL" ]; then echo "本地源码包不存在: $LOCAL_TARBALL" >&2; exit 1; fi
if [ -n "$LOCAL_BACKUP" ] && [ ! -f "$LOCAL_BACKUP" ]; then echo "本地备份文件不存在: $LOCAL_BACKUP" >&2; exit 1; fi
# ---- 前置检查: Node >=18 / tar 只检查不自动安装 ----
node_ok() { command -v node >/dev/null && [ "$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)" -ge 18 ]; }
if ! node_ok; then
  echo "未找到 Node.js >= 18 (当前: $(node -v 2>/dev/null || echo 无))。请先用发行版包管理器预装 Node.js 18 或更高版本后重新运行 (脚本不自动安装系统软件)。" >&2; exit 1
fi
command -v tar >/dev/null || { echo "缺少 tar，请先用发行版包管理器预装后重试" >&2; exit 1; }
echo "[nomi] Node 已就绪: $(node -v)"
# ---- 交互输入 ----
if [ -n "$LOCAL_TARBALL" ]; then
  echo "[nomi] 本地源码包模式: $LOCAL_TARBALL (不访问 GitHub, 无需 token)"
  GITHUB_TOKEN="${GITHUB_TOKEN:-}"
else
  if [ -z "${GITHUB_TOKEN:-}" ]; then read -rsp "GitHub token (仅限 $REPO 仓库): " GITHUB_TOKEN; echo; fi
  [ -n "$GITHUB_TOKEN" ] || { echo "token 不能为空 (或改用 NOMI_LOCAL_TARBALL 本地源码包)" >&2; exit 1; }
fi
read -rp "管理员账号 [admin]: " ADMIN_USER; ADMIN_USER="${ADMIN_USER:-admin}"
while :; do
  read -rsp "管理员密码: " ADMIN_PW; echo
  read -rsp "请再次输入以确认: " ADMIN_PW2; echo
  [ -n "$ADMIN_PW" ] && [ "$ADMIN_PW" = "$ADMIN_PW2" ] && break
  echo "两次输入不一致或为空，请重新输入"
done
read -rp "管理中心端口 [8787]: " PORT; PORT="${PORT:-8787}"
case "$PORT" in *[!0-9]*|'') echo "端口必须为数字" >&2; exit 1;; esac
[ "$PORT" -ge 1 ] && [ "$PORT" -le 65535 ] || { echo "端口须为 1-65535" >&2; exit 1; }
BACKUP_PW=""
if [ -n "$LOCAL_BACKUP" ]; then
  RESTORE="y"; echo "[nomi] 将从本地加密备份恢复: $LOCAL_BACKUP"
  read -rsp "备份密码: " BACKUP_PW; echo
elif [ -n "$LOCAL_TARBALL" ]; then
  read -rp "从本地加密备份文件恢复? 输入 .nomibak 路径 (留空跳过): " LOCAL_BACKUP
  if [ -n "$LOCAL_BACKUP" ]; then
    [ -f "$LOCAL_BACKUP" ] || { echo "本地备份文件不存在: $LOCAL_BACKUP" >&2; exit 1; }
    RESTORE="y"; read -rsp "备份密码: " BACKUP_PW; echo
  else RESTORE="N"; fi
else
  read -rp "从 GitHub 私密仓库获取加密配置恢复? (换管理中心服务器选 y) [y/N]: " RESTORE; RESTORE="${RESTORE:-N}"
  if [ "$RESTORE" = "y" ] || [ "$RESTORE" = "Y" ]; then
    read -rsp "备份密码: " BACKUP_PW; echo
  fi
fi
read -rp "启用配置自动同步到 GitHub 私密仓库? (默认关, 本地备份即可; 启用需 token 有 Contents: Read and write) [y/N]: " AUTO_SYNC; AUTO_SYNC="${AUTO_SYNC:-N}"
if [ "$AUTO_SYNC" = "y" ] || [ "$AUTO_SYNC" = "Y" ]; then AUTO_SYNC="Y"; else AUTO_SYNC="n"; fi
if [ "$AUTO_SYNC" = "Y" ] && [ -z "${GITHUB_TOKEN:-}" ]; then
  echo "[nomi] 本地模式无 token, 自动同步保持关闭; 装好后可在管理中心「备份」页连接 GitHub 再开启。" >&2
  AUTO_SYNC="n"
fi
if [ "$AUTO_SYNC" != "n" ] && [ "$AUTO_SYNC" != "N" ]; then
  read -rp "确认刚才的 token 是 Contents: Read and write (不是 Read-only)? [y/N]: " TOKEN_WRITE
  if [ "$TOKEN_WRITE" != "y" ] && [ "$TOKEN_WRITE" != "Y" ]; then
    echo "[nomi] 已关闭自动同步: 只读 token 只能获取源码/恢复。为 Token 增加写入权限后，可重新运行本脚本启用。" >&2
    AUTO_SYNC="n"
  fi
fi
if [ "$AUTO_SYNC" != "n" ] && [ "$AUTO_SYNC" != "N" ] && [ -z "$BACKUP_PW" ]; then
  echo "备份密码是恢复配置的唯一钥匙: 至少 12 位, 不要与 GitHub/管理员密码相同, 请存入密码管理器或妥善保管；如遗忘将无法恢复。"
  while :; do
    read -rsp "设置备份密码 (至少 12 位): " BACKUP_PW; echo
    read -rsp "请再次输入以确认备份密码: " BACKUP_PW2; echo
    [ "${#BACKUP_PW}" -ge 12 ] && [ "$BACKUP_PW" = "$BACKUP_PW2" ] && break
    echo "备份密码不足 12 位或两次输入不一致，请重新输入"
  done
  unset BACKUP_PW2
fi
read -rp "本机同时作为被管服务器接入? [Y/n]: " LOCAL_AGENT; LOCAL_AGENT="${LOCAL_AGENT:-Y}"
# ---- 获取源码 ----
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if [ -n "$LOCAL_TARBALL" ]; then
  echo "[nomi] 使用本地源码包 $LOCAL_TARBALL …"
  cp "$LOCAL_TARBALL" "$TMP/src.tar.gz"
else
  echo "[nomi] 从 $REPO 获取源码…"
  curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/$REPO/tarball/$BRANCH" -o "$TMP/src.tar.gz"
fi
BACKUP_FILE=""
if [ -n "$LOCAL_BACKUP" ]; then
  cp "$LOCAL_BACKUP" "$TMP/nomi-backup.nomibak"; BACKUP_FILE="$TMP/nomi-backup.nomibak"
elif [ "$RESTORE" = "y" ] || [ "$RESTORE" = "Y" ]; then
  echo "[nomi] 从 $REPO 获取加密配置 backups/nomi-backup.nomibak …"
  if curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github.raw" \
      "https://api.github.com/repos/$REPO/contents/backups/nomi-backup.nomibak" -o "$TMP/nomi-backup.nomibak"; then
    BACKUP_FILE="$TMP/nomi-backup.nomibak"
  else
    echo "[nomi] 未能获取备份文件, 已中止: 当前已选择恢复配置，如继续全新安装, 自动同步可能覆盖仓库中的现有备份。请确认 Token 与仓库后重新运行；如确定全新安装，请在恢复选项中选择 N。" >&2
    exit 1
  fi
fi
tar -tzf "$TMP/src.tar.gz" | grep -Eq '(^/|(^|/)\.\.(/|$))' && { echo "源码包含不安全路径, 已拒绝" >&2; exit 1; }
tar --no-same-owner --no-same-permissions -xzf "$TMP/src.tar.gz" -C "$TMP"
SRC="$(find "$TMP" -maxdepth 2 -name install-panel.sh | head -1 | xargs -r dirname)"
[ -n "$SRC" ] && [ -f "$SRC/server/server.js" ] || { echo "源码包不完整" >&2; exit 1; }
# 恢复必须在装管理中心/启动自动同步之前先验备份密码, 否则新管理中心可能把空配置同步覆盖仓库备份
if [ -n "$BACKUP_FILE" ]; then
  echo "[nomi] 正在校验备份密码，校验通过后开始安装…"
  if ! NOMI_BACKUP_PASSWORD="$BACKUP_PW" node -e '
const fs=require("fs"); const b=require(process.argv[1]+"/server/backup.js");
const p=b.decryptBackup(JSON.parse(fs.readFileSync(process.argv[2],"utf8")), process.env.NOMI_BACKUP_PASSWORD);
console.log("[nomi] 备份校验通过: "+p.data.nodes.length+" 台服务器");
' "$SRC" "$BACKUP_FILE"; then
    echo "[nomi] 备份密码错误或备份包损坏, 已中止, 未安装、未覆盖仓库备份。" >&2
    exit 1
  fi
fi
# ---- 装管理中心 ----
if [ "$AUTO_SYNC" != "n" ] && [ "$AUTO_SYNC" != "N" ]; then
  NOMI_ADMIN_USER="$ADMIN_USER" NOMI_ADMIN_PASSWORD="$ADMIN_PW" \
  NOMI_GITHUB_TOKEN="$GITHUB_TOKEN" NOMI_BACKUP_PASSWORD="$BACKUP_PW" NOMI_BACKUP_REPO="$REPO" \
    bash "$SRC/install-panel.sh" --port "$PORT"
else
  NOMI_ADMIN_USER="$ADMIN_USER" NOMI_ADMIN_PASSWORD="$ADMIN_PW" bash "$SRC/install-panel.sh" --port "$PORT"
fi
unset GITHUB_TOKEN
if [ -n "$BACKUP_FILE" ]; then
  echo "[nomi] 导入已校验的加密配置…"
  NOMI_BACKUP_PASSWORD="$BACKUP_PW" node -e '
const fs=require("fs"); const b=require(process.argv[1]+"/server/backup.js");
const p=b.decryptBackup(JSON.parse(fs.readFileSync(process.argv[2],"utf8")), process.env.NOMI_BACKUP_PASSWORD);
console.log("[nomi] 配置校验通过: "+p.data.nodes.length+" 台服务器");
' "$SRC" "$BACKUP_FILE"
  systemctl stop nomi-panel || true
  NOMI_BACKUP_PASSWORD="$BACKUP_PW" node "$SRC/tools/backup.mjs" import --in "$BACKUP_FILE" --data /var/lib/nomi/data.json
  chown nomi:nomi /var/lib/nomi/data.json /var/lib/nomi/data.key 2>/dev/null || true
  chmod 600 /var/lib/nomi/data.json /var/lib/nomi/data.key 2>/dev/null || true
  systemctl start nomi-panel
  sleep 2
  echo "[nomi] 配置已恢复; 各服务器 agent 改 NOMI_SERVER 为新地址 (或双地址 旧,新) 后自动重连, token 不变"
  LOCAL_AGENT="n"
fi
unset BACKUP_PW
# ---- 本机 agent 接入 (管理中心服务器=被管机) ----
if [ "$LOCAL_AGENT" != "n" ] && [ "$LOCAL_AGENT" != "N" ]; then
  echo "[nomi] 接入本机 agent…"
  JAR="$TMP/cookies.txt"
  curl -fsS -c "$JAR" -H 'Content-Type: application/json' -H 'X-Nomi-Request: 1' \
    -d "{\"username\":\"$ADMIN_USER\",\"password\":\"$ADMIN_PW\"}" "http://127.0.0.1:$PORT/api/login" >/dev/null
  NODE_JSON="$(curl -fsS -b "$JAR" -H 'Content-Type: application/json' -H 'X-Nomi-Request: 1' \
    -d '{"name":"本机服务器"}' "http://127.0.0.1:$PORT/api/nodes")"
  NODE_TOKEN="$(printf '%s' "$NODE_JSON" | sed -n 's/.*"token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
  if [ -n "$NODE_TOKEN" ]; then
    bash "$SRC/agent/agent.sh" --server "http://127.0.0.1:$PORT" --token "$NODE_TOKEN" --name "$(hostname)"
  else echo "[nomi] 本机服务器创建失败, 可稍后在管理中心手动添加本机服务器" >&2; fi
  unset NODE_JSON NODE_TOKEN
fi
unset ADMIN_PW ADMIN_PW2
IP="$(hostname -I 2>/dev/null | awk '{print $1}')"; IP="${IP:-<本机IP>}"
echo "============================================================"
echo "[nomi] 安装完成。"
echo "[nomi] 访问地址: http://$IP:$PORT"
echo "[nomi] 管理员账号: $ADMIN_USER"
echo "[nomi] 提醒: 通过公网以明文 HTTP 访问存在安全风险，建议通过防火墙限制 $PORT 来源 IP, 或配置 HTTPS 反向代理。"
echo "============================================================"
