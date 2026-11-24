#!/usr/bin/env bash
# 前端发布脚本：由 GitHub Actions 通过 SSH 执行
# 用法：IMAGE_TAG=<git sha> bash deploy.sh
set -euo pipefail

: "${IMAGE_TAG:?缺少 IMAGE_TAG（应为 git sha）}"
APP_DIR="${APP_DIR:-/opt/coderag}"
cd "$APP_DIR"

# 1. 记录要运行的镜像版本
if grep -q '^FRONTEND_TAG=' .env; then
  sed -i "s|^FRONTEND_TAG=.*|FRONTEND_TAG=${IMAGE_TAG}|" .env
else
  printf '\nFRONTEND_TAG=%s\n' "$IMAGE_TAG" >> .env
fi

# 2. 拉取并重建前端
docker compose pull frontend
docker compose up -d --no-deps frontend

# 3. 启动/刷新 nginx（首次部署时旧容器的 80 端口可能仍被占用，失败不阻塞发布）
docker compose up -d --no-deps nginx || true
docker compose exec -T nginx nginx -s reload || true

# 4. 冒烟检查：直接查容器内 3000 端口
for i in $(seq 1 20); do
  if docker compose exec -T frontend wget -q --spider http://127.0.0.1:3000/ >/dev/null 2>&1; then
    echo "部署完成：前端健康检查通过（tag=${IMAGE_TAG}）"
    exit 0
  fi
  if [ "$i" -eq 20 ]; then
    echo "部署失败：前端未在预期时间内响应"
    docker compose logs --tail=80 frontend
    exit 1
  fi
  sleep 3
done
