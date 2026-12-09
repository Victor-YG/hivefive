# HiveFive — Architecture & Design

Status: **DRAFT — under discussion.** The architecture below is a proposal. Each decision has
an ID (`D-xxx`) and a status: `Proposed`, `Accepted`, or `Rejected/Superseded`.

---

## 1. Top-level architecture (proposed)

```
                 ┌──────────────── Cluster 0 ────────────────┐   ┌──────────────── Cluster 1 ────────────────┐
                 │  ┌────────────┐            ┌────────────┐ │   │  ┌────────────┐            ┌────────────┐ │
                 │  │  Core 0    │            │  Core 1    │ │   │  │  Core 2    │            │  Core 3    │ │
                 │  │ RV32IMA    │            │ RV32IMA    │ │   │  │ RV32IMA    │            │ RV32IMA    │ │
                 │  │ ITCM DTCM  │            │ ITCM DTCM  │ │   │  │ ITCM DTCM  │            │ ITCM DTCM  │ │
                 │  │ I$   D$    │            │ I$   D$    │ │   │  │ I$   D$    │            │ I$   D$    │ │
                 │  └─────┬──────┘            └─────┬──────┘ │   │  └─────┬──────┘            └─────┬──────┘ │
                 │        └──────┬─ cluster xbar ───┘        │   │        └──────┬─ cluster xbar ───┘        │
                 │               │                           │   │               │                           │
                 │        ┌──────┴───────┐                   │   │        ┌──────┴───────┐                   │
                 │        │ Cluster SRAM │ (shared, uncached)│   │        │ Cluster SRAM │                   │
                 │        └──────────────┘                   │   │        └──────────────┘                   │
                 └───────────────┬───────────────────────────┘   └───────────────┬───────────────────────────┘
                                 │                                               │
                 ════════════════╧═══════════ System interconnect ═══════════════╧═══════════════
                         │                │                 │                    │
                   ┌─────┴─────┐   ┌──────┴──────┐   ┌──────┴───────┐    ┌───────┴────────┐
                   │ Boot ROM  │   │ Peripherals │   │ Mailbox /    │    │ DDR controller │
                   │           │   │ UART, GPIO, │   │ HW mutex /   │    │ (Xilinx MIG)   │
                   │           │   │ CLINT timer │   │ doorbell IRQ │    │ via D$ coherent│
                   └───────────┘   └─────────────┘   └──────────────┘    └────────────────┘
```

Three tiers of memory, from fast/private to slow/global:

| Tier | Memory            | Who can access                     | Latency (target) | Cached? | Coherence            |
|------|-------------------|------------------------------------|------------------|---------|----------------------|
| L0   | Core ITCM/DTCM    | own core (fast), others (slow path) | 1 cycle          | No      | Not needed           |
| L1   | Cluster SRAM      | cores in cluster (fast), others (slow) | ~2 cycles     | No      | Not needed           |
| L2   | DDR               | all cores                           | ~20–60 cycles    | Yes     | Software first, HW later |

**The key point:** a core can use *all three tiers at once*. Which one an access goes to is
decided purely by **address**. A fixed table of **Physical Memory Attributes (PMA)** says, for
each address range, whether it is cacheable, whether atomics are allowed, and so on. TCM and
cluster SRAM are *uncacheable*: they are already about as fast as a cache, and because they
are never cached, **they cannot cause coherence problems**. Only the DDR range is cached, so
coherence only matters for DDR.

## 2. Memory map (proposed, D-004)

| Base          | Size     | Region                                   | Attributes          |
|---------------|----------|------------------------------------------|---------------------|
| `0x0000_0000` | 4 KB     | Boot ROM                                 | RX, uncached        |
| `0x0200_0000` | 64 KB    | CLINT (mtime, mtimecmp, msip per hart)   | RW, device          |
| `0x1000_0000` | 32 KB    | *Local* TCM alias (each core sees its own) | RWX, uncached     |
| `0x1100_0000` | 4×32 KB  | Global view of each core's TCM (`+hart*0x10_0000`) | RWX, uncached |
| `0x2000_0000` | 64 KB    | Cluster 0 SRAM                           | RWX, uncached, atomics |
| `0x2010_0000` | 64 KB    | Cluster 1 SRAM                           | RWX, uncached, atomics |
| `0x4000_0000` | …        | Peripherals: UART, GPIO, mailbox, HW mutex | RW, device        |
| `0x8000_0000` | 256 MB   | DDR                                      | RWX, cached, atomics |

