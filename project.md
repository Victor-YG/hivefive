# HiveFive — Project Overview

## Motivation

HiveFive is a learning project. The goal is to learn SoC design and Verilog/SystemVerilog
from scratch by building a real multi-core RISC-V system and running it on an FPGA.

The owner comes from embedded software (C/C++, bare-metal, low-level systems) with no
hardware-design background, so the project is run step by step: each block is explained,
built, simulated and verified before moving on.

## Vision

### Phase I — The SoC (hardware + bare-metal bring-up)

- A small SoC with **4 RISC-V cores** (RV32, written by us), deployed on a Xilinx FPGA
  board that costs less than CAD 1000.
- Runs **bare-metal C** on every core, then an **RTOS** (e.g. FreeRTOS) or a custom scheduler.
- A memory hierarchy built to suit Phase II:
  - fast local memory (TCM) per core,
  - shared SRAM per cluster of cores, for passing messages,
  - external DDR, cached, with (eventually) hardware cache coherence.
- Hardware support for communication between cores: mailboxes/doorbell interrupts,
  hardware mutexes, atomics.

### Phase II — Pub/Sub software stack + compiler

- A software framework built around a **publisher/subscriber model**: many *nodes*
  communicate through shared *topics*.
- A **compiler/toolchain** that:
  - compiles high-level node code into machine code,
  - **assigns nodes to cores**, keeping code and data local to cut data movement,
  - **places topic buffers** in the right memory (core TCM / cluster SRAM / DDR) and
    relocates their addresses,
  - generates the glue (notifications, synchronization) between nodes.
- Phase I hardware choices should make Phase II placement decisions *meaningful*: memory
  locations should have clear, predictable costs that the compiler can reason about.

### Long-term research vision
HiveFive is also a small-scale test of a bigger idea: **a SoC built as a pool of many small
cores with different capabilities, most of them power-gated at any moment, where a compiler
plans code placement, data placement and scheduling ahead of time**, cutting the overhead of
runtime scheduling and data movement.

*Hypothesis:* such a chip can be both **faster** and **as efficient or more efficient** than
today's practice of a processor sized "just enough" for the workload, despite having more raw
compute than needed.

Since an FPGA can't measure chip power directly, HiveFive validates this with hardware event
counters and an energy model (design.md D-013). Background, prior art and risks: notes.md §7.

## Guidelines

1. **Learn by building.** We write the core, the bus and the peripherals ourselves. Existing
   open-source designs (PicoRV32, VexRiscv, Ibex, SERV) are references, not dependencies.
   Exception: vendor IP that is unreasonable to hand-write (DDR controller, i.e. Xilinx MIG).
2. **Simulate first, then synthesize.** Every module gets a testbench before it goes on
   the FPGA. Most of the early work needs no board at all.
3. **Small steps, always working.** Each milestone ends with something that runs
   (in simulation or on the board). Get it working simply first, then make it fast.
4. **Write it down.** Decisions and their reasons go in `design.md`; tasks and progress go
   in `work_log.md`.
5. **Synthesizable SystemVerilog subset** for RTL; testbenches may use the full language.

## Way of working

- **Pace:** about 2–4 hours/week, roughly 1–2 tasks/week. About half the time goes to
  discussion: background knowledge and design trade-offs. Understanding matters more than speed.
- **The owner writes the code.** For each implementation task, Claude:
  1. explains the concepts and trade-offs needed (key points go into `notes.md`),
  2. gives a spec: interface, behavior, test plan, and hints or skeletons where useful,
  3. reviews the owner's implementation and recommends improvements.
  Claude writes complete code only when asked, or for scaffolding (Makefiles, scripts).
- **Claude records** new key knowledge in `notes.md` and tells the owner what was added.

## System setup

| Machine | OS | Used for | When |
|---------|----|----------|------|
| Laptop | Windows 11 + **WSL2 (Ubuntu)** | Learning, RTL, simulation, software | M0–M2 (now) |
| Desktop (i9-13900K, RTX 4080) | Dual boot, **Linux** side | Vivado synthesis, FPGA programming, heavy simulation | From M3 (first FPGA work) |

- The repo is at `D:\workspace\src\hivefive` (`/mnt/d/workspace/src/hivefive` from WSL2).
  Moving to the desktop later works through git (e.g. a private remote).
- Simulation tools in WSL2: Verilator, GTKWave, Python + cocotb (in a venv at `~/.venvs/hivefive`).
- Software tools: xPack `riscv-none-elf-gcc` in `~/opt/`.
- Editor: VS Code with the **WSL** extension (the folder is opened *inside* WSL so tools and
  terminal are Linux) plus a SystemVerilog extension.
- **Build Linux tools under `~` (WSL's own disk), never under `/mnt/c` or `/mnt/d`.** Windows
  drives are reached through a slow file-sharing layer (9P). Building Verilator on `/mnt/d`
  took about 40 min instead of about 10. Small project repos on `/mnt/d` are fine.
- **Line endings:** Linux tools need LF. `.gitattributes` enforces it; keep the editor on LF.
- **Vivado is not installed until M3**, on the desktop's Linux side.

## Documents

| File          | Purpose                                                       |
|---------------|---------------------------------------------------------------|
| `project.md`  | Motivation, vision, guidelines (this file)                     |
| `design.md`   | Architecture, design decisions (with reasons), specs           |
| `work_log.md` | Task list with IDs, status, and a dated progress log          |
| `notes.md`    | Teaching notes: key knowledge covered, organized by chapter    |
| `CLAUDE.md`   | Standing instructions for Claude (way of working, doc rules)   |
