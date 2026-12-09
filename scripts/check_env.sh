#!/usr/bin/env bash
# Checks that the HiveFive simulation/software toolchain is installed (run inside WSL2).
# Usage: bash scripts/check_env.sh

ok=0; fail=0
check() {  # check <name> <command...>
    local name="$1"; shift
    if out=$("$@" 2>&1); then
        printf "  [ OK ] %-22s %s\n" "$name" "$(echo "$out" | head -n1)"
        ok=$((ok+1))
    else
        printf "  [FAIL] %-22s (command: %s)\n" "$name" "$*"
        fail=$((fail+1))
    fi
}

echo "== Build basics"
check "make"                make --version
check "g++"                 g++ --version
check "git"                 git --version

echo "== Hardware simulation"
check "verilator"           verilator --version
check "gtkwave"             which gtkwave
check "python3"             python3 --version
check "cocotb (in venv)"    python3 -c "import cocotb; print('cocotb', cocotb.__version__)"
check "pytest (in venv)"    python3 -c "import pytest; print('pytest', pytest.__version__)"

echo "== RISC-V software"
check "riscv-none-elf-gcc"  riscv-none-elf-gcc --version

# Compile a tiny RV32 program to prove the cross-compiler and its rv32 libraries work.
tmp=$(mktemp -d)
cat > "$tmp/t.c" <<'EOF'
int mul(int a, int b) { return a * b; }
int _start(void) { return mul(6, 7); }
EOF
check "rv32ima compile+link" riscv-none-elf-gcc -march=rv32ima_zicsr -mabi=ilp32 -O2 \
      -nostdlib -o "$tmp/t.elf" "$tmp/t.c"
if [ -f "$tmp/t.elf" ]; then
    echo "  Disassembly of mul() (should contain a single 'mul' instruction):"
    riscv-none-elf-objdump -d "$tmp/t.elf" | sed -n '/<mul>:/,/^$/p' | sed 's/^/    /'
fi
rm -rf "$tmp"

echo
echo "Result: $ok OK, $fail FAILED"
[ "$fail" -eq 0 ]