The *local alias* means the same binary can run on any core and find its own TCM at the same
address. The *global view* lets the boot loader (or another core, or a later DMA engine) fill a
core's TCM.

Phase II relevance: the compiler sees a cost model that is simple and predictable. For
example: "node A on core 0 and node B on core 1 share topic T → put T in cluster-0 SRAM;
if B is on core 2, put T in DDR or copy it across clusters."

## 3. Decisions

### D-001 ISA: RV32IMA + Zicsr, machine mode only — *Accepted (2026-12-06)*
- **RV32I** is the base integer ISA. **M** adds multiply/divide; C code without it is painfully slow.
  **A** adds atomics (LR/SC, AMOs), which multi-core locks and RTOS ports need.
  **Zicsr** gives access to the control/status registers used for interrupts and traps.
- M-mode only: no MMU, no virtual memory, no S/U modes. That is enough for bare metal and
  FreeRTOS, and keeps the core small.
- Later options: **C** (compressed instructions; smaller code but a harder fetch unit),
  **Zicbom** (cache-management instructions for software coherence),
  **Zifencei** (`fence.i`, needed once a boot loader copies code into ITCM),
  **Zicntr** (`rdcycle`/`rdinstret` for benchmarking).
- Background: notes.md §1.
- Future: per-core ISA may differ (heterogeneous SoC, see D-003).

### D-002 Core microarchitecture: own core, multi-cycle first, then 5-stage pipeline — *Proposed*
- Step 1: a simple **multi-cycle** core (each instruction takes several clock cycles, no
  overlap). This is easy to understand and debug.
- Step 2: a classic **5-stage pipeline** (IF/ID/EX/MEM/WB) with forwarding and hazard
  detection. This is the main microarchitecture lesson.
- Each core is identical; `mhartid` (hardware thread id) tells software which core it runs on.

### D-003 Memory hierarchy: TCM + cluster SRAM + cached DDR — *Accepted (2026-12-06)*
See section 1. 2 clusters × 2 cores. Answer to the founding question: *yes*, TCMs, shared
cluster SRAM and coherent cached DDR can coexist; the address decides which path is used.
- Start **symmetric** (4 identical cores). **Future option:** make it heterogeneous, e.g.
  one core per cluster with `F`, or one SoC-wide core with `V`. That gives the Phase II
  compiler capability constraints to optimize against.
- Background: notes.md §2.

### D-004 Memory map — *Proposed*
See section 2.

### D-005 Cache coherence strategy: staged — *Proposed*
1. **Stage A — no caches on DDR** (uncached accesses: slow but always correct). Gets the system working.
2. **Stage B — caches + software coherence.** The producer flushes (writes back) its cache
   lines and the consumer invalidates its lines, using cache-management instructions. Many
   real embedded SoCs work this way (e.g. Cortex-M7 with DMA).
3. **Stage C — hardware coherence.** Start with **write-through D-caches + snoop-invalidate**
   (every write goes on the shared bus, and the other caches drop their copy). It is the
   simplest correct coherent design. Possibly upgrade to **MSI/MESI write-back snooping**
   as an advanced milestone.
- Directory-based coherence is overkill for 4 cores and is out of scope.

### D-006 Inter-core communication hardware — *Proposed*
- **Mailbox / doorbell:** core X writes a register, and core Y gets an interrupt. This is how a
  publisher wakes its subscribers.
- **Hardware mutex/semaphore bank:** a read returns "got it" or "busy". Simpler than atomics
  and useful before the A extension works.
- **CLINT:** standard RISC-V timer + software interrupts per hart (FreeRTOS needs this).
- Later: a **DMA engine** to copy topic data between clusters or to/from DDR without CPU work.

### D-007 On-chip bus protocol — *Proposed*
- Inside the SoC: a simple **valid/ready request/response bus** (in the style of OBI, used
  by Ibex/PULP). It is easy to learn and easy to check.
- At the DDR boundary: bridge to **AXI4**, because Xilinx MIG speaks AXI4.
- AXI4 everywhere is possible but has a lot of protocol overhead for a beginner. Revisit later.

### D-008 Languages & tools — *Accepted (2026-12-06)*
- RTL: **SystemVerilog** (synthesizable subset).
- Simulation: **Verilator** (fast, also a strict linter) + C++ or SV testbenches; optionally
  **cocotb** (Python testbenches). Waveforms: **GTKWave** or **Surfer**.
