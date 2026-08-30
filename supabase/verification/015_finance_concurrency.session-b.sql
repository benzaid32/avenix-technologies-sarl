-- Session B: wait until A has inserted the uncommitted void, then attempt to
-- issue the same charge. The canonical folio/charge locks must block this RPC;
-- after A commits, invoice issue must reject SQLSTATE 55000.
\set ON_ERROR_STOP on

set application_name = 'avenix-finance-race-b';

select pg_catalog.pg_advisory_lock(530001);
select pg_catalog.pg_advisory_unlock(530001);

select p_receipt.result_entity_id as charge_id
from app_private.finance_command_receipts as p_receipt
where p_receipt.actor_user_id = '53000000-0000-4000-8000-000000000007'
  and p_receipt.request_id = '53100000-0000-4000-8000-000000000005'
\gset

select p_receipt.result_entity_id as document_id
from app_private.finance_command_receipts as p_receipt
where p_receipt.actor_user_id = '53000000-0000-4000-8000-000000000007'
  and p_receipt.request_id = '53100000-0000-4000-8000-000000000006'
\gset

begin;
set local statement_timeout = '30s';
set local lock_timeout = '20s';
select set_config(
  'request.jwt.claims',
  '{"sub":"53000000-0000-4000-8000-000000000007","role":"authenticated","aal":"aal2"}',
  true
);
select set_config('avenix_test.finance_race_charge_id', :'charge_id', true);
select set_config('avenix_test.finance_race_document_id', :'document_id', true);
set local role authenticated;

do $loser$
declare
  p_rejected boolean := false;
begin
  begin
    perform public.finance_issue_invoice(
      current_setting('avenix_test.finance_race_document_id')::uuid,
      array[current_setting('avenix_test.finance_race_charge_id')::uuid],
      1,
      '53100000-0000-4000-8000-000000000008'
    );
  exception when object_not_in_prerequisite_state then
    if sqlerrm not in (
      'Every invoice source must be an active, uninvoiced charge in the same folio',
      'Every invoice source must remain unclaimed by a void or another invoice'
    ) then
      raise exception 'Invoice lost for an unexpected reason: %', sqlerrm;
    end if;
    p_rejected := true;
  end;

  if not p_rejected then
    raise exception 'Concurrent invoice issue accepted a charge already voided by session A';
  end if;
end;
$loser$;

reset role;
update public.avenix_finance_concurrency_evidence
set invoice_rejected = true
where fixture_id;
commit;
