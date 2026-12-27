# Non-secret deployment constants (auto-loaded). Secret + user-specific values come from
# GitHub secrets/variables via the deploy workflow (TF_VAR_*), or terraform.tfvars locally.
availability_domain = 0
operating_system    = "Canonical Ubuntu"
name_prefix         = "muffin"
shape               = "VM.Standard.A1.Flex"
node_count          = 1
ocpus               = 4
memory_in_gbs       = 24
public_tcp_ports    = [80, 443]
public_udp_ports    = []

cloudflare_create_service_token = true

# Block storage: 95 GB boot + 105 GB data = 200 GB, the whole Always Free allowance.
#
# The allowance is REGIONAL and covers boot and block volumes together: OCI's own limit
# `total-free-storage-gb-regional` is 200, and before this change it read 195 used, 5 available
# (measured 2026-11-01). Anything past 200 is billed at about $0.0425 per GB-month for Balanced, and
# a volume can never shrink, so the next grow is a decision about money, not a default.
#
# Boot volume: the OS and containerd's image store, which Docker's data-root does NOT move. Grown
# from the image default of 46.6 GB on 2026-09-25, when `/` reached 89%. Grown IN PLACE; see the
# variable in variables.tf.
boot_volume_size_in_gbs = 95

# Persistent data volume (Docker data-root). See terraform/storage.tf. Grown 100 -> 105 on
# 2026-11-01 with the last free 5 GB, when /mnt/data reached 76% during the SEC filer backfill.
# Grown 105 -> 135 on 2026-11-21 (the user's decision, PAID: 30 GB past the free 200, about $1.30 a
# month), at 88%: http-cache 32 GB of its 40 GB cap, the database 33 GB, raw 15 GB, with China's
# segment drain holding its PDFs at the 5 GB cap. Grown IN PLACE; the filesystem follows in
# ansible/roles/block_storage.
# Grown 135 -> 185 on 2026-11-27 for Phase 6c (decision 3, the user's: EDINET archives and ESEF
# reports kept whole, China's PDFs no longer pruned; PAID, about $2.10 a month more), at 73%: the
# database 36 GB, http-cache 35 GB of its 40 GB cap, raw 21 GB. Sized for EDINET's ten years
# (~30 GB), ESEF (~2 GB) and China's kept reports, leaving ~25% free.
# Grown 185 -> 235 on 2026-11-29 (the user's decision; PAID, about $2.10 a month more), at 71%:
# raw 48 GB (CNINFO 18, EDINET 15, SEC 5.4), the database 37 GB, http-cache 35 GB of its 40 GB cap.
# China's no-row re-read (pass 12, ~31 GB of PDF fetches, kept since retention stopped) would pass
# the 80% disk alert by about 2 GB.
# Grown 235 -> 300 on 2026-12-12 (the user's decision; PAID, about $2.76 a month more), at 65%: raw
# CNINFO 28 GB, SEC 10 GB. China's history is fetched again (the user, 2026-12-12: ~24,000 PDFs pruned
# before the keep decision, ~40 GB at 1.65 MB each) while SEC's history passes add ~20-25 GB more;
# at 235 GB that is ~88%, over the 80% alert, and ~69% at 300 GB.
# Grown 300 -> 340 on 2026-12-19 (the user's decision; PAID, about $1.70 a month more), at 73%: raw
# CNINFO 80 GB, EDINET 18 GB. Taiwan's MOPS drain fetches FY2013 onward for 529 companies, ~24.7 GB
# (measured on 30 random companies, 46.6 MB each), of which ~10 GB are scanned reports kept whole for
# a future OCR reader. At 300 GB that passes the 80% alert; at 340 it ends near 68%.
# Grown 340 -> 380 on 2026-12-24 (the user's decision; PAID, about $1.70 a month more): Hong Kong's
# annual reports since 2007, ~6,093 PDFs at 6.4 MB on average, ~39 GB kept whole.
# Grown 380 -> 480 on 2026-12-27 (the user's decision; PAID, about $4.25 a month more): at 74%, with
# 40 GB of China's annual reports of 2007-2020 and 18 GB of Brazil's still to come in January.
data_volume_size_in_gbs = 480
data_volume_vpus_per_gb = 10
