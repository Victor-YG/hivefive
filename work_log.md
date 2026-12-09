# HiveFive — Work Log

## Conventions
- Task IDs: `HF-NNN`, never reused. Grouped by milestone (`M0`, `M1`, …).
- Status: `TODO` · `IN PROGRESS` · `DONE` · `BLOCKED` · `DROPPED`
- Each task has a **done-when** criterion, so "done" is never ambiguous.
- Progress entries go at the bottom, newest first, dated `YYYY-MM-DD`.
- Implementation tasks follow **Learn → Spec → Implement (owner) → Review (Claude)**.
  Expect about 1–2 tasks per week (see project.md, "Way of working").

---

## Milestones (Phase I)

| ID | Milestone                                   | Outcome                                                      |
|----|---------------------------------------------|--------------------------------------------------------------|
| M0 | Project setup & tooling                     | Docs, repo, toolchain installed, first simulated module      |
| M1 | HDL fundamentals via building blocks        | Register file, ALU, memory written & tested                  |
| M2 | Single-core RV32I (multi-cycle) in sim      | Runs riscv-tests and a C program in simulation               |
| M3 | Single-core SoC on FPGA                     | Boot ROM + UART "hello world" on a real board                |
| M4 | Core upgrade: pipeline, M, Zicsr, interrupts | 5-stage RV32IM with timer interrupts                         |
| M5 | Quad-core SoC with TCM + cluster SRAM       | 4 cores, mailbox, HW mutex, A extension, multi-core C demo   |
| M6 | DDR + caches + coherence                    | MIG DDR, I$/D$, software then hardware coherence             |
| M7 | RTOS / scheduler                            | FreeRTOS (or custom) running across 4 cores                  |

---

## Tasks

### M0 — Project setup & tooling
| ID     | Task                                                    | Status      | Done-when                                         |
|--------|---------------------------------------------------------|-------------|---------------------------------------------------|
| HF-001 | Create project.md / design.md / work_log.md             | DONE        | Files exist with initial content                  |
| HF-002 | Architecture discussion: decisions needed for M0–M2      | IN PROGRESS | D-002 accepted; later decisions are settled at their own milestone |
| HF-007 | Create knowledge base (originally q&a.md)               | DONE        | File exists; earlier Q&A recorded                 |
| HF-008 | Rename to notes.md, rewrite as teaching notes by chapter | DONE       | notes.md organized into chapters                  |
| HF-003 | `git init`, repo layout (D-012), .gitignore/.gitattributes | DONE        | First commit                                       |
| HF-004 | Install WSL2 + Verilator + GTKWave/Surfer + make + Python/cocotb | DONE | `verilator --version` and `python -c "import cocotb"` work |
| HF-005 | Install RISC-V GCC toolchain (xPack riscv-none-elf-gcc) | DONE        | Compile a .c to rv32 ELF and disassemble it        |
| HF-006 | "Hello hardware": counter module + testbench + waveform | TODO        | Simulates, waveform viewed, concepts explained     |

### M1 — HDL fundamentals
| ID     | Task                                                    | Status | Done-when                                         |
|--------|---------------------------------------------------------|--------|---------------------------------------------------|
| HF-010 | Combinational vs sequential logic, FSM exercise          | TODO   | Small FSM (e.g. traffic light) tested             |
| HF-011 | Register file (32×32, 2R1W, x0 = 0)                      | TODO   | Self-checking testbench passes                    |
| HF-012 | ALU (all RV32I ops)                                      | TODO   | Randomized test vs C/Python reference passes      |
| HF-013 | BRAM-inferable synchronous memory model                  | TODO   | Testbench passes; loads a hex file                |

### M2 — Single-core RV32I (multi-cycle)
| ID     | Task                                                    | Status | Done-when                                         |
|--------|---------------------------------------------------------|--------|---------------------------------------------------|
| HF-020 | Instruction decoder + immediate generator                | TODO   | Unit tests for all formats (R/I/S/B/U/J)          |
| HF-021 | Multi-cycle core datapath + control FSM                  | TODO   | Runs a hand-written assembly program              |
| HF-022 | Simulation harness: load ELF/hex, detect pass/fail, trace | TODO  | One command runs a program and reports result     |
| HF-023 | Pass riscv-tests rv32ui                                  | TODO   | All rv32ui-p-* pass                               |
| HF-024 | Bare-metal C: crt0, linker script, Makefile              | TODO   | C program computes and checks a result in sim      |

