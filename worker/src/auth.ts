import { createHash, randomBytes, timingSafeEqual } from "node:crypto";

// Hashing first gives timingSafeEqual the equal-length inputs it requires.
const digest = (value: string) => createHash("sha256").update(value).digest();
export const tokenHash = (token: string) => digest(token).toString("hex");
export const newToken = () => randomBytes(32).toString("base64url");

/** Owner 0 for AUTH_TOKEN (the gateway's admin), a person's id for their own token, else null. */
export async function authorize(request: Request, env: Env): Promise<number | null> {
  const header = request.headers.get("Authorization") ?? "";
  // Fail closed when the secret was never set, rather than matching an empty token.
  if (!env.AUTH_TOKEN || !header.startsWith("Bearer ")) return null;
  const token = header.slice(7);
  if (timingSafeEqual(digest(token), digest(env.AUTH_TOKEN))) return 0;
  if (!token) return null;
  try {
    // An indexed lookup by hash: the token itself is never stored or compared in the clear.
    const row = await env.DB.prepare("SELECT id FROM users WHERE token_hash = ?").bind(tokenHash(token)).first<{ id: number }>();
    return row?.id ?? null;
  } catch {
    // A D1 outage must not lock the admin out; it only stops invited tokens.
    return null;
  }
}
