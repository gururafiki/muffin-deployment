-- Nine more European countries are read: Austria, Greece, Ireland, Portugal, Luxembourg, Iceland,
-- Hungary, Cyprus and Lithuania (Phase 6c step 7).
--
-- filings.xbrl.org, which the lane already asks for ten countries, holds their companies' annual reports
-- too, and keeps them current: of 110 of their companies asked on 2026-12-29, 102 are in it. NOT ENABLED, because the index stopped collecting them: Poland and Romania (their newest reports are
-- of 2022) and Czechia (2020). Germany, Switzerland and Malta are not in it.
--
-- THEIR LANGUAGES: 38 rows of words in German, Portuguese, Greek, Hungarian and Icelandic, from the wordings
-- of some two hundred reports fetched that day, and five of places: the names Unicode's locale data gives the
-- countries the reports name (Portuguese ones were here already). One more row names the regions reports print in the languages already read: AAK's `Nord- och
-- Sydamerika` was no place, so its four regions were four products.
--
-- THE READER CHANGES WITH THEM (version 15), and every held report is read again. What it changes for the ten
-- countries already covered is measured over all 3,697 held reports in muffin-ingest's pull request: companies
-- whose list of countries stood under the segments' heading were served that list as their businesses
-- (Sandvik, Holmen, Munters, Alleima, HMS), and the revenue note now adds the kinds of split the segment note
-- leaves out. The re-read is stage 2 alone and asks the index for nothing.
--
-- APPLIED AFTER THE ROLL of the reader, as every version is. Idempotent. Guarded by
-- tests/europe-s-segment-notes-are-read-by-rule.sql.

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('esef', 'label', '(?i)^davon\b', 'subset', 124, 'German'),
  ('esef', 'label', '(?i)^(innenums[aä]tz|innenerlös|ums[aä]tz(e|erlöse)? mit anderen segmenten|konzerninterne ums)', 'skip', 119, 'German'),
  ('esef', 'label', '(?i)^(summe|gesamt) (der )?(berichts|geschäfts)?segmente|^zwischensumme\b', 'subtotal', 114, 'German'),
  ('esef', 'label', '(?i)^((.+ )?gesamt|summe|konzern|summe konzern|gesamtkonzern|\S+ konzern|gruppe)$', 'total', 109, 'German'),
  ('esef', 'label', '(?i)^(über-?leitung|konsoli-?dierung|eliminierung)', 'adjustment', 103, 'German'),
  ('esef', 'label', '(?i)^(umsatz|umsätze|umsatzerlöse|außenums[aä]tz(e|erlöse)?|segmentumsätze|gesamtumsatz|(umsätze|umsatzerlöse) mit (dritten|externen kund\S*)|(externe|summe der) umsatzerlöse)( \d(, ?\d)*)?$', 'revenue', 99, 'German'),
  ('esef', 'label', '(?i)^(betriebserträge|operative erträge)( \d(, ?\d)*)?$', 'total_income', 96, 'German'),
  ('esef', 'label', '(?i)^(betriebsergebnis|operatives ergebnis|ergebnis der betrieblichen (geschäfts)?tätigkeit)( \d(, ?\d)*)?$', 'operating_income', 89, 'German'),
  ('esef', 'heading', '(?i)überleitungsrechnung|(wichtige|wesentliche|große) kunden|großkunden', 'skip', 59, 'German'),
  ('esef', 'label', '(?i)^(vendas|receitas|réditos?|rendimentos) (inter|intra)-?\s?(segment|grupo)|^inter-segmentos$|^(vendas|receitas) (a )?outros segmentos', 'skip', 118, 'Portuguese'),
  ('esef', 'label', '(?i)^(vendas|vendas e (prestaç(ão|ões) de )?serviços( prestados)?|volume de negócios|(vendas (a )?)?clientes (externos|exterior(es)?)|réditos?|receitas)$', 'revenue', 98, 'Portuguese'),
  ('esef', 'label', '(?i)^produto bancário$', 'total_income', 95, 'Portuguese'),
  ('esef', 'label', '(?i)^resultados? operaciona(l|is)$', 'operating_income', 88, 'Portuguese'),
  ('esef', 'label', '(?i)^(grupo|consolidado)$', 'total', 108, 'Portuguese'),
  ('esef', 'label', '(?i)^(ajustament|anulaç)', 'adjustment', 100, 'Portuguese'),
  ('esef', 'label', '(?i)^d[oae]s? (quais|qual)\b', 'subset', 123, 'Portuguese'),
  ('esef', 'label', '(?i)^sales and services rendered$', 'revenue', 95, 'Galp, in English'),
  ('esef', 'heading', '(?i)τομ(ε(ίς|ακή|ων)|έ(ας|α|ων|ις))|δραστηριότητ', 'business', 29, 'Greek'),
  ('esef', 'heading', '(?i)γεωγραφικ', 'geography', 39, 'Greek'),
  ('esef', 'label', '(?i)^(διατομεακ|ενδοομιλικ|(πωλήσεις|έσοδα) (μεταξύ|από άλλους) τομέ?)', 'skip', 117, 'Greek'),
  ('esef', 'label', '(?i)^([οό]μιλος( σ[υύ]νολο)?|σ[υύ]νολο( ομίλου)?|ενοποιημέν[αο])$', 'total', 107, 'Greek'),
  ('esef', 'label', '(?i)^(απαλοιφ[έε]ς|προσαρμογ[έε]ς|εγγραφ[έε]ς ενοποίησης)', 'adjustment', 102, 'Greek'),
  ('esef', 'label', '(?i)^((συνολικ[έε]ς |σ[υύ]νολο )?πωλ[ήη]σε(ις|ων)|κύκλος εργασιών|(πωλήσεις σε|έσοδα από) τρίτους|έσοδα από πελάτες)$', 'revenue', 97, 'Greek'),
  ('esef', 'label', '(?i)^((συνολικά )?καθαρά (λειτουργικά )?έσοδα|συνολικά έσοδα|σύνολο (καθαρών )?εσόδων)$', 'total_income', 94, 'Greek'),
  ('esef', 'heading', '(?i)szegmens|üzletág', 'business', 28, 'Hungarian'),
  ('esef', 'heading', '(?i)földrajzi|országonként', 'geography', 38, 'Hungarian'),
  ('esef', 'label', '(?i)^(értékesítés szegmensek|szegmensek közötti (értékesítés|árbevétel)|csoporton belüli|belső árbevétel)', 'skip', 116, 'Hungarian'),
  ('esef', 'label', '(?i)^(összesen|(csoport )?(mind)?összesen|csoport|konszolidált)$', 'total', 106, 'Hungarian'),
  ('esef', 'label', '(?i)^(kiszűrések|szegmensek közötti (átadás|kiszűrés)|konszolidációs)', 'adjustment', 101, 'Hungarian'),
  ('esef', 'label', '(?i)^(összes árbevétel|(nettó |külső )?árbevétel|értékesítés nettó árbevétele( összesen)?|értékesítés csoporton kívüli\b.*)$', 'revenue', 96, 'Hungarian'),
  ('esef', 'label', '(?i)^((üzleti|üzemi) tevékenység (nyeresége|eredménye)\b.*|működési eredmény|üzemi eredmény)$', 'operating_income', 87, 'Hungarian'),
  ('esef', 'heading', '(?i)starfsþ[áæ]tt', 'business', 27, 'Icelandic'),
  ('esef', 'heading', '(?i)landsvæð|landfræðileg|markaðssvæð', 'geography', 37, 'Icelandic'),
  ('esef', 'label', '(?i)^(innbyrðis|millistarfsþátta|(sala|tekjur) milli)', 'skip', 115, 'Icelandic'),
  ('esef', 'label', '(?i)^(samtals|alls|samstæða( samtals)?)$', 'total', 105, 'Icelandic'),
  ('esef', 'label', '(?i)^(jöfnunarfærsl|milliviðskipti|eyðing)', 'adjustment', 99, 'Icelandic'),
  ('esef', 'label', '(?i)^(rekstrartekjur( og aðrar tekjur)?|seldar vörur( og þjónusta)?|tekjur( frá (ytri )?viðskiptavinum)?|leigutekjur|tekjur af vátryggingasamningum)$', 'revenue', 94, 'Icelandic'),
  ('esef', 'label', '(?i)^rekstrarhagnaður$', 'operating_income', 86, 'Icelandic'),
  ('esef', 'revenue_member', '(?i)^(Afghanistan|Albanien|Algerien|Angola|Argentinien|Armenien|Aserbaidschan|Australien|Bahrain|Bangladesch|Belarus|Belgien|Bolivien|Bosnien und Herzegowina|Botsuana|Brasilien|Bulgarien|Chile|China|Costa Rica|Côte d’Ivoire|Deutschland|Dominikanische Republik|Dänemark|Ecuador|El Salvador|Estland|Finnland|Frankreich|Georgien|Ghana|Griechenland|Guatemala|Indien|Indonesien|Irak|Iran|Irland|Island|Israel|Italien|Jamaika|Japan|Jemen|Jordanien|Kambodscha|Kamerun|Kanada|Kasachstan|Katar|Kenia|Kirgisistan|Kolumbien|Kroatien|Kuba|Kuwait|Lettland|Libanon|Libyen|Liechtenstein|Litauen|Luxemburg|Malaysia|Malta|Marokko|Mauritius|Mexiko|Monaco|Mongolei|Montenegro|Mosambik|Myanmar|Namibia|Nepal|Neuseeland|Nicaragua|Niederlande|Nigeria|Nordmazedonien|Norwegen|Oman|Pakistan|Panama|Paraguay|Peru|Philippinen|Polen|Portugal|Puerto Rico|Republik Moldau|Rumänien|Russland|Sambia|Saudi-Arabien|Schweden|Schweiz|Senegal|Serbien|Simbabwe|Singapur|Slowakei|Slowenien|Sonderverwaltungsregion Hongkong|Spanien|Sri Lanka|Syrien|Südafrika|Südkorea|Tadschikistan|Taiwan|Tansania|Thailand|Tschechien|Tunesien|Turkmenistan|Türkei|Uganda|Ukraine|Ungarn|Uruguay|Usbekistan|Venezuela|Vereinigte Arabische Emirate|Vereinigte Staaten|Vereinigtes Königreich|Vietnam|Zypern|Ägypten|Äthiopien|Österreich|Südamerika|Mittel- und Osteuropa|Übriges Europa|Restliches Europa|Rest der Welt|Übrige Welt|Asien|Afrika|Naher Osten)$', 'geography', 89, 'places in German'),
  ('esef', 'revenue_member', '(?i)^(Αίγυπτος|Αγκόλα|Αζερμπαϊτζάν|Αιθιοπία|Ακτή Ελεφαντοστού|Αλβανία|Αλγερία|Αργεντινή|Αρμενία|Αυστρία|Αυστραλία|Αφγανιστάν|Βέλγιο|Βενεζουέλα|Βιετνάμ|Βολιβία|Βοσνία - Ερζεγοβίνη|Βουλγαρία|Βραζιλία|Βόρεια Μακεδονία|Γαλλία|Γερμανία|Γεωργία|Γκάνα|Γουατεμάλα|Δανία|Δομινικανή Δημοκρατία|Ελ Σαλβαδόρ|Ελβετία|Ελλάδα|Εσθονία|Ζάμπια|Ζιμπάμπουε|Ηνωμένα Αραβικά Εμιράτα|Ηνωμένες Πολιτείες|Ηνωμένο Βασίλειο|Ιαπωνία|Ινδία|Ινδονησία|Ιορδανία|Ιράκ|Ιράν|Ιρλανδία|Ισημερινός|Ισλανδία|Ισπανία|Ισραήλ|Ιταλία|Κάτω Χώρες|Κένυα|Κίνα|Καζακστάν|Καμερούν|Καμπότζη|Καναδάς|Κατάρ|Κιργιστάν|Κολομβία|Κουβέιτ|Κούβα|Κροατία|Κόστα Ρίκα|Κύπρος|Λίβανος|Λετονία|Λευκορωσία|Λιβύη|Λιθουανία|Λιχτενστάιν|Λουξεμβούργο|Μάλτα|Μαλαισία|Μαρόκο|Μαυρίκιος|Μαυροβούνιο|Μεξικό|Μιανμάρ \(Βιρμανία\)|Μογγολία|Μοζαμβίκη|Μολδαβία|Μονακό|Μπανγκλαντές|Μπαχρέιν|Μποτσουάνα|Νέα Ζηλανδία|Ναμίμπια|Νεπάλ|Νιγηρία|Νικαράγουα|Νορβηγία|Νότια Αφρική|Νότια Κορέα|Ομάν|Ουγγαρία|Ουγκάντα|Ουζμπεκιστάν|Ουκρανία|Ουρουγουάη|Πακιστάν|Παναμάς|Παραγουάη|Περού|Πολωνία|Πορτογαλία|Πουέρτο Ρίκο|Ρουμανία|Ρωσία|Σαουδική Αραβία|Σενεγάλη|Σερβία|Σιγκαπούρη|Σλοβακία|Σλοβενία|Σουηδία|Σρι Λάνκα|Συρία|Τανζανία|Τατζικιστάν|Ταϊβάν|Ταϊλάνδη|Τζαμάικα|Τουρκία|Τουρκμενιστάν|Τσεχία|Τυνησία|Υεμένη|Φιλιππίνες|Φινλανδία|Χιλή|Χονγκ Κονγκ ΕΔΠ Κίνας|Ευρώπη|Ελλάδα|Λοιπές χώρες|Υπόλοιπη Ευρώπη|Διεθν[ήώέ]\S*|Λοιπή Ευρώπη)$', 'geography', 88, 'places in Greek'),
  ('esef', 'revenue_member', '(?i)^(Afganisztán|Albánia|Algéria|Angola|Argentína|Ausztria|Ausztrália|Azerbajdzsán|Bahrein|Banglades|Belarusz|Belgium|Bolívia|Bosznia-Hercegovina|Botswana|Brazília|Bulgária|Chile|Ciprus|Costa Rica|Csehország|Dominikai Köztársaság|Dánia|Dél-Korea|Dél-afrikai Köztársaság|Ecuador|Egyesült Arab Emírségek|Egyesült Királyság|Egyesült Államok|Egyiptom|Elefántcsontpart|Etiópia|Finnország|Franciaország|Fülöp-szigetek|Ghána|Grúzia|Guatemala|Görögország|Hollandia|Hongkong KKT|Horvátország|India|Indonézia|Irak|Irán|Izland|Izrael|Jamaica|Japán|Jemen|Jordánia|Kambodzsa|Kamerun|Kanada|Katar|Kazahsztán|Kenya|Kirgizisztán|Kolumbia|Kuba|Kuvait|Kína|Lengyelország|Lettország|Libanon|Liechtenstein|Litvánia|Luxemburg|Líbia|Magyarország|Malajzia|Marokkó|Mauritius|Mexikó|Mianmar|Moldova|Monaco|Mongólia|Montenegró|Mozambik|Málta|Namíbia|Nepál|Nicaragua|Nigéria|Norvégia|Németország|Olaszország|Omán|Oroszország|Pakisztán|Panama|Paraguay|Peru|Portugália|Puerto Rico|Románia|Salvador|Spanyolország|Srí Lanka|Svájc|Svédország|Szaúd-Arábia|Szenegál|Szerbia|Szingapúr|Szlovákia|Szlovénia|Szíria|Tajvan|Tanzánia|Thaiföld|Tunézia|Tádzsikisztán|Törökország|Türkmenisztán|Uganda|Ukrajna|Uruguay|Venezuela|Vietnám|Zambia|Zimbabwe|Észak-Macedónia|Észtország|Írország|Örményország|Új-Zéland|Üzbegisztán|Európa|Közép- és Kelet-Európa|Egyéb országok|Ázsia)$', 'geography', 87, 'places in Hungarian'),
  ('esef', 'revenue_member', '(?i)^((the|les|(all )?other( individually immaterial)?|rest of( the)?|övriga|øvrige|andra|autres?|reste de l.|resto( de| del)?|otros|altri|muut?|north(ern)?( and)?|south(ern)?( and)?|east(ern)?( and)?|west(ern)?( and)?|central( and| &)?|continental|mainland|kontinental) ?)*(europe(an( union)? countries)?|european union|eu( countries)?|americas?|australasia|africa|pacific region|nord-? ?(och syd)?amerika|sydamerika|syd- & centralamerika|latinamerika|central- och sydamerika|nord- och sydamerika|sør-amerika|nord-amerika|oceanien|skandinavien|scandinavia|baltikum|the baltics|baltic states|länder( inom eu| utanför eu| inom europa| utanför europa)?|marknader|europeiska länder|(?<=øvrige )land|sudam[ée]rica|norteam[ée]rica|ibero-?am[ée]rica|europe|uni[óo]n europea|pa[íi]ses( ocde)?|áfrica|asie|oriente medio|medio oriente|americhe|europa u\.?e\.?|union européenne|amériques?|afrique|pays nordiques|méditerranée|étranger|moyen-? ?orient( et afrique)?|république tchèque|czech republic|republic of ireland|united states( of america)?|southeast asia|middle east( and africa| & africa)?|eu maat|eurooppa|amerikat|pays (matures|émergents)|amerikas|(asien|australien)/ ?pazifik|nouvelles économies|(mature|emerging|developed) (markets|countries|economies)) ?[*†]?$', 'geography', 86, 'regions, in every language'),
  ('esef', 'revenue_member', '(?i)^(EUA|U[EK]|Resto d[aoe]s? .+|(Outros|Restantes) (países|mercados)|Mercado (interno|externo)|Austrália/ ?Ásia|Áfricas?|Ásia|Oce[âa]nia|América( Latina| do Norte| do Sul| Central)?|Outras geografias)$', 'geography', 85, 'places in Portuguese, beyond the names already held'),
  ('esef', 'revenue_member', '(?i)^(Afganistan|Albanía|Alsír|Angóla|Argentína|Armenía|Aserbaídsjan|Austurríki|Bandaríkin|Bangladess|Barein|Belgía|Bosnía og Hersegóvína|Botsvana|Brasilía|Bretland|Bólivía|Búlgaría|Danmörk|Dóminíska lýðveldið|Egyptaland|Eistland|Ekvador|El Salvador|Eþíópía|Filippseyjar|Finnland|Frakkland|Fílabeinsströndin|Gana|Georgía|Grikkland|Gvatemala|Holland|Hvíta-Rússland|Indland|Indónesía|Jamaíka|Japan|Jemen|Jórdanía|Kambódía|Kamerún|Kanada|Kasakstan|Katar|Kenía|Kirgistan|Kostaríka|Króatía|Kína|Kólumbía|Kúba|Kúveit|Kýpur|Lettland|Liechtenstein|Litháen|Líbanon|Líbía|Lúxemborg|Malasía|Malta|Marokkó|Mexíkó|Mjanmar \(Búrma\)|Moldóva|Mongólía|Máritíus|Mónakó|Mósambík|Namibía|Nepal|Noregur|Norður-Makedónía|Nígería|Níkaragva|Nýja-Sjáland|Pakistan|Panama|Paragvæ|Perú|Portúgal|Pólland|Púertó Ríkó|Rúmenía|Rússland|Sambía|Sameinuðu arabísku furstadæmin|Senegal|Serbía|Simbabve|Singapúr|Slóvakía|Slóvenía|Spánn|Srí Lanka|Suður-Afríka|Suður-Kórea|Svartfjallaland|Sviss|Svíþjóð|Sádi-Arabía|Síle|Sýrland|Tadsíkistan|Tansanía|Taíland|Taívan|Tyrkland|Tékkland|Túnis|Túrkmenistan|Ungverjaland|Venesúela|Víetnam|sérstjórnarsvæðið Hong Kong|Ástralía|Írak|Íran|Írland|Ísland|Ísrael|Ítalía|Óman|Úganda|Úkraína|Úrúgvæ|Úsbekistan|Þýskaland|Evrópa|Norður-? ?Ameríka|Asía|Önnur (Evrópu)?lönd|Færeyjar|Norðurlönd(in)?|Evrópusambandið)$', 'geography', 84, 'places in Icelandic')
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

insert into market.disclosure_coverage (source_code, country_iso2)
select 'esef', c from unnest(array['AT','GR','IE','PT','LU','IS','HU','CY','LT']) c
on conflict do nothing;

update market.segment_parser set version = 15 where regulator = 'esef' and version < 15;
