import { withSupabase } from "npm:@supabase/server@1.9.2";

type JsonRecord = Record<string, unknown>;
type BoardPosition = { row: number; col: number };

function isRecord(value: unknown): value is JsonRecord {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isGameId(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(value)
  );
}

function readPosition(value: unknown): BoardPosition | null {
  if (!isRecord(value)) return null;
  const { row, col } = value;
  if (
    typeof row !== "number" ||
    !Number.isInteger(row) ||
    row < 0 ||
    row > 6 ||
    typeof col !== "number" ||
    !Number.isInteger(col) ||
    col < 0 ||
    col > 6
  ) {
    return null;
  }
  return { row, col };
}

function invalidRequest(message: string): Response {
  return Response.json({ error: message }, { status: 400 });
}

export default {
  fetch: withSupabase({ auth: "user" }, async (request, ctx) => {
    if (request.method !== "POST") {
      return Response.json({ error: "Method not allowed" }, { status: 405 });
    }

    let payload: unknown;
    try {
      payload = await request.json();
    } catch {
      return invalidRequest("Request body must be valid JSON.");
    }

    if (!isRecord(payload) || typeof payload.action !== "string") {
      return invalidRequest("A game action is required.");
    }

    let rpcName: string;
    let rpcArgs: JsonRecord;

    switch (payload.action) {
      case "create":
        if (typeof payload.isPublic !== "boolean") {
          return invalidRequest("isPublic must be a boolean.");
        }
        rpcName = "create_game";
        rpcArgs = { p_is_public: payload.isPublic };
        break;

      case "join_code":
        if (
          typeof payload.code !== "string" ||
          payload.code.trim().length === 0
        ) {
          return invalidRequest("An invite code is required.");
        }
        rpcName = "join_game";
        rpcArgs = { p_invite_code: payload.code.trim() };
        break;

      case "join_public":
        if (!isGameId(payload.gameId)) {
          return invalidRequest("A valid game ID is required.");
        }
        rpcName = "join_game";
        rpcArgs = { p_game_id: payload.gameId };
        break;

      case "choose_side":
        if (
          !isGameId(payload.gameId) ||
          (payload.side !== "fox" && payload.side !== "hen")
        ) {
          return invalidRequest("A valid game ID and side are required.");
        }
        rpcName = "choose_game_side";
        rpcArgs = { p_game_id: payload.gameId, p_side: payload.side };
        break;

      case "start":
      case "leave":
        if (!isGameId(payload.gameId)) {
          return invalidRequest("A valid game ID is required.");
        }
        rpcName =
          payload.action === "start" ? "start_game" : "leave_game_lobby";
        rpcArgs = { p_game_id: payload.gameId };
        break;

      case "move": {
        const from = readPosition(payload.from);
        const to = readPosition(payload.to);
        if (!isGameId(payload.gameId) || !from || !to) {
          return invalidRequest(
            "A valid game ID and board positions are required.",
          );
        }
        rpcName = "submit_game_move";
        rpcArgs = {
          p_game_id: payload.gameId,
          p_from_row: from.row,
          p_from_col: from.col,
          p_to_row: to.row,
          p_to_col: to.col,
        };
        break;
      }

      default:
        return invalidRequest("Unsupported game action.");
    }

    const { data, error } = await ctx.supabase.rpc(rpcName, rpcArgs);
    if (error) {
      console.error("Game API database request failed.", {
        action: payload.action,
        code: error.code,
        message: error.message,
      });
      return Response.json(
        { error: error.message, code: error.code },
        { status: error.code === "42501" ? 403 : 400 },
      );
    }

    return Response.json(data);
  }),
};
