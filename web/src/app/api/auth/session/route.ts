import { NextRequest, NextResponse } from "next/server";
import {
  backend,
  errorResponse,
  getSession,
  removeSession,
  WebError,
} from "@/lib/server/session";
export const runtime = "nodejs";
export async function GET(request: NextRequest) {
  try {
    const { id, session } = await getSession(request);
    const response = await backend("/auth/me", {
      headers: { Authorization: "Bearer " + session.access },
    });
    if (response.status === 401) {
      await removeSession(id);
      throw new WebError("UNAUTHORIZED", 401);
    }
    if (!response.ok) throw new WebError("API_UNAVAILABLE", 503);
    return NextResponse.json(
      {
        success: true,
        data: { user: (await response.json()).data, csrf: session.csrf },
      },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (error) {
    return errorResponse(error);
  }
}