### M3 and later
Tasks get broken down when the milestone before them is nearly done.

---

## Progress log

### 2026-12-08
- HF-004 DONE, HF-005 DONE: `scripts/check_env.sh` reports 10/10 OK. Versions: Verilator 5.054,
  cocotb 2.1.0, pytest 9.2.0, Python 3.14.4, xPack riscv-none-elf-gcc 15.2.0, g++ 15.2.0.
  Test compile of `a*b` for rv32ima gives a single `mul`.
- notes.md: added §1.5 reading machine code (ABI register names, pseudo-instructions,
  R/I formats, hand-decoding `mul` and `ret`).
- Added CLAUDE.md so working rules carry over to any machine or path (WSL, desktop).
- VS Code WSL extension + mshr-h SystemVerilog extension installed; Verilator set as linter.
- Decided: future sessions run Claude Code inside the WSL window (CLAUDE.md carries the rules).
- HF-003 DONE: first commit. Repo setting `core.fileMode=false`, because WSL sees every file
  on /mnt/d as executable, which would otherwise show up as spurious mode changes.
- **Next:** HF-006 "Hello hardware" (concepts: HDL vs C, clocks, flip-flops, combinational vs
  sequential logic; then a counter, its testbench and a waveform).

### 2026-12-06 (session 5)
- Accepted D-013 (event counters for an energy model).
- Environment setup moved out of notes.md into a project.md "System setup" section: laptop
  WSL2 for M0–M2, desktop Linux for Vivado/FPGA from M3. notes.md §6.1 rewritten as
  "The tool flow: what each tool does"; §6.2 removed.
- HF-004/HF-005: install instructions given. WSL2 platform updated; Ubuntu 26.04.1 LTS installed
  (WSL2 kernel 6.18, Python 3.14). apt only offered Verilator 5.032, so built v5.054 from source
  (slow: about 40 min, because it was cloned on /mnt/d; rule added to project.md System setup).
  Verilator 5.054 (rev v5.054-62-ge4c94116f) installed to /usr/local.

### 2026-12-06 (session 4)
- Accepted D-010 (AMP: bare metal first, then one RTOS per core).
- Confirmed D-011 (split tests by level, no duplication).
- D-008 refined: Vivado runs natively on Windows; simulation and software run in WSL2.
- Proposed D-013: hardware event counters for an energy model.
- project.md: added the long-term research vision (heterogeneous, mostly power-gated, compiler-mapped many-core).
- notes.md: added §3.2 static placement, §6.2 Linux vs WSL2 (later removed), and chapter 7 (energy & many-core vision, prior art, risks).

### 2026-12-06 (session 3)
- Accepted: D-001 (ISA), D-003 (2×2 clusters; heterogeneous later, Q-005), D-008 (WSL2),
  D-011 (SV unit tests + cocotb system tests), D-012 (repo layout).
- Proposed D-010 (AMP software model), waiting on the owner's confirmation.
- Way of working agreed: owner implements, Claude guides and reviews; 2–4 h/week (project.md).
- HF-008 DONE: q&a.md → notes.md (teaching notes). Added §3.1 SMP vs AMP, §4.1 testbench
  strategy, §6.1 WSL2 environment.
- HF-003: `git init` done, folders + .gitignore + .gitattributes created. Not committed yet.

### 2026-12-06 (session 2)
- HF-007 DONE: added q&a.md; recorded the memory hierarchy, ISA, RISC-V naming, RV32IMA and Zicsr discussions.

### 2026-12-06 (session 1)
- HF-001 DONE: created project docs.
- HF-002 started: proposed a 2-cluster × 2-core architecture with per-core TCM, per-cluster
  shared SRAM and cached DDR, plus a staged coherence plan (design.md D-003, D-005).
  Waiting on owner's answers to open questions.
