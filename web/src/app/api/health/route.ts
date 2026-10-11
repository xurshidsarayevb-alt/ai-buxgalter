import { NextResponse } from "next/server";
import { backend, redisClient } from "@/lib/server/session";
export const runtime = "nodejs";
export async function GET() {
  try {
    const [api] = await Promise.all([
      backend("/health/ready", { signal: AbortSignal.timeout(3000) }),
      redisClient().then((client) => client.ping()),
    ]);
    return NextResponse.json(
      { ready: api.ok },
      { status: api.ok ? 200 : 503, headers: { "Cache-Control": "no-store" } },
    );
  } catch {
    return NextResponse.json(
      { ready: false },
      { status: 503, headers: { "Cache-Control": "no-store" } },
    );
  }
}
