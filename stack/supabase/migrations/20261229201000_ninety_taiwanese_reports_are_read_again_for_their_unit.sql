-- NINETY TAIWANESE REPORTS ARE READ AGAIN FOR THEIR UNIT (muffin-ingest's `a unit per share is no report's unit`).
--
-- The reader took the first unit a report prints for all of it. In five reports that was the unit of a figure per
-- share, `(單位:元)`, so Micro-Star's 2013 and 2014 and Parade's 2014, 2015 and 2017 were stored a thousand times too
-- small. In 85 others, mostly of 2013 and 2014, no unit is in the text at all (the headings are pictures), and their
-- segment tables were refused: Delta, Uni-President, Formosa Taffeta. Issuers report in thousands by rule.
--
-- Named one by one because the other 6,509 reports read the same (compared over every report held, 2026-12-29). Each of
-- the 196 totals they give is within a factor of four of the company's nearest other year. The rows are kept until the
-- re-read replaces them. Applied after the reader rolls.
with named as (
  select unnest(array[
      '201304_1216', '201304_2208', '201304_2228', '201304_2308', '201304_2312', '201304_2317', '201304_2328',
      '201304_2337', '201304_2347', '201304_2376', '201304_2377', '201304_2385', '201304_2451', '201304_2539',
      '201304_2605', '201304_2707', '201304_3036', '201304_3324', '201304_3413', '201304_4164', '201304_5203',
      '201304_5269', '201304_5522', '201304_6196', '201304_6197', '201304_6278', '201304_6290', '201304_6412',
      '201404_1434', '201404_1565', '201404_1714', '201404_2208', '201404_2228', '201404_2308', '201404_2312',
      '201404_2328', '201404_2337', '201404_2376', '201404_2377', '201404_2385', '201404_2392', '201404_2451',
      '201404_2605', '201404_2707', '201404_2855', '201404_3030', '201404_3036', '201404_3037', '201404_3324',
      '201404_3702', '201404_4164', '201404_4966', '201404_5522', '201404_6196', '201404_6197', '201404_6278',
      '201404_6290', '201404_6412', '201404_8210', '201404_9933', '201404_9945', '201504_2337', '201504_2605',
      '201504_2855', '201504_4966', '201504_6290', '201504_8150', '201604_2337', '201604_5269', '201604_6290',
      '201604_8150', '201704_2337', '201704_2855', '201704_4966', '201704_6290', '201704_8150', '201804_2337',
      '201804_2912', '201804_6290', '201804_8150', '201904_2337', '201904_3131', '201904_6290', '201904_8150',
      '201904_9938', '202104_8150', '202204_8150', '202304_8150', '202404_8150', '202504_8150'
    ]) || '_AI1.pdf' as accession_number)
update market.security_filing f
   set segments_parser_version = 0
  from named n
 where f.accession_number = n.accession_number and f.source_code = 'mops' and f.segments_parsed_at is not null;
