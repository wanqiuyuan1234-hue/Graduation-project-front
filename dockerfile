# ---------- 1. 安装依赖 ----------
FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
# 使用国内镜像源 + 失败重试，避免访问 npmjs 时 ECONNRESET
RUN npm config set registry https://registry.npmmirror.com \
 && npm config set fetch-retries 5 \
 && npm config set fetch-retry-maxtimeout 120000 \
 && npm config set fetch-timeout 300000 \
 && npm ci

# ---------- 2. 构建 ----------
FROM node:22-alpine AS builder
WORKDIR /app
# NEXT_PUBLIC_* 会在 next build 时被内联进产物，必须在构建阶段注入
ARG NEXT_PUBLIC_API_BASE
ENV NEXT_PUBLIC_API_BASE=$NEXT_PUBLIC_API_BASE
ENV NEXT_TELEMETRY_DISABLED=1
COPY --from=deps /app/node_modules ./node_modules
COPY . .
RUN test -n "$NEXT_PUBLIC_API_BASE" || (echo "缺少构建参数 NEXT_PUBLIC_API_BASE（必须是绝对 URL）" && exit 1)
RUN npm run build

# ---------- 3. 运行 ----------
FROM node:22-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production \
    NEXT_TELEMETRY_DISABLED=1 \
    HOSTNAME=0.0.0.0 \
    PORT=3000

# standalone 产物（项目 build 脚本已把 static 和 public 复制进去）
COPY --from=builder --chown=node:node /app/public ./public
COPY --from=builder --chown=node:node /app/.next/standalone ./
# 再显式复制一次，防止 build 脚本变化导致缺失
COPY --from=builder --chown=node:node /app/.next/static ./.next/static

# 运行时可能写缓存，确保 node 用户可写
RUN mkdir -p /app/.next/cache && chown -R node:node /app/.next

USER node

EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
    CMD wget -q --spider http://127.0.0.1:3000/ || exit 1

CMD ["node", "server.js"]