- Software: **riscv-none-elf-gcc** (xPack build) or riscv64-unknown-elf-gcc with `-march=rv32ima_zicsr`.
- Verification: **riscv-tests** (official ISA tests); possibly **Spike** as a reference model.
- FPGA: **AMD Vivado ML Standard** (free; covers Artix-7).
- Host: Windows + **WSL2 (Ubuntu)** for the open-source flow.
- Machines and OS setup: see project.md "System setup".
- Testbench split: see D-011.

### D-009 Target FPGA board — *Proposed*
Candidates (prices approximate, check before buying):

| Board                | FPGA           | LUTs | BRAM     | DDR          | Approx. price |
|----------------------|----------------|------|----------|--------------|---------------|
| Digilent Arty A7-100T | XC7A100T      | 63k  | ~600 KB  | 256 MB DDR3L | ~USD 300      |
| Digilent Nexys A7-100T | XC7A100T     | 63k  | ~600 KB  | 128 MB DDR2  | ~USD 350      |
| Digilent Nexys Video | XC7A200T       | 134k | ~1.6 MB  | 512 MB DDR3  | ~USD 550      |

- Suggestion: **Arty A7-100T**. It is cheap, supported by free Vivado, has plenty of room for
  4 small cores, and many community examples use it. Pick the **Nexys Video** if you want more
  BRAM for bigger TCMs and cluster SRAMs.
- Rough BRAM budget for the Arty: 4×32 KB TCM + 4×8 KB caches + 2×64 KB cluster SRAM +
  4 KB ROM ≈ 290 KB of ~600 KB. It fits.
- Avoid Zynq boards (e.g. PYNQ, KV260) for this project: they contain hard ARM cores, which is
  a distraction, and their DDR belongs to the ARM side.
- **No board is needed until milestone M3**; all early work is simulation.

### D-010 Multi-core software model: AMP — *Accepted (2026-12-06)*
- One scheduler instance per core (bare metal → FreeRTOS per core → possibly a
  compiler-generated static schedule in Phase II). Cores talk through topics in shared memory
  plus doorbell interrupts.
- Why not SMP:
  - task migration defeats TCM/cluster locality;
  - the per-core TCM alias makes migration impossible anyway;
  - SMP needs coherent shared kernel data and global locks;
  - AMP also suits heterogeneous cores.
- Background: notes.md §3.1.

### D-011 Verification: SV for unit tests, cocotb for system tests — *Accepted (2026-12-06)*
- **SystemVerilog** self-checking testbenches for small blocks (regfile, ALU, FIFO, bus
  adapters), plus **SVA assertions** inside RTL.
- **cocotb (Python)** for core/SoC-level tests: run programs, compare against a reference model.
- Don't write the same test twice. Everything runs under Verilator via one `make test`.
- Background: notes.md §4.1.

### D-012 Repository layout — *Accepted (2026-12-06)*
```
rtl/          synthesizable SystemVerilog
tb/sv/        SystemVerilog unit testbenches
tb/cocotb/    Python (cocotb) system-level tests
sw/           bare-metal software: crt0, linker scripts, tests, later RTOS
fpga/         board constraints (.xdc), Vivado project scripts
scripts/      helper scripts (build, run, convert)
```
LF line endings enforced by `.gitattributes`.

### D-013 Built-in instrumentation for an energy model — *Accepted (2026-12-06)*
- The research claim (project.md) is about efficiency, and an FPGA can't measure ASIC power. So
  the SoC needs **hardware event counters** that software can read:
  - cycles, instructions retired, and idle/sleep cycles (`wfi`), per core;
  - accesses per memory tier, per core: own TCM, cluster SRAM, remote cluster SRAM, DDR, cache hits/misses;
  - mailbox messages sent.
- Counters feed an offline energy model (pJ per event, notes.md §7.1, §7.6).
- Cheap to add from M5 onward; design the bus so counters can see every access.

## 4. Open questions
- ~~Q-001: Cluster topology.~~ Resolved: 2×2 (D-003).
- Q-002: TCM sizes vs. BRAM budget (depends on board).
- Q-003: Will Phase II need a DMA engine in Phase I, or can it wait?
- ~~Q-004: RTOS choice.~~ Moved to D-010 (proposed: AMP).
- Q-005: Which heterogeneous variant (if any) to try after the symmetric SoC works?
