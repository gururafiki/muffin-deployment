-- A segment figure the reader computed says so, and every other figure says it was printed
-- (20261220200000). The lane writes the column; a missing one fails every segment write.
begin;

do $$
declare
  v_type text;
  v_nullable boolean;
  v_default text;
begin
  select format_type(a.atttypid, a.atttypmod), not a.attnotnull, pg_get_expr(d.adbin, d.adrelid)
    into v_type, v_nullable, v_default
    from pg_attribute a
    left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
   where a.attrelid = 'market.security_segment'::regclass and a.attname = 'computed'
     and not a.attisdropped;
  if v_type is distinct from 'boolean' then
    raise exception 'market.security_segment.computed is %, not boolean', coalesce(v_type, 'missing');
  end if;
  if v_nullable then
    raise exception 'market.security_segment.computed may be null: a figure must say either way';
  end if;
  if v_default is distinct from 'false' then
    raise exception 'market.security_segment.computed defaults to %, not false: a printed figure was marked computed', v_default;
  end if;
end $$;

rollback;
