import { NextRequest, NextResponse } from "next/server";
import {
  backend,
  clearSessionCookie,
  csrfGuard,
  errorResponse,
  getSession,
  originGuard,
  removeSession,
} from "@/lib/server/session";
export const runtime = "nodejs";
export async function POST(request: NextRequest) {
  try {
    originGuard(request);
    const { id, session } = await getSession(request);
    csrfGuard(request, session);
    let revoked = false;
    try {
      revoked = (
        await backend("/auth/logout", {
          method: "POST",
          headers: { Authorization: "Bearer " + session.access },
        })
      ).ok;
    } catch {
      revoked = false;
    } finally {
      await removeSession(id);
    }
    const response = NextResponse.json(
      { success: true, data: { logged_out: true, server_revoked: revoked } },
      { headers: { "Cache-Control": "no-store" } },
    );
    clearSessionCookie(response);
    return response;
  } catch (error) {
    return errorResponse(error);
  }
}
