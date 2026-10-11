import { NextRequest, NextResponse } from "next/server";
import {
  backend,
  errorResponse,
  jsonBody,
  originGuard,
} from "@/lib/server/session";
export const runtime = "nodejs";
export async function POST(request: NextRequest) {
  try {
    originGuard(request);
    const response = await backend("/auth/register", {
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
