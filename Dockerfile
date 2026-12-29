# One Dockerfile for all three services: docker build --build-arg APP=tickets .
FROM node:24-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
COPY apps/kit/package.json apps/kit/
COPY apps/tutoring/package.json apps/tutoring/
COPY apps/tickets/package.json apps/tickets/
COPY apps/services/package.json apps/services/
RUN npm ci --omit=dev --no-audit --no-fund

FROM node:24-alpine
ARG APP
ARG VERSION=dev
WORKDIR /app
COPY --from=deps /app/node_modules node_modules
COPY apps/kit apps/kit
COPY apps/$APP apps/$APP
ENV NODE_ENV=production APP_NAME=$APP APP_VERSION=$VERSION PORT=3000
USER node
EXPOSE 3000
CMD ["sh", "-c", "exec node apps/$APP_NAME/server.js"]
