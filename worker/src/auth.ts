import { createHash, timingSafeEqual } from "node:crypto";

// Hashing first gives timingSafeEqual the equal-length inputs it requires.
const digest = (value: string) => createHash("sha256").update(value).digest();

export function authorized(request: Request, env: Env): boolean {
  const header = request.headers.get("Authorization") ?? "";
  // Fail closed when the secret was never set, rather than matching an empty token.
  if (!env.AUTH_TOKEN || !header.startsWith("Bearer ")) return false;
  return timingSafeEqual(digest(header.slice(7)), digest(env.AUTH_TOKEN));
}
