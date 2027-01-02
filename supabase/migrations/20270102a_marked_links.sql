-- Marked links: which post or mailing a counted action came from, and through which channel. Both are names
-- we give ourselves and are the same for everybody who gets the link; nothing about the visitor.
-- New kind "registered": the form of ti.to or Eventbrite on an event page reported a finished order.
-- Rows older than 13 months go with the rest (events.purge_old_usage).
-- Apply BEFORE deploying the functions "metric" and "stats": they write and read these columns.

alter table events.metric
  add column if not exists campaign text
    check (campaign ~ '^\d{2}(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])-[a-z][a-z0-9]{1,11}(-\d{4})?$'),
  add column if not exists channel text
    check (channel ~ '^[a-z]{2,24}$');

-- For the daily job that carries the totals to monday: totals per event page and marked link, and the page of each event
-- (an event keeps its first address, so it cannot be worked out from the name). Counts only, without signed-in staff.
create or replace function public.marked_links_report()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'pages', (select coalesce(jsonb_object_agg(e.monday_item_id::text, e.slug), '{}'::jsonb)
              from events.event e
              where e.monday_item_id is not null and e.slug is not null and e.published and e.removed_at is null
                and e.kind <> 'external' and e.event_date >= current_date - 60),
    'links', (select coalesce(jsonb_agg(to_jsonb(l) order by l.page, l.campaign, l.channel), '[]'::jsonb)
              from (select split_part(m.page, '/', 3) as page, m.campaign, m.channel,
                           count(*) filter (where m.kind = 'view') as visits,
                           count(*) filter (where m.kind = 'register') as opened,
                           count(*) filter (where m.kind = 'registered') as registered
                    from events.metric m
                    where m.campaign is not null and m.channel is not null and m.role <> 'staff'
                      and m.page ~ '^/events/[^/]+/$'
                    group by 1, 2, 3) l))
$$;
revoke all on function public.marked_links_report() from public, anon, authenticated;
grant execute on function public.marked_links_report() to service_role;

alter table events.metric drop constraint if exists metric_kind_check;
alter table events.metric add constraint metric_kind_check check (kind in (
  'view', 'register', 'ad_view', 'ad_click', 'mail_click', 'search', 'filter',
  'kn_topic', 'kn_search', 'kn_finder', 'home_click', 'booking_open', 'svc_click',
  'pl_story', 'pl_source', 'pl_vote', 'pl_filter', 'pl_search',
  'team_click', 'membership_click', 'lang_switch', 'member_click', 'registered'));
