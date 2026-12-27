CREATE OR REPLACE FUNCTION market.split_requeues_statements()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  update market.security_statement st set derived_at = null
    from (select security_id, max(ex_date) as ex_date from changed where kind = 'split' group by 1) c
   where st.security_id = c.security_id and st.statement = 'income' and st.derived_at is not null
     and coalesce(st.share_basis, st.as_of::date) < c.ex_date;
  return null;
end;
$function$;
