/**
 * Where each upstream lives — configurable so an HTTP cache can sit in front of it.
 *
 * WHY THIS EXISTS. Re-running a resource after fixing a parser used to mean re-fetching everything
 * from a rate-limited provider. With a caching proxy in front, the same run re-issues the same URLs
 * and is served from disk. Nothing here is cache LOGIC — these are hostnames, exactly as
 * `OPENBB_API_URL` already is (`index.ts`, `openbbFetcher(baseUrl)`). The TTLs, the keys and the
 * eviction all live in the proxy; a caller cannot tell whether it was served from cache.
 *
 * EVERY DEFAULT IS THE REAL ORIGIN, which is what makes the proxy optional: with none of these set
 * the functions talk to the providers directly, exactly as before. That is deliberate — a cache
 * that can take production down when it is removed is not worth having.
 *
 * READ LAZILY, NEVER AT MODULE SCOPE. A top-level `Deno.env.get` executes on import, so a module
 * that merely imports this one would demand `--allow-env` — which `logic-check.ts` deliberately
 * does not grant, because a network-free check that needs permissions to reach a pure parser has
 * defeated its own purpose. `edgar.ts` records the same trap for its User-Agent. These are
 * therefore FUNCTIONS, not consts, and calling one is what reads the environment.
 */

/** One origin, trailing slashes stripped so callers can always template `${origin()}/path`. */
function origin(envVar: string, fallback: string): string {
  const raw = Deno.env.get(envVar)
  return (raw && raw.trim() ? raw.trim() : fallback).replace(/\/+$/, '')
}

/** `www.sec.gov` — bulk files and the EDGAR archives (N-PORT `primary_doc.xml`). */
export const secWww = () => origin('SEC_WWW_BASE_URL', 'https://www.sec.gov')

/** `data.sec.gov` — submissions and the XBRL `companyfacts` API. */
export const secData = () => origin('SEC_DATA_BASE_URL', 'https://data.sec.gov')

/** `efts.sec.gov` — EDGAR full-text search, which is how a fund's filing is found. */
export const secFts = () => origin('SEC_FTS_BASE_URL', 'https://efts.sec.gov')

/** `api.openfigi.com` — ISIN -> ticker. POSTs, so the cache key must include the body. */
export const openFigi = () => origin('OPENFIGI_BASE_URL', 'https://api.openfigi.com')

/** `query2.finance.yahoo.com` — ISIN search and FX chart history. */
export const yahoo = () => origin('YAHOO_BASE_URL', 'https://query2.finance.yahoo.com')

/**
 * `query.wikidata.org` — SPARQL, ISIN -> the industries a crowd says a company is in.
 *
 * IT IS A POST, so the cache key must include the body — which it does, because `$body_key` is an
 * MD5 computed in Lua at SERVER level in `nginx.conf` and every location inherits it. `nginx`'s
 * own `$request_body` would be silently EMPTY for a large query (a 50-ISIN SPARQL body is a few
 * KB, well under the buffer, but the failure mode is silent and the MD5 costs nothing).
 *
 * This entry exists because it was MISSING and nothing could report that. `wikidata.ts` hardcoded
 * `https://query.wikidata.org/sparql`, so every run went straight out — and
 * `http-cache-covers-every-provider` passed, because it compares origins.ts against nginx.conf in
 * both directions and a provider that never entered origins.ts is in neither. The guard now also
 * fails on a hardcoded provider URL in the functions, which is the direction that was blind.
 */
export const wikidata = () => origin('WIKIDATA_BASE_URL', 'https://query.wikidata.org')

/**
 * DART (Korea). The cache in front of this is load-bearing rather than an optimisation: one filing
 * is 802 KB and takes 73.5 s from outside Korea, measured, against a 90 s worker. A filed document
 * is immutable, so the entry is good for ever — and with `proxy_ignore_client_abort on` a run that
 * gives up still leaves the next one an instant hit.
 *
 * AND THE FALLBACK BELOW CANNOT WORK FROM DENO — THIS IS THE ONE ORIGIN WHERE THE CACHE IS
 * REQUIRED FOR CORRECTNESS, NOT SPEED.
 *
 * Every other default here is the real origin precisely so http-cache stays removable without an
 * outage. DART breaks that invariant. Measured 2026-09-05: it serves TLS 1.2 ONLY — a forced
 * TLS 1.3 handshake is refused with `tlsv1 alert protocol version` — and offers only the
 * static-RSA suite `AES128-GCM-SHA256`, rejecting every ECDHE suite tried. Deno's TLS is rustls,
 * which implements forward-secret key exchange ONLY and has never supported static RSA, so a
 * direct `fetch` fails the handshake on every platform, not just locally. It surfaces as
 * `error sending request ... received fatal alert: HandshakeFailure`, which names nothing.
 *
 * The proxy hop is what makes Korea reachable at all: the function speaks PLAIN HTTP to nginx and
 * OpenResty's OpenSSL does the TLS. Verified from inside the running container — `wget
 * https://opendart.fss.or.kr/` answers 200 there while Deno cannot complete the handshake.
 *
 * So `http_cache_enabled: false` does not degrade Korea, it disables it. `fetchFailure()` in
 * dart.ts turns the opaque alert into that sentence rather than leaving it to be rediscovered.
 */
export const dart = () => origin('DART_BASE_URL', 'https://opendart.fss.or.kr')

