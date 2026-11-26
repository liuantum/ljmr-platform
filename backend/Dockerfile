# LJMR API. Build: docker build -t ljmr-api backend
FROM node:22-alpine
ENV NODE_ENV=production TZ=Asia/Kolkata
RUN apk add --no-cache tzdata
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY tsconfig.json ./
COPY src ./src
COPY migrations ./migrations
COPY assets ./assets
USER node
EXPOSE 4000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s CMD wget -qO- http://127.0.0.1:4000/api/health || exit 1
# Apply any new migrations, then start the API.
CMD ["sh", "-c", "node --import tsx src/migrate.ts && (if [ -n \"$ADMIN_EMAIL\" ]; then node --import tsx src/create-admin.ts || true; fi) && exec node --import tsx src/index.ts"]
