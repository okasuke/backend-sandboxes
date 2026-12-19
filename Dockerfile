# ---------------
# Initialize
# ---------------
FROM node:24-bookworm-slim AS initialize

ENV HOME=/home/node
ENV APP_HOME="$HOME/backend-api"

# APP_HOME、node_modules、npm のキャッシュを node ユーザーの持ち物にしておく
# （compose で volume にしたとき、所有者が node になる）
RUN mkdir -p "$APP_HOME/node_modules" "$HOME/.npm" && chown -R node:node "$APP_HOME" "$HOME/.npm"
WORKDIR $APP_HOME

USER node

# ---------------
# Build
# ---------------
# ローカル環境は initialize ステージしか使わず npm ci しないので、こちらで行う
FROM initialize AS build

COPY --chown=node:node package.json package-lock.json ./
RUN npm ci
COPY --chown=node:node tsconfig.json ./
COPY --chown=node:node src ./src
RUN npm run build

# ---------------
# Runtime（ECS 用）
# ---------------
FROM node:24-bookworm-slim AS runtime

ENV NODE_ENV=production
ENV PORT=3000
WORKDIR /home/node/backend-api

COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY --from=build /home/node/backend-api/dist ./dist

USER node
EXPOSE 3000
CMD ["node", "dist/index.js"]

# ---------------
# Final ― 既定のターゲットは本番用
# ---------------
# 最後のステージが既定のターゲットになる（CI は --target なしでビルドする）
FROM runtime AS final
