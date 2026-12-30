-- FIVE KOREAN COMPANIES HAVE NO CURRENT PRICE BECAUSE THEY ARE ASKED FOR ON THE WRONG BOARD.
--
-- They trade on KOSDAQ, which Yahoo ends in .KQ. OpenFIGI's directory files both Korean boards under
-- one code, so the symbol lane wrote .KS (KOSPI), was told "no such symbol", asked OpenFIGI again and
-- got the same answer. Measured 2026-12-30: four of the five hold no price at all and Dawonsys none
-- since 2026-09-17. Yahoo answers all five under .KQ as ordinary shares with that day's price.
--
-- FIVE ROWS, NOT A RULE. The other board is not simply the right one when a symbol is refused: asked
-- the same way, 182400.KQ, 082640.KQ and 347770.KS answered as funds, which is how Yahoo shows a line
-- that is not there, and five more had no answer on either board.
--
-- Only a row still holding the refused symbol changes, so a correction made since is kept. The price
-- lane loads a history again when the symbol it was read under changes.
update market.security_provider_symbol p
   set symbol = c.right_symbol
  from (values
    ('KR7010170009', '010170.KS', '010170.KQ'),  -- Taihan Fiberoptics
    ('KR7031980006', '031980.KS', '031980.KQ'),  -- PSK Holdings
    ('KR7043260009', '043260.KS', '043260.KQ'),  -- Sungho Electronics
    ('KR7068240001', '068240.KS', '068240.KQ'),  -- Dawonsys
    ('KR7082920000', '082920.KS', '082920.KQ')   -- Vitzrocell
  ) as c (isin, refused, right_symbol)
  join market.security_identifier i on i.kind_code = 'isin' and i.value = c.isin
 where p.security_id = i.security_id
   and p.provider_code = 'yfinance'
   and p.symbol = c.refused
   and not exists (
     select 1 from market.security_provider_symbol other
      where other.provider_code = 'yfinance' and other.symbol = c.right_symbol
   );
