-- BRAZIL'S ANNUAL REPORTS ARE A LIVE SOURCE (the user's choice of 2026-12-25). Enabled once a first few
-- companies had been read live and checked, a Brazilian company counts as one whose filings can be
-- read, instead of one no regulator covers.
--
-- The data is CVM's, under the Open Database Licence: the app names it beside the figures.

update market.disclosure_source
   set enabled = true,
       note = 'Live since 2026-12-26: the annual filing (DFP) states three years of audited accounts as XML, '
              || 'and its notes are a PDF in Portuguese, read by the segment note reader and held to those '
              || 'accounts. Back to 2010. Open Database Licence (ODbL).'
 where code = 'cvm';
