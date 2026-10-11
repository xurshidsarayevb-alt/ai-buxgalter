import { NextRequest, NextResponse } from "next/server";
import {
  backend,
  createSession,
  errorResponse,
  jsonBody,
  originGuard,
  setSessionCookie,
  WebError,
} from "@/lib/server/session";
export const runtime = "nodejs";
export async function POST(request: NextRequest) {
  try {
    originGuard(request);
    const body = await jsonBody(request);
    const result = await backend("/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
    const data = await result.json();
    if (!result.ok)
      return NextResponse.json(data, {
        status: result.status,
        headers: { "Cache-Control": "no-store" },
      });
    try {
      const { id, session } = await createSession(data.data);
      const response = NextResponse.json(
        { success: true, data: { csrf: session.csrf } },
        { headers: { "Cache-Control": "no-store" } },
      );
      setSessionCookie(response, id);
      return response;
    } catch (error) {
      await backend("/auth/logout", {
        method: "POST",
        headers: { Authorization: "Bearer " + data.data.access_token },
      }).catch(() => {});
      throw error;
    }
  } catch (error) {
    return errorResponse(
      error instanceof SyntaxError
        ? new WebError("API_UNAVAILABLE", 502)
        : error,
    );
  }
}
