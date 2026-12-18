# Dockerfile for verify
FROM node:20-alpine AS base

RUN npm install -g pnpm@9.1.0
WORKDIR /app

# Copy the workspace so pnpm can resolve every importer in the lockfile
COPY . .
RUN pnpm install --frozen-lockfile
RUN pnpm --filter @innovasci/verify... build

FROM node:20-alpine AS runner
WORKDIR /app/apps/verify
ENV NODE_ENV=production

COPY --from=base /app/apps/verify/.next ./.next
COPY --from=base /app/apps/verify/package.json ./package.json
COPY --from=base /app/apps/verify/next.config.js ./next.config.js
COPY --from=base /app/apps/verify/public ./public
COPY --from=base /app/apps/verify/node_modules ./node_modules
COPY --from=base /app/node_modules /app/node_modules
COPY --from=base /app/packages /app/packages

EXPOSE 3000
CMD ["node", "node_modules/next/dist/bin/next", "start", "-p", "3000"]
