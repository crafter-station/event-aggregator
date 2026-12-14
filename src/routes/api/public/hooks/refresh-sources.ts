import { createFileRoute } from "@tanstack/react-router";
import { timingSafeEqual } from "crypto";
import { selectDueForAutoRefresh, shouldContinueRefresh } from "@/lib/scheduled-refresh";

const TIME_BUDGET_MS = 25_000;

// Screens stray traffic only. Safe to replay: each source refreshes at most once per 3 days.
function authorized(request: Request): boolean {
  const secret = process.env.SUPABASE_PUBLISHABLE_KEY ?? process.env.VITE_SUPABASE_PUBLISHABLE_KEY;
  const token = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") ?? "";
  if (!secret || !token) return false;
  const a = Buffer.from(token);
  const b = Buffer.from(secret);
  return a.length === b.length && timingSafeEqual(a, b);
}

export const Route = createFileRoute("/api/public/hooks/refresh-sources")({
  server: {
    handlers: {
      POST: async ({ request }) => {
        if (!authorized(request)) return Response.json({ error: "Unauthorized" }, { status: 401 });
        const started = Date.now();
        const { supabaseAdmin } = await import("@/integrations/supabase/client.server");
        const depth = await request
          .json()
          .then((body: unknown) => Number((body as { depth?: unknown } | null)?.depth) || 0)
          .catch(() => 0);
        const {
          countReadySyncJobs,
          enqueueSource,
          processNextSyncJob,
          recoverOrphanQueuedSources,
          recoverStaleSyncLeases,
        } = await import("@/lib/calendar-sync.server");
        const recoveredLeases = await recoverStaleSyncLeases();
        const recoveredOrphans = await recoverOrphanQueuedSources();
        const { data, error } = await supabaseAdmin
          .from("user_luma_calendars")
          .select("id,user_id,sync_status,last_sync_attempted_at")
          .eq("sync_enabled", true)
          .is("merged_into_id", null)
          .limit(5000);
        if (error) return Response.json({ error: error.message }, { status: 500 });
        const due = selectDueForAutoRefresh(data ?? []);
        for (const row of due)
          await enqueueSource(row.user_id, row.id, "scheduled", undefined, "maintenance");
        let processed = 0;
        while (Date.now() - started < TIME_BUDGET_MS && (await processNextSyncJob())) processed++;
        // The timer fires once a day. While runnable jobs remain, ask the
        // database to call this hook again so the queue drains in one go and
        // the database can go idle afterwards. The same call retires the old
        // hourly timer. Failing here only delays the rest to the next run.
        const ready = await countReadySyncJobs();
        const more = shouldContinueRefresh({ processed, ready, depth });
        const { error: tickError } = await supabaseAdmin.rpc(
          "source_refresh_tick" as never,
          { p_more: more, p_depth: depth + 1 } as never,
        );
        if (tickError) console.warn("[refresh-sources] tick failed", tickError.message);
        return Response.json({
          queued: due.length,
          processed,
          ready,
          continued: more && !tickError,
          recoveredLeases,
          recoveredOrphans,
        });
      },
    },
  },
});
