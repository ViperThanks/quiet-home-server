# The Quiet Home Server Handbook — Chapter 1
# File: companion-repo/01-tco-worksheet/power-and-tco-calculator.md

# Quiet Home Server — 3-Year Power & TCO Worksheet

Use this worksheet to audit your current recurring SaaS subscriptions
against the true 3-year Total Cost of Ownership (TCO) of a silent home
server. Fill in the bracketed values with your own bills and tariff.

## 1. The Continuous Power Formula

A home server runs 8,760 hours per year (24 hours x 365 days). Every
single watt of continuous wall draw equals 8.76 kWh per year:

    Annual Energy (kWh) = Wall_Watts x 8.76
    Annual Power Cost   = Wall_Watts x 8.76 x Tariff_Per_kWh
    3-Year Power Cost   = Wall_Watts x 26.28 x Tariff_Per_kWh

### Wall-Wattage Cost Lookup Table (3-Year Cumulative Electricity)

| Hardware Class | Idle | Annual kWh | 3-Yr @ USD 0.15 | 3-Yr @ USD 0.22 | 3-Yr @ USD 0.32 | 3-Yr @ USD 0.42 |
|---|---:|---:|---:|---:|---:|---:|
| Apple Silicon Mac mini (M2/M4) | 5 W | 43.8 kWh | 19.71 | 28.91 | 42.05 | 55.19 |
| Intel N100 / N150 Mini PC | 8 W | 70.1 kWh | 31.54 | 46.25 | 67.28 | 88.30 |
| AMD Ryzen 7/8 Mini PC + NVMe DAS | 12 W | 105.1 kWh | 47.30 | 69.38 | 100.92 | 132.45 |
| Repurposed Desktop Tower ("65W TDP") | 48 W | 420.5 kWh | 189.22 | 277.52 | 403.66 | 529.80 |
| Used 2U Enterprise Rack Server | 120 W | 1,051.2 kWh | 473.04 | 693.79 | 1,009.15 | 1,324.51 |

## 2. Side-by-Side 3-Year TCO Audit (Baseline: USD 0.22/kWh)

| Cost Category | Cloud SaaS Bundle | Used 120W Rack | 8W Quiet Node |
|---|---:|---:|---:|
| Hardware node (16-32GB RAM) | 0 | 280 | 220 |
| Storage (4TB NVMe / DAS) | 0 | 240 | 240 |
| Compact USB UPS (450-600VA) | 0 | 160 | 65 |
| Smart energy plug | 0 | 12 | 12 |
| 2TB cloud photos and drive (USD 9.99/mo) | 360 | 0 | 0 |
| Family password manager (USD 4.99/mo) | 180 | 0 | 0 |
| Media streaming tier (USD 19.99/mo) | 720 | 0 | 0 |
| Cloud AI chat tier (USD 20/mo x 2 seats) | 1,440 | 0 | 0 |
| 3-year electricity (USD 0.22/kWh) | 0 | 694 | 46 |
| Offsite encrypted backup (~300GB) | 0 | 65 | 65 |
| **3-year total out of pocket (USD)** | **2,700** | **1,451** | **648** |
| Acoustic footprint at 1 meter | 0 dBA | 48-62 dBA | under 18 dBA |

## 3. Fill-In Worksheet for Your Household

    1. Monthly SaaS subscriptions replaced:
       - Cloud photo / file storage:        USD [______] / mo
       - Family password manager:           USD [______] / mo
       - Cloud AI / productivity tiers:     USD [______] / mo
       - Media / document services:         USD [______] / mo
       Total monthly SaaS burn (M_saas):    USD [______] / mo

    2. Upfront quiet server capital:
       - Host node (Mini PC or Mac mini):   USD [______]
       - Bulk storage + local backup drive: USD [______]
       - Compact USB UPS + smart plug:      USD [______]
       Total upfront hardware (C_hw):       USD [______]

    3. Monthly quiet server operating cost:
       - Electricity: Watts x 0.73 x tariff:    USD [______] / mo
       - Offsite B2/S3 backup (USD 0.006/GB/mo): USD [______] / mo
       - Optional custom domain:                USD [______] / mo
       Total monthly server opex (M_srv):       USD [______] / mo

    4. Break-even month:
       Months_to_payback = C_hw / (M_saas - M_srv) = [______] months
