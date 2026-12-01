-- Atomic claim submission. Run in the Supabase SQL Editor for existing projects.
-- The app uploads the private proof first, then calls this function.
create or replace function public.submit_item_claim(
  target_report_id bigint,
  target_claimer_id uuid,
  target_security_answer text,
  target_proof_image_url text
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_claim_id bigint;
begin
  if auth.uid() is null
     or target_claimer_id is distinct from auth.uid()
     or not public.has_app_access() then
    raise exception 'You are not allowed to submit this claim';
  end if;

  insert into public.claims (report_id, claimer_id, security_answer, proof_image_url, status)
  select target_report_id, auth.uid(), coalesce(target_security_answer, ''),
         target_proof_image_url, 'pending'
  where exists (
    select 1 from public.reports r
    where r.id = target_report_id
      and r.status = 'unclaimed'
      and r.reporter_id <> auth.uid()
  )
  returning id into new_claim_id;

  if new_claim_id is null then
    raise exception 'This item is no longer available to claim';
  end if;

  update public.reports
  set status = 'pending_review'
  where id = target_report_id and status = 'unclaimed';

  if not found then
    raise exception 'This item is no longer available to claim';
  end if;

  return new_claim_id;
end;
$$;

revoke all on function public.submit_item_claim(bigint, uuid, text, text) from public, anon;
grant execute on function public.submit_item_claim(bigint, uuid, text, text) to authenticated;
