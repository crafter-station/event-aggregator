-- Indexes: per-calendar lookups on event_sources scanned the whole table; two indexes were exact duplicates.
CREATE INDEX IF NOT EXISTS event_sources_user_calendar_row_idx ON public.event_sources (user_id, calendar_row_id);
DROP INDEX IF EXISTS public.event_sources_user_canonical_idx; -- identical to event_sources_user_event_idx
DROP INDEX IF EXISTS public.badges_event_id_idx; -- identical to badges_event_created_idx

-- Asks the published app to refresh sources. pg_net is async; the long timeout lets one sync job finish.
CREATE OR REPLACE FUNCTION public.request_source_refresh(p_depth integer DEFAULT 0)
RETURNS bigint
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT net.http_post(
    url := 'https://eventrouter.lovable.app/api/public/hooks/refresh-sources',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer sb_publishable_pVIU9dJbqAXs2zswfFESnw_0vH3mLNZ'
    ),
    body := jsonb_build_object('depth', p_depth),
    timeout_milliseconds := 120000
  );
$$;
REVOKE ALL ON FUNCTION public.request_source_refresh(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.request_source_refresh(integer) TO service_role;

-- Called by the refresh hook at the end of each run. Retires the hourly timer in favour of a daily
-- one the first time the chaining-aware hook runs, and chains another run while jobs are ready.
CREATE OR REPLACE FUNCTION public.source_refresh_tick(p_more boolean, p_depth integer DEFAULT 0)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'refresh-sources-hourly') THEN
    PERFORM cron.unschedule('refresh-sources-hourly');
    PERFORM cron.schedule('refresh-sources-daily', '14 6 * * *', 'select public.request_source_refresh()');
  END IF;
  IF p_more THEN
    PERFORM public.request_source_refresh(p_depth);
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.source_refresh_tick(boolean, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.source_refresh_tick(boolean, integer) TO service_role;

-- RLS: evaluate auth.uid() once per query instead of once per row. Same rows allowed.
ALTER POLICY "Users manage their own api tokens" ON public.api_tokens USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users delete own badges" ON public.badges USING (((select auth.uid()) = user_id));
ALTER POLICY "Users manage own calendar groups" ON public.calendar_groups USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own calendar merge audit" ON public.calendar_merge_audit USING (((select auth.uid()) = user_id));
ALTER POLICY "Users delete own canonical events" ON public.canonical_events USING (((select auth.uid()) = user_id));
ALTER POLICY "Users insert own canonical events" ON public.canonical_events WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own canonical events" ON public.canonical_events USING (((select auth.uid()) = user_id));
ALTER POLICY "Users update own canonical events" ON public.canonical_events USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own event changes" ON public.event_change_log USING (((select auth.uid()) = user_id));
ALTER POLICY "Users delete own event sources" ON public.event_sources USING (((select auth.uid()) = user_id));
ALTER POLICY "Users insert own event sources" ON public.event_sources WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own event sources" ON public.event_sources USING (((select auth.uid()) = user_id));
ALTER POLICY "Users update own event sources" ON public.event_sources USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users manage their own event style presets" ON public.event_style_presets USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own sync jobs" ON public.event_sync_jobs USING (((select auth.uid()) = user_id));
ALTER POLICY "Users can read their own Notion page links" ON public.notion_event_pages USING (((select auth.uid()) = user_id));
ALTER POLICY "Users can read their own Notion sync settings" ON public.notion_sync_settings USING (((select auth.uid()) = user_id));
ALTER POLICY "Users manage their own saved views" ON public.saved_event_views USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users delete own scraped events" ON public.scraped_events USING (((select auth.uid()) = user_id));
ALTER POLICY "Users insert own scraped events" ON public.scraped_events WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own scraped events" ON public.scraped_events USING (((select auth.uid()) = user_id));
ALTER POLICY "Users update own scraped events" ON public.scraped_events USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Read system or own templates" ON public.templates USING (((is_system = true) OR ((select auth.uid()) = created_by)));
ALTER POLICY "Users delete own templates" ON public.templates USING ((((select auth.uid()) = created_by) AND (is_system = false)));
ALTER POLICY "Users insert own templates" ON public.templates WITH CHECK ((((select auth.uid()) = created_by) AND (is_system = false)));
ALTER POLICY "Users update own templates" ON public.templates USING ((((select auth.uid()) = created_by) AND (is_system = false))) WITH CHECK ((((select auth.uid()) = created_by) AND (is_system = false)));
ALTER POLICY "Users delete own calendar aliases" ON public.user_calendar_aliases USING (((select auth.uid()) = user_id));
ALTER POLICY "Users insert own calendar aliases" ON public.user_calendar_aliases WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own calendar aliases" ON public.user_calendar_aliases USING (((select auth.uid()) = user_id));
ALTER POLICY "Users update own calendar aliases" ON public.user_calendar_aliases USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users delete own calendars" ON public.user_luma_calendars USING (((select auth.uid()) = user_id));
ALTER POLICY "Users insert own calendars" ON public.user_luma_calendars WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own calendars" ON public.user_luma_calendars USING (((select auth.uid()) = user_id));
ALTER POLICY "Users update own calendars" ON public.user_luma_calendars USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users delete own luma key row" ON public.user_luma_keys USING (((select auth.uid()) = user_id));
ALTER POLICY "Users insert own luma key row" ON public.user_luma_keys WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own luma key row" ON public.user_luma_keys USING (((select auth.uid()) = user_id));
ALTER POLICY "Users update own luma key row" ON public.user_luma_keys USING (((select auth.uid()) = user_id)) WITH CHECK (((select auth.uid()) = user_id));
ALTER POLICY "Users read own roles" ON public.user_roles USING (((select auth.uid()) = user_id));