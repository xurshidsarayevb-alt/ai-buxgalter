import { NextRequest, NextResponse } from "next/server";
import {
  backend,
  errorResponse,
  jsonBody,
  originGuard,
  WebError,
} from "@/lib/server/session";
export const runtime = "nodejs";
export async function POST(
  request: NextRequest,
  { params }: { params: Promise<{ action: string }> },
) {
  try {
    originGuard(request);
    const { action } = await params;
    const routes: Record<string, string> = {
      request: "/auth/challenges",
      verify: "/auth/verify",
      reset: "/auth/reset-password",
    };
    if (!Object.hasOwn(routes, action)) throw new WebError("NOT_FOUND", 404);
    const response = await backend(routes[action], {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(await jsonBody(request)),
    });
    return NextResponse.json(await response.json(), {
      status: response.status,
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return errorResponse(error);
  }
}
