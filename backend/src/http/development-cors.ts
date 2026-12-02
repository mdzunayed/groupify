import type { INestApplication } from "@nestjs/common";

export function configureDevelopmentCors(app: INestApplication) {
  if (!["development", "test"].includes(process.env.NODE_ENV ?? "") || !process.env.GROUPIFY_DEV_WEB_ORIGINS?.trim()) return;
  const origins = process.env.GROUPIFY_DEV_WEB_ORIGINS.split(",").map((value) => value.trim());
  for (const value of origins) {
    const url = new URL(value);
    if (!["https:", "http:"].includes(url.protocol) || url.origin !== value || url.username || url.password) {
      throw new Error("Development web origins are invalid");
    }
  }
  app.enableCors({ origin: origins, credentials: false, methods: ["GET", "POST", "PATCH", "PUT", "DELETE", "OPTIONS"],
    allowedHeaders: ["Authorization", "Content-Type", "Cache-Control", "Idempotency-Key", "If-Match", "If-None-Match"],
    exposedHeaders: ["X-Request-Id", "ETag", "Cache-Control"], maxAge: 300 });
}
