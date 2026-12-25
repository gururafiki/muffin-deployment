-- HONG KONG'S ANNUAL REPORTS ARE A LIVE SOURCE. The lane has read 2,369 of 5,946 reports of 453 companies
-- since 2026-12-24, and the user decided on 2026-12-25 to keep it running, having been told that
-- HKEX's terms restrict automated access (umbrella docs/deferred/2026-12-25-two-exchanges-sites-restrict-
-- automated-use.md). Enabled, a Hong Kong company counts as one whose filings can be read, instead of
-- one no regulator covers.

update market.disclosure_source
   set enabled = true,
       note = 'Live since 2026-12-24, through the annual report''s PDF: nothing in it is tagged, but it is in '
              || 'English with a text layer, and its segment tables add up to its own income statement. '
              || 'Listed from 2007; reports before about 2010 are sometimes several files behind an index '
              || 'page, which are not read.'
 where code = 'hkex';
