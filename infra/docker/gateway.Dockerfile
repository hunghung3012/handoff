FROM node:22-slim
RUN corepack enable
WORKDIR /app
COPY services/gateway/package.json services/gateway/pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile
COPY services/gateway ./
RUN pnpm build
CMD ["node", "dist/main.js"]
