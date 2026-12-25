-- A NAME IS TEXT, NOT THE XML IT ARRIVED IN. The fund-filing reader kept an XML escape as it stood, so
-- 1,233 securities (432 of them companies) and 303 issuers were named `FLOOR &amp; DECOR HOLDINGS, INC.`
-- on their own pages. SEC's insider data sets carry 926 titles a filer's software had escaped twice
-- (`President &amp; CEO`). muffin-ingest unescapes both from now on; this corrects what is stored.
--
-- `&amp;` is replaced last, so a text escaped twice loses one level and never two.

create or replace function pg_temp.plain(p_text text) returns text language sql immutable as $$
  select replace(replace(replace(replace(replace(replace(p_text,
           '&lt;', '<'), '&gt;', '>'), '&quot;', '"'), '&apos;', ''''), '&#39;', ''''), '&amp;', '&')
$$;

update market.security set name = pg_temp.plain(name)
 where name is distinct from pg_temp.plain(name);

update market.issuer set name = pg_temp.plain(name)
 where name is distinct from pg_temp.plain(name);

update market.security_merge set dropped_name = pg_temp.plain(dropped_name)
 where dropped_name is distinct from pg_temp.plain(dropped_name);

-- Filtered on the escape first: the table holds 5.5 million lines.
update market.insider_trade
   set owner_name = pg_temp.plain(owner_name), owner_title = pg_temp.plain(owner_title),
       security_type = pg_temp.plain(security_type)
 where (coalesce(owner_name, '') || ' ' || coalesce(owner_title, '') || ' ' || coalesce(security_type, '')) like '%&%;%'
   and (owner_name, owner_title, security_type)
       is distinct from (pg_temp.plain(owner_name), pg_temp.plain(owner_title), pg_temp.plain(security_type));
