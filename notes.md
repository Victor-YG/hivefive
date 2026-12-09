# HiveFive — Notes

Teaching notes covering the key knowledge from this project, arranged like a textbook: from
general concepts to HiveFive specifics. Design *decisions* live in `design.md` (`D-xxx`); these
notes explain the background behind them and link to them.

## Contents
1. [Computer Architecture Fundamentals](#1-computer-architecture-fundamentals)
   - 1.1 ISA vs. microarchitecture
   - 1.2 The RISC-V ISA: naming, base ISAs and extensions
   - 1.3 CSRs and privilege modes (Zicsr)
   - 1.4 Choosing an ISA for HiveFive
   - 1.5 Reading machine code: registers, ABI names, instruction encoding
2. [Memory Systems](#2-memory-systems)
   - 2.1 The memory hierarchy: TCM, on-chip SRAM, DDR, caches
   - 2.2 Physical Memory Attributes (PMA): the address decides
   - 2.3 Cache coherence
3. [Multi-core Software Organization](#3-multi-core-software-organization)
   - 3.1 SMP vs. AMP
   - 3.2 Static placement: why compile-time mapping can beat a runtime scheduler
4. [Verification](#4-verification)
   - 4.1 Testbenches: SystemVerilog vs. cocotb (Python)
5. [Digital Logic & HDL](#5-digital-logic--hdl) *(to come)*
6. [FPGA & Tools](#6-fpga--tools)
   - 6.1 The tool flow: what each tool does
7. [Energy & the Many-Core Vision](#7-energy--the-many-core-vision)
   - 7.1 Where the energy goes: compute vs. data movement
   - 7.2 Why many small cores can beat one big core
   - 7.3 Dark silicon and power gating
   - 7.4 Prior art: chips and compilers close to the HiveFive vision
   - 7.5 Risks and open problems
   - 7.6 What an FPGA can and cannot tell us about power

---

## 1. Computer Architecture Fundamentals

### 1.1 ISA vs. microarchitecture
The **Instruction Set Architecture (ISA)** is the *contract between hardware and software*. It
defines:
- the **instructions** and their binary encoding (`add x3, x1, x2` → one 32-bit word),
- the **architectural state**: general registers, `pc`, control/status registers,
- the **memory model**: byte addressing, endianness, alignment, ordering between cores,
- the **privilege model**: modes, traps, interrupts.

The **microarchitecture** is *how* one particular core implements that contract:
single-cycle, multi-cycle, pipelined, out-of-order, with or without caches.

> Software analogy: the ISA is a **header file/API**; a core is **one implementation** of it.
> The compiler only sees the ISA (`-march=...`). Any core that implements the same ISA runs the
> same binary. HiveFive's multi-cycle core (M2) and pipelined core (M4) will run identical
> binaries: only speed changes.

### 1.2 The RISC-V ISA: naming, base ISAs and extensions
RISC-V is modular: a small **base** plus optional **extensions**. An ISA string reads like
`RV32IMA_Zicsr`.

**Width (XLEN):** `RV32` / `RV64` / `RV128` is the register and address width. RV32 has
32-bit registers and a 4 GB address space.

**Base ISA** (exactly one):
- `I`: 32 integer registers (`x0` is hard-wired to 0), about 40 instructions: ALU ops,
  load/store, branches, jumps. Enough to compile any C program.
- `E`: the same with only 16 registers, for very small cores.

**Single-letter extensions:**

| Letter | Adds |
|--------|------|
| `M` | Integer multiply/divide: `mul`, `mulh`, `div`, `rem`, … |
| `A` | Atomics: `lr.w`/`sc.w` (load-reserved / store-conditional) and AMOs (`amoswap.w`, `amoadd.w`, …) |
| `F` / `D` / `Q` | Single / double / quad floating point |
| `C` | 16-bit compressed encodings of common instructions (about 25–30% smaller code) |
| `B`, `V` | Bit manipulation, vector |
| `G` | Shorthand for `IMAFD_Zicsr_Zifencei` ("general purpose") |

**Multi-letter extensions:**
- `Z…` are **standard** extensions with longer names (section 1.3).
- `X…` are **vendor/custom** extensions. HiveFive could add some later (e.g. for pub/sub).

**Typical combinations:**
- `RV32IMC`: microcontroller.
- `RV32IMAC`: microcontroller with atomics.
- `RV64GC` / the **RVA23 profile**: Linux-class application processor (also needs an MMU and S/U modes).

**Spec versions.** There are two specifications:
- the **Unprivileged spec**: instructions,
- the **Privileged spec**: modes, CSRs, traps, virtual memory.

Each extension is ratified (frozen) separately and never changes afterwards, so old binaries
keep working.

**Compiler flags:** `-march=rv32ima_zicsr -mabi=ilp32`. The ABI `ilp32` means `int`, `long`
and pointers are 32-bit, and no floating-point registers are used for passing arguments.

### 1.3 CSRs and privilege modes (Zicsr)
**Z-extension naming:** `Z` + the closest single-letter category + a name. So **Zicsr** =
Z + `i` (extends the base Integer ISA) + `csr`.

**Control and Status Registers (CSRs)** are a separate address space of up to 4096
special registers next to the 32 general ones. They configure and report on the core itself:

| CSR | Purpose |
|-----|---------|
| `mhartid` | "Which core am I?" (hart = hardware thread) |
| `mstatus` | Global interrupt enable (`MIE` bit) and other status |
| `mtvec` | Trap/interrupt handler address (≈ vector table base) |
| `mepc` | PC to return to after a trap (`mret` jumps there) |
| `mcause` | Why the trap happened (which interrupt or exception) |
| `mie` / `mip` | Per-source interrupt enable / pending bits (timer, software, external) |
| `mcycle`, `minstret` | Cycle and retired-instruction counters |

**Zicsr** provides the 6 instructions that atomically read-and-modify a CSR: `csrrw`, `csrrs`,
`csrrc` and their immediate forms (`csrr`, `csrw`, `csrs`, … are pseudo-instructions built from
them). It is the equivalent of Cortex-M's `MRS`/`MSR`. Without Zicsr there are no interrupts,
no traps and no `mhartid`, which means no RTOS and no multi-core startup code.

**Why it is listed separately:** CSR instructions were originally part of base `I`. In 2019
they were split into their own extension so tiny cores could leave them out. GCC 12+ follows
this, so `_zicsr` must appear in `-march`, or `csrr` won't assemble.

**Privilege modes:** M (Machine, everything allowed), S (Supervisor, OS kernel with virtual
memory), U (User, applications). A core may implement only M-mode. That is the Cortex-M-like
"everything is privileged" setup used for bare metal and FreeRTOS.

**Related small extensions:**
- **Zifencei** (`fence.i`): makes instruction fetch see code that was just written as *data*.
  We need it when a boot loader copies code into ITCM and then jumps to it.
- **Zicntr**: `rdcycle`, `rdtime`, `rdinstret` counters.
- **Zicbom**: cache-block flush/invalidate instructions. Used for software coherence (§2.3).

### 1.4 Choosing an ISA for HiveFive → `D-001`
HiveFive uses **RV32IMA + Zicsr, M-mode only**:
- **RV32:** 4 GB of address space is plenty (the board has 256 MB of DDR). 32-bit datapaths
  are half the FPGA area of 64-bit ones.
- **M:** without it, GCC turns `a*b` into a call to `__mulsi3`, a shift-and-add loop of about
  30–100 cycles, and `/`, `%` into calls to `__udivsi3`. In hardware, a multiply uses the FPGA's
  DSP blocks (1–3 cycles) and divide is an iterative unit (about 32 cycles).
- **A:** required for multi-core. A lock needs an *indivisible* read-modify-write. Two cores
  doing plain `lw`/`sw` on a lock variable can both take it. C11 `<stdatomic.h>`,
  GCC `__atomic_*` builtins and RTOS spinlocks compile to A instructions.
- **Left out:**
  - **F/D:** control code rarely needs hardware float; GCC falls back to soft-float.
  - **C:** saves only code size, and mixing 16- and 32-bit instructions complicates instruction fetch.
  - **S/U modes and MMU:** only needed for Linux-class process isolation.

The 2×2 cluster plan may later become **heterogeneous**, e.g. one core per cluster with `F`, or
one core in the SoC with `V`. The ISA string then differs per core, and the Phase II compiler
must place float/vector nodes on capable cores.

### 1.5 Reading machine code: registers, ABI names, instruction encoding
Example: `riscv-none-elf-objdump -d` on `int mul(int a, int b) { return a * b; }`:
```
00010094 <mul>:
   10094:   02b50533    mul   a0,a0,a1
   10098:   00008067    ret
```
Columns: address · raw 32-bit instruction word · disassembly.

**ABI register names.** The hardware only knows `x0`–`x31`. The **calling convention**
(ABI) gives them roles, and the disassembler prints those names:

| Register | ABI name | Role | Saved by |
|----------|----------|------|----------|
| `x0` | `zero` | Always 0 (writes are ignored) | — |
| `x1` | `ra` | Return address | caller |
| `x2` | `sp` | Stack pointer | callee |
| `x3`, `x4` | `gp`, `tp` | Global pointer, thread pointer | — |
| `x5`–`x7`, `x28`–`x31` | `t0`–`t6` | Temporaries | caller |
| `x8`, `x9`, `x18`–`x27` | `s0`–`s11` (`s0` = `fp`) | Saved registers | callee |
| `x10`–`x17` | `a0`–`a7` | Arguments; `a0`/`a1` also return values | caller |

So `mul a0,a0,a1` means: argument `a` (in `a0`) × argument `b` (in `a1`), result into `a0`
(the return value). It is the same idea as `r0`–`r3` on ARM.

**Pseudo-instructions.** `ret` is not a real instruction. It is shorthand for
`jalr x0, 0(ra)`: jump to the address in `ra`, and throw away the link (`rd = x0`). Others:
`li`, `mv`, `nop`, `j`, `call`, `csrr`.

**Instruction formats.** Every RV32 instruction is 32 bits. The low 7 bits (**opcode**) select
the format, and the register fields are always in the *same bit positions*. This makes the
decoder simple: it can read the registers before it knows what the instruction is.

```
 31        25 24   20 19   15 14  12 11    7 6       0
┌────────────┬───────┬───────┬──────┬───────┬─────────┐
│   funct7   │  rs2  │  rs1  │funct3│  rd   │ opcode  │  R-type (register-register)
├────────────┴───────┼───────┼──────┼───────┼─────────┤
│     imm[11:0]      │  rs1  │funct3│  rd   │ opcode  │  I-type (immediate, loads, jalr)
└────────────────────┴───────┴──────┴───────┴─────────┘
 (also S, B, U, J types: they place immediate bits differently. Covered in M2.)
```

Decoding the two words above:

| Word | funct7 / imm | rs2 | rs1 | funct3 | rd | opcode | Meaning |
|------|--------------|-----|-----|--------|----|--------|---------|
| `0x02b50533` | `0000001` | 01011 = x11 (`a1`) | 01010 = x10 (`a0`) | `000` | 01010 = x10 (`a0`) | `0110011` (OP) | OP with funct7 = 1 → M extension; funct3 = 0 → `mul` |
| `0x00008067` | imm = 0 | — | 00001 = x1 (`ra`) | `000` | 00000 = x0 | `1100111` (JALR) | `jalr x0, 0(ra)` = `ret` |

Note how `mul` shares the opcode of `add`/`sub` (OP). Only `funct7 = 0000001` marks it as
an M-extension instruction. A core without M must raise an *illegal instruction* exception
when it sees this.

---

## 2. Memory Systems

### 2.1 The memory hierarchy: TCM, on-chip SRAM, DDR, caches → `D-003`
Memories trade **size** against **speed**:

| Memory | Where | Typical size | Latency | Notes |
|--------|-------|--------------|---------|-------|
| Registers | inside core | 32 words | 0 cycles | |
| **TCM** (Tightly Coupled Memory) | next to one core | 8–64 KB | 1 cycle | On-chip SRAM wired directly to one core; fixed, predictable timing |
| **Shared on-chip SRAM** | shared by a group of cores | 64 KB – few MB | 2–5 cycles | Reached through an interconnect; contention possible |
| **DDR** (external DRAM) | off-chip | 100s of MB | 20–100+ cycles | Large and slow; needs a complex controller |
| **Cache** | next to core | 4–64 KB | 1 cycle on hit | Automatic, *temporary* copy of DDR data; timing depends on hit/miss |

**TCM vs. cache:**
- A **TCM** is *explicit*: software or the linker decides what lives there, so latency is
  always the same. This is good for real-time code and for a compiler that plans data placement.
- A **cache** is *implicit*: hardware decides what is kept. Easy to use, but timing varies,
  and copies can go stale (§2.3).

On an FPGA, TCMs, caches and shared SRAM are all built from **Block RAM (BRAM)**. A 100T Artix-7
has about 600 KB of it, and that is the budget they share.

HiveFive has three tiers:
- **per-core ITCM/DTCM** (instruction and data TCM),
- **per-cluster shared SRAM** (2 clusters × 2 cores),
- **cached DDR**.

Accessing another cluster's memory is possible but slower. This is **NUMA** (Non-Uniform Memory
Access), and it gives the Phase II compiler a real locality problem to solve.

### 2.2 Physical Memory Attributes (PMA): the address decides → `D-004`
A core can use all tiers at once. Each load/store is routed by its **address**. A fixed table of
**Physical Memory Attributes** says, per address range, whether the region is:
- cacheable,
- usable with atomics,
- executable,
- a device (side effects, so no speculation and no merging of accesses).

It is similar to the memory attributes of a Cortex-M7 MPU region, but fixed in hardware.
In HiveFive, TCM and cluster SRAM are *uncacheable* and DDR is *cacheable*.

### 2.3 Cache coherence → `D-005`
**The problem.** When two cores cache the same DDR address, each holds a private copy. If core 0
writes its copy, core 1 can keep reading its old value. Caches are **coherent** if every core
eventually sees the latest write to each address.

**Key insight for HiveFive:** memory that is never cached has only one copy, so it *cannot*
become incoherent. Because TCM and cluster SRAM are uncached, **only DDR needs coherence.**

**Approaches, from simple to complex:**
1. **No caching** of shared data: always correct, slow.
2. **Software coherence:** the writer *flushes* (writes back) its dirty lines, the reader
   *invalidates* its stale lines (e.g. with Zicbom). This is the same discipline as DMA buffers
   on a Cortex-M7. It is cheap in hardware, but forgetting one flush gives bugs that are very hard to find.
3. **Snooping (hardware):** every cache watches ("snoops") a shared bus.
   - The simplest form: write-through caches, where a write seen on the bus **invalidates**
     other copies.
   - Better: **MSI/MESI** protocols. Each cache line has a state: Modified, (Exclusive), Shared,
     Invalid. This allows write-back caching.
4. **Directory-based:** a central table tracks who holds each line. It scales to many cores,
   but is overkill for 4.

HiveFive goes through stages 1 → 2 → 3, so each step is a working system and the *need* for
the next step becomes clear.

**Pub/sub angle:** a topic buffer in cluster SRAM avoids coherence entirely. A topic in DDR
relies on coherence (hardware or software). The Phase II compiler picks which one to use.

---

## 3. Multi-core Software Organization

### 3.1 SMP vs. AMP → `D-010`
There are two ways to run an OS on several cores.

**SMP (Symmetric Multi-Processing):** *one* OS instance, *one* shared scheduler, any task can
run on any core.
- Kernel data (ready lists, task control blocks) is shared, so it needs **coherent shared
  memory**, **spinlocks** (atomics), and **inter-core interrupts** to ask another core to reschedule.
- Pros:
  - automatic load balancing,
  - familiar "it's just threads" programming model,
  - standard (Linux, FreeRTOS SMP, Zephyr SMP).
- Cons:
  - tasks *migrate*, and their data doesn't follow them, so locality is lost;
  - lock contention in the kernel;
  - timing is harder to predict.

**AMP (Asymmetric Multi-Processing):** *one OS instance (or scheduler) per core*. The
instances are independent and talk through explicit messages in shared memory, plus doorbell
interrupts.
- Pros:
  - each core is simple, like a single-core MCU;
  - code and data stay in that core's TCM and cluster;
  - no global kernel locks;
  - predictable timing;
  - cores can even run different software.
- Cons:
  - no automatic load balancing: someone must decide *statically* what runs where;
  - communication must be designed explicitly.
- Used in: phone modem/DSP subsystems, automotive multicore (AUTOSAR), TI/NXP heterogeneous
  SoCs with OpenAMP.

**Why AMP fits HiveFive:**
- The Phase II compiler *is* the "someone who decides statically". It assigns nodes to cores,
  and topics *are* the explicit messages.
- The **local TCM alias** (`0x1000_0000` means "my own TCM" on every core) makes migration
  impossible anyway. A task that moved to another core would find a *different* TCM behind the same
  pointers. SMP would force all task data into shared memory and give up the benefit of TCMs.
- A heterogeneous SoC (§1.4) is naturally AMP: a float node can only run on a float core.

**Path:** bare-metal per core → one FreeRTOS instance per core (AMP) → in Phase II possibly a
compiler-generated scheduler (e.g. a static, time-triggered schedule per core).

### 3.2 Static placement: why compile-time mapping can beat a runtime scheduler
A runtime scheduler (an OS) knows nothing about the program in advance. It pays on every
decision:
- context switches,
- ready-queue locking,
- cache misses after a task migrates,
- copying messages through kernel buffers.

If the program is a **fixed graph** (nodes plus topics whose producers and consumers are known
before it runs), a compiler can make those decisions *once*, offline:
- **Placement:** which node runs on which core. Put heavy communicators close together; put
  float nodes on float cores.
- **Buffer allocation:** each topic goes into the nearest memory that all its users can reach
  (TCM → cluster SRAM → DDR).
- **Scheduling:** for **Synchronous Dataflow (SDF)** graphs, where every node produces and
  consumes a fixed number of messages per run, a static, repeating schedule can be computed
  that needs no runtime scheduler at all (Lee & Messerschmitt, 1987).

The cost is flexibility. Data-dependent or bursty behavior breaks the static assumptions, so
real systems usually combine a static plan with a small runtime fallback.

---

## 4. Verification

### 4.1 Testbenches: SystemVerilog vs. cocotb (Python) → `D-011`
A **testbench** is code that drives inputs into a design (the **DUT**, design under test) and
checks its outputs. It is never synthesized, so it may use any language features.

| | SystemVerilog testbench | cocotb (Python) |
|---|---|---|
| How | SV module instantiates the DUT, drives signals with `initial` blocks, checks with `assert` | Python coroutines drive/read DUT signals through the simulator |
| Strengths | Same language as the RTL; precise cycle-level control; **SVA assertions** can live inside RTL | Python ecosystem: reference models, ELF parsing, random data, `pytest` |
| Weaknesses | Writing reference models and file handling is clumsy | Slower; one more layer between you and the hardware |
| Best for | Small unit tests (register file, ALU, FIFO), protocol checks | Integration/system tests (whole core running programs, compare against a reference model) |

Both run on **Verilator**, the same simulator.

**HiveFive rule: split by level, don't duplicate.**
- **Unit level → SystemVerilog**, plus SVA assertions embedded in the RTL. This is where the
  SV skills are learned.
- **Core/SoC level → cocotb**: load an ELF, run it, compare against a Python reference model or
  Spike.

Writing every test twice (first Python, then SV) would double the work without adding coverage.
All tests from both worlds go into **one regression command** (`make test`).

---

## 5. Digital Logic & HDL
*(to come: combinational vs. sequential logic, clocks, flip-flops, FSMs, synthesizable SV…)*

---

## 6. FPGA & Tools

### 6.1 The tool flow: what each tool does
Hardware development has two parallel flows that meet in simulation:

```
 Hardware (RTL)                                  Software
 ──────────────                                  ────────
 rtl/*.sv  ──► Verilator ──► C++ model ─┐        sw/*.c ──► riscv-gcc ──► program.elf
                (lint + compile)        │                                    │
 tb/sv/*.sv  (SV testbench) ────────────┤                                    │
 tb/cocotb/*.py (Python testbench) ─────┤◄── loads program into memory ──────┘
                                        ▼
                                  simulation run ──► pass/fail + waveform.fst ──► GTKWave
 Later:  rtl/*.sv ──► Vivado (synthesis → place & route → bitstream) ──► FPGA board
```

| Tool | Role | Software analogy |
|------|------|------------------|
| **Verilator** | Turns SystemVerilog into a fast C++ model of the circuit, then compiles and runs it. Also a strict **linter**. Cycle-based: it evaluates the design once per clock edge, not with exact timing. | A compiler that turns the "circuit description" into an executable model |
| **Icarus Verilog** (optional) | An event-driven simulator: slower, but supports more testbench constructs | An interpreter |
| **cocotb** | Python library that drives and checks a design running inside the simulator | A unit-test framework attached to a debugger |
| **GTKWave / Surfer** | Waveform viewer: every signal's value over time | A debugger's timeline / logic analyzer |
| **riscv-none-elf-gcc** | **Cross-compiler**: runs on x86, produces RISC-V machine code | Same as `arm-none-eabi-gcc` for Cortex-M |
| **objdump / objcopy** | Disassemble an ELF; convert it to raw binary or hex for loading into simulated memory | Same as in embedded work |
| **Vivado** (later) | **Synthesis** (SV → logic gates/LUTs), **place & route** (gates → physical FPGA resources), **bitstream** generation | The "real" build for the hardware target |

**Simulation vs. synthesis:**
- Simulation *runs* the description to check its behavior.
- Synthesis *builds* actual hardware from it.
- The same SV code must mean the same thing in both. That's why RTL is limited to the
  **synthesizable subset**, while testbenches can use anything.

---

## 7. Energy & the Many-Core Vision
The HiveFive hypothesis: *a pool of small cores with different capabilities, mostly power-gated,
with a compiler that places code and data to minimize scheduling and data movement, can be both
faster and more energy-efficient than a processor sized "just enough" for the workload.*

### 7.1 Where the energy goes: compute vs. data movement
Approximate energy per operation (Horowitz, ISSCC 2014, 45 nm; exact values vary by process,
but the *ratios* hold):

| Operation | Energy | Relative to a 32-bit add |
|-----------|--------|--------------------------|
| 32-bit integer add | ~0.1 pJ | 1× |
| 32-bit float multiply | ~4 pJ | ~40× |
| 32-bit read from a small (8 KB) SRAM | ~5 pJ | ~50× |
| 32-bit read from a large (1 MB) SRAM | ~50 pJ | ~500× |
| 32-bit read from DRAM | ~650 pJ | **~6500×** |

**Lessons:**
- Moving data costs far more than computing with it. The *distance* the data travels (TCM vs.
  cluster SRAM vs. DDR) matters most.
- In a big out-of-order core, the work *around* each instruction costs ~10–100× the operation
  itself: fetch, decode, renaming, scheduling, register-file ports.

Both point toward **simple cores with local memory and planned data placement**.

### 7.2 Why many small cores can beat one big core
**Dynamic power:** `P ≈ α · C · V² · f`
- `α` = how often signals switch,
- `C` = capacitance being switched,
- `V` = supply voltage,
- `f` = clock frequency.

A higher frequency needs a higher voltage, so power grows roughly with `f³`.
- One core at frequency `f` → relative power 1.
- Two cores at `f/2`, with voltage lowered to match → each uses about 1/8, so ~1/4 in total,
  for the *same* throughput (if the work parallelizes).

Small in-order cores also avoid the out-of-order overhead from 7.1. Their energy per instruction
is several times lower than a big core's. So "more cores than strictly needed, each running
slower and more efficiently" is a sound idea, as long as:
- the work is parallel (Amdahl's law: the serial part limits the speedup), and
- communication between cores stays cheap (locality, see 7.1).

### 7.3 Dark silicon and power gating
- **Dark silicon** (Esmaeilzadeh et al., ISCA 2011): since about 2005, transistors kept getting
  smaller, but their power per transistor stopped shrinking as fast. Modern chips can't power
  all their transistors at once; a growing fraction must stay "dark" (off) at any moment.
- The industry's answer is the HiveFive idea: spend the extra area on **specialized units that
  turn on only when needed**. A phone SoC already has big/little CPUs, a GPU, DSPs, an NPU,
  and image and video blocks, and most of them are idle most of the time.
- **Power gating** cuts the supply to an idle block, so it stops leaking (static power).
  Costs:
  - state is lost, unless retention registers are used;
  - waking takes µs-scale latency plus some energy;
  - there is a **break-even time**: gating only pays off if the block stays off long enough.
  A static schedule knows idle periods in advance, which makes gating decisions easier.
- **Clock gating** stops the clock but keeps power. It is cheap and fast, saves dynamic power
  only, and is used everywhere.
- The real price of dark silicon is **area, i.e. cost per chip**. Idle cores cost money even
  when they cost no energy.

### 7.4 Prior art: chips and compilers close to the HiveFive vision

| Design | What it is | Similarity to HiveFive |
|--------|------------|------------------------|
| **AMD/Xilinx Versal AI Engine** | Array of small vector cores; each tile has local memory shared with its neighbors | Program = graph of kernels connected by buffers. The compiler places kernels on tiles and buffers in shared neighbor memory. *Very* close to nodes + topics. |
| **Tenstorrent (Tensix)** | Grid of cores, each with several small RISC-V cores + local SRAM, no cache coherence | Compiler/runtime manages all data movement explicitly |
| **Kalray MPPA** | Clusters of 16 cores with shared cluster SRAM, plus a network-on-chip | Clusters + shared SRAM, dataflow programming model |
| **PULP / GreenWaves GAP8/GAP9** | RISC-V clusters with a shared scratchpad (TCDM), DMA, ultra-low power | Almost the HiveFive memory hierarchy; IoT/edge-AI efficiency focus |
| **MIT RAW + StreamIt** | Tiled cores with a compiler-scheduled network; StreamIt is a stream-graph language | Compiler maps a stream graph onto cores and schedules communication statically |
| **IBM Cell (PS3)** | 1 general-purpose core + 8 SPEs with local stores and DMA | Explicit local memory. Commercially hurt by how hard it was to program. |
| **Adapteva Epiphany** | 16–1024 small cores with local memory on a mesh | Small, simple, efficient; same programmability problem |
| **GreenDroid / Conservation cores** (UCSD) | Many specialized cores, mostly dark | The dark-silicon argument made concrete |
| **Infineon AURIX, TI Sitara/Keystone** | Automotive/industrial multicore MCUs with local scratchpads, run AMP | Local memory + static task-to-core assignment in production use |
| **Arm big.LITTLE / DynamIQ** | Mixed big and small cores | Heterogeneous, but scheduled *dynamically* by the OS, which HiveFive wants to avoid |

**Pattern:** the hardware ideas are proven. What succeeds or fails is the **programming model and
compiler**. Designs with a *restricted, graph-shaped* model (AI Engine, StreamIt, Tenstorrent)
can be compiled well. Designs that expect general-purpose code (Cell, Epiphany) struggled.
A pub/sub model is graph-shaped, which is in HiveFive's favor.

### 7.5 Risks and open problems
1. **Dynamic workloads:** static mapping assumes known message rates and graph shape.
   Bursty or data-dependent behavior needs a runtime fallback, or the plan has to be sized for
   the worst case.
2. **Area/cost:** dark cores are cheap in energy but not in silicon cost.
3. **Communication granularity:** very small nodes spend more on notifications than on work.
   The compiler may need to *fuse* nodes.
4. **Amdahl's law:** a serial bottleneck node limits the whole graph.
5. **Wake-up latency:** power-gated cores add µs-scale delay that the schedule must hide.
6. **Baseline fairness:** compare against a *well-tuned* conventional system, not a strawman.

### 7.6 What an FPGA can and cannot tell us about power → `D-013`
- An FPGA **cannot** show ASIC power. FPGA power is dominated by the programmable fabric
  itself, and real power gating is not available.
- It **can** measure exactly what the energy model needs: cycles, instructions,
  **accesses per memory tier** (TCM / cluster SRAM / remote cluster / DDR), messages, and
  **idle cycles per core** (candidates for gating).
- **Method:** hardware counters → multiply by per-event energy (e.g. the 7.1 table, scaled to a
  process node) → an energy estimate. Compare compiler mappings against a naive mapping and
  against a conventional single-core baseline.
