# plant.py <rtl/core dir> <out dir>: plants one decoding bug at a time in a copy of the RTL and prints its name
import sys, shutil
R, O = sys.argv[1:3]
D = 'five_sipp_es_decode.sv'
F = "if (funct3[2:1] != 2'b00) ctrl.is_illegal = 1'b1;"
G = "if (rd != 5'd0 || (rs1 != 5'd0 && instr[31:25] != 7'b000_1001))"
B = [('fence_funct3', F, ""),                                        # unused MISC-MEM codes run as no-ops
     ('fence_funct3_hi', F, "if (funct3[2]) ctrl.is_illegal = 1'b1;"),
     ('fence_strict', F, "if (funct3[2:1] != 2'b00 || rd != 5'd0) ctrl.is_illegal = 1'b1;"),   # FENCE with an ignored field traps
     ('sys_fields', G, "if (1'b0)"),                                 # ECALL, EBREAK, xRET, WFI with rd or rs1 not zero are executed
     ('sys_rd', G, "if (rs1 != 5'd0 && instr[31:25] != 7'b000_1001)"),
     ('sys_rs1', G, "if (rd != 5'd0)")]
bad = 0
for n, a, b in B:
    s = open(f'{R}/{D}').read()
    if s.count(a) != 1: print('NOT_PLANTED', n, s.count(a), file=sys.stderr); bad = 1; continue
    shutil.copytree(R, f'{O}/{n}', dirs_exist_ok=True); open(f'{O}/{n}/{D}', 'w').write(s.replace(a, b)); print(n)
sys.exit(bad)
