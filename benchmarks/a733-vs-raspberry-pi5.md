# Allwinner A733 vs Raspberry Pi 5

All results are from hardware tests using **Sysbench 1.0.20** with `--cpu-max-prime=20000`.

## CPU Benchmark Comparison

| Board | RAM | 1 Thread | 4 Threads | 8 Threads |
|---|---:|---:|---:|---:|
| **Raspberry Pi 5** | 8 GB | 🥇 1,031.99 | 🥇 2,941.41 | 2,749.43 |
| **Radxa Cubie A7A** | 8 GB | 853.63 | 2,426.85 | 🥇 3,850.75 |
| **Orange Pi 4 Pro** | 12 GB | 844.22 | 2,424.86 | 3,843.26 |
| **Radxa Cubie A7S** | 4 GB | 832.56 | 2,385.00 | 3,769.13 |
| **Banana Pi BPI-M8** | 4 GB | 843.83 | 2,360.95 | 3,646.60 |

*Events per second. Higher is better.*

## Key Takeaways

- **Consistent across all A733 boards:** Radxa Cubie A7A, Orange Pi 4 Pro, Radxa Cubie A7S, and Banana Pi BPI-M8 all perform within ~1–5% of each other across 1, 4, and 8 threads since they share the same Allwinner A733 (`sun60iw2`) SoC and kernel.
- **1 & 4 Threads:** Raspberry Pi 5 leads in single-core and 4-thread workloads thanks to its 4× Cortex-A76 cores.
- **8 Threads:** All four Allwinner A733 boards overtake the 4-core Raspberry Pi 5 at 8 threads (`3,646–3,851` vs `2,749` events/s) using all 8 cores (2× Cortex-A76 + 6× Cortex-A55).
