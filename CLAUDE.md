# HiveFive: instructions for Claude

HiveFive is a learning project: a 4-core RISC-V SoC (2 clusters × 2 cores) for an FPGA, built
by an embedded C/C++ engineer who is new to hardware design. Read `project.md` first.

## Documents (keep them up to date)
- `project.md`: vision, guidelines, way of working, system setup.
- `design.md`: architecture and decisions `D-NNN` (Proposed / Accepted), open questions `Q-NNN`.
- `work_log.md`: tasks `HF-NNN` with status and done-when; dated progress log, newest first.
  Update it at the end of every session.
- `notes.md`: **teaching notes**, organized by chapter (not Q&A). When a key concept comes up,
  add it to the right chapter/section, update the table of contents, link related `D-NNN`, and
  **tell the owner what was added and where**.

## Way of working
- **The owner writes the RTL and software.** Claude teaches the concepts and trade-offs, gives a
  spec (interface, behavior, test plan, hints or skeletons), then reviews the owner's code.
  Claude writes full implementations only when asked, or for scaffolding (Makefiles, scripts).
- Task flow: Learn → Spec → Implement (owner) → Review (Claude). Pace: about 1–2 tasks/week;
  about half the time is discussion.
- Explain step by step with software/embedded analogies. Don't skip the "why".
- Don't commit unless the owner asks.

## Environment
- Laptop: Windows 11 + WSL2 Ubuntu 26.04. Repo at `/mnt/d/workspace/src/hivefive`.
  Python venv `~/.venvs/hivefive` (cocotb). Toolchain: Verilator 5.054, xPack `riscv-none-elf-gcc`.
- Check the environment with `bash scripts/check_env.sh`.
- RTL: synthesizable SystemVerilog in `rtl/`. Tests: SV unit tests in `tb/sv/`, cocotb system
  tests in `tb/cocotb/` (design.md D-011).
