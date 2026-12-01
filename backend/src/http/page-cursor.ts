import { BadRequestException } from "@nestjs/common";
import type { IncomingMessage } from "node:http";

export function pageCursor(request: IncomingMessage): string | undefined {
  const query = new URL(request.url ?? "/", "http://localhost").searchParams;
  if (Array.from(query.keys()).some((key) => key !== "after") || query.getAll("after").length > 1 ||
      Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined) {
    throw new BadRequestException("Page selection is invalid");
  }
  return query.has("after") ? query.get("after")! : undefined;
}