/**
 * `www.nseindia.in` — India's corporate financial results API, and the session cookie it needs.
 * Unlike DART there is no TLS problem here, so the cache is an optimisation rather than a
 * correctness dependency and the default origin genuinely works.
 *
 * NSE MOVED IT FROM `www.nseindia.com`. Measured 2026-11-16: `www.nseindia.com/api/...` answers 301
 * to the same path on `www.nseindia.in`, whose API answers behind the same cookie handshake. The
 * archives host (`nseArchives`) still serves the `.com` links every stored filing is keyed by.
 */
export const nse = () => origin('NSE_BASE_URL', 'https://www.nseindia.in')

/**
 * `www.cninfo.com.cn` — China's CSRC-designated disclosure platform. Its filings are PDFs, so this
 * fetches filing LINKS rather than data; see `cn.ts`.
 */
export const cninfo = () => origin('CNINFO_BASE_URL', 'https://www.cninfo.com.cn')

/**
 * Where CNINFO's PDFs live — and deliberately NOT an `origin()`.
 *
 * This host is never fetched. It is used to build the absolute `report_url` we store, which a
 * reader's browser opens, so it must stay the real public host: routed through http-cache the
 * stored link would point at an address only the swarm can reach and every Chinese filing link
 * would be dead. It lives here rather than in `cn.ts` because a provider host spelled in a handler
 * is what `http-cache-covers-every-provider` fails a PR for, and it is right to — this is the
 * documented exception, not an oversight.
 */
export const CNINFO_STATIC = 'https://static.cninfo.com.cn'

/**
 * The same host, as a FETCH origin — which is a different job from the line above and needs both.
 *
 * `CNINFO_STATIC` builds the link we STORE, so it must stay public. This is what the segment parser
 * DOWNLOADS through, so it must go via http-cache: an annual report is an immutable document that
 * we will re-read on every parser-version bump, and it is 1-6 MB. The two coexist exactly as NSE's
 * do — `nse()` for the API, `nseArchives()` for the instances — with the stored absolute URL
 * rewritten onto this origin at fetch time.
 */
export const cninfoArchives = () =>
  origin('CNINFO_ARCHIVES_BASE_URL', 'https://static.cninfo.com.cn')

/** `nsearchives.nseindia.com` — where the `INDAS_*` XBRL instances themselves live. */
export const nseArchives = () => origin('NSE_ARCHIVES_BASE_URL', 'https://nsearchives.nseindia.com')

/**
 * `feeds.finance.yahoo.com` — Yahoo's per-company RSS headlines, the news lane's source since
 * Phase 6b. Fetched by muffin-ingest, never by this function: it is listed here because this file
 * is the registry `http-cache-covers-every-provider` reads, as DART's and NSE's are after their
 * handlers left.
 */
export const yahooRss = () => origin('YAHOO_RSS_BASE_URL', 'https://feeds.finance.yahoo.com')

/**
 * `www.alphavantage.co` — Alpha Vantage's earnings calendar, one request a day; muffin-ingest's
 * earnings lane since nasdaq's front refused it (2026-12-22). Listed for
 * `http-cache-covers-every-provider`, as EDINET is.
 */
export const alphaVantage = () => origin('ALPHA_VANTAGE_BASE_URL', 'https://www.alphavantage.co')

/**
 * `stats.bis.org` — BIS's statistics API: Japan's monthly CPI, which OECD stopped publishing in
 * 2021-06; muffin-ingest's macro lane. Listed for `http-cache-covers-every-provider`, as EDINET is.
 */
export const bis = () => origin('BIS_BASE_URL', 'https://stats.bis.org')

/**
 * `api.edinet-fsa.go.jp` — EDINET's API: one day's documents and a document's archive; muffin-ingest's
 * Japan segment lane. Listed for `http-cache-covers-every-provider`, as DART's is.
 */
export const edinet = () => origin('EDINET_BASE_URL', 'https://api.edinet-fsa.go.jp')

/** `disclosure2dl.edinet-fsa.go.jp` — EDINET's code list download; muffin-ingest's registry. */
export const edinetDownload = () =>
  origin('EDINET_DL_BASE_URL', 'https://disclosure2dl.edinet-fsa.go.jp')

/**
 * `filings.xbrl.org` — XBRL International's index of ESEF annual financial reports in xBRL-JSON;
 * muffin-ingest's Europe segment lane. Listed for `http-cache-covers-every-provider`, as EDINET is.
 */
export const xbrlOrg = () => origin('XBRL_ORG_BASE_URL', 'https://filings.xbrl.org')

/**
 * `doc.twse.com.tw` — MOPS's document service: each Taiwanese company's report list and its annual
 * reports; muffin-ingest's Taiwan segment lane. Listed for `http-cache-covers-every-provider`, as
 * EDINET is.
 */
export const mops = () => origin('MOPS_BASE_URL', 'https://doc.twse.com.tw')

/**
 * `www1.hkexnews.hk` — HKEXnews: the Hong Kong market's annual-report lists and the reports;
 * muffin-ingest's Hong Kong segment lane. Listed for `http-cache-covers-every-provider`, as EDINET
 * is.
 */
export const hkex = () => origin('HKEX_BASE_URL', 'https://www1.hkexnews.hk')

/**
 * `dados.cvm.gov.br` — CVM, Brazil's securities regulator: its open lists of companies and of yearly
 * statements; muffin-ingest's Brazil segment lane. Listed for `http-cache-covers-every-provider`, as
 * EDINET is.
 */
export const cvm = () => origin('CVM_BASE_URL', 'https://dados.cvm.gov.br')

/** `www.rad.cvm.gov.br` — CVM's filing system, which serves the statements those lists name. */
export const cvmDocs = () => origin('CVM_DOCS_BASE_URL', 'https://www.rad.cvm.gov.br')
