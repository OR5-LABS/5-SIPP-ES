#!/usr/bin/env python3
"""mkconfig.py <riscv-arch-test checkout> <out dir> <gcc prefix> <sail_riscv_sim>

Describes 5-SIPP-ES to the RISC-V Architectural Certification Tests. It starts from the
checkout's own Hazard3 description (same memory map and test devices as verif/tb/vtop.cpp)
and changes what differs, so this file is the list of our architectural choices.
"""
import json, os, re, sys, yaml
act, out, gcc, sail = sys.argv[1:5]
src = f"{act}/config/cores/hazard3/hazard3-rv32imacb-u-pmp"
name = "sipp-es5"
os.makedirs(out, exist_ok=True)

# ---- UDB description ---------------------------------------------------------------
d = yaml.safe_load(open(f"{src}/hazard3-rv32imacb-u-pmp.yaml"))
d["name"] = name
d["description"] = "5-SIPP-ES: RV32IMAC_Zbb_Zcb, M/S/U, 8 PMP entries, no address translation"
# The custom DOT8 instruction and the CLIC interface have no tests here. Zba, Zbs and Zbc are absent, so B is too.
drop = {"B", "Zba", "Zbs", "Zbc", "Zbkb", "Zbkc", "Zbkx", "Zihintntl", "Zihintpause"}
d["implemented_extensions"] = [e for e in d["implemented_extensions"] if e["name"] not in drop] + [
    {"name": "S", "version": "= 1.12.0"}, {"name": "Svbare", "version": "= 1.0.0"}]
p = d["params"]
for k in p:
    if k.startswith("REPORT_"): p[k] = True          # mtval/stval are written for every trap that defines them
for m_, s_ in [(k, k.replace("MTVAL", "STVAL")) for k in list(p) if k.startswith("REPORT_")]: p[s_] = True
for x in ("MTVAL", "STVAL"):                          # required fields; without translation there are no page faults
    for a in ("INSTRUCTION", "LOAD", "STORE_AMO"): p[f"REPORT_VA_IN_{x}_ON_{a}_PAGE_FAULT"] = True
only = lambda *bits: [i in bits for i in range(32)]
p.update({
    "NON_STANDARD_EXTENSION_IMPLEMENTED": False,     # misa.X reads 0
    "MTVAL_WIDTH": 32, "STVAL_WIDTH": 32,
    "TRAP_ON_UNIMPLEMENTED_CSR": True, "TRAP_ON_ECALL_FROM_S": True,
    "MISALIGNED_LDST": False, "MISALIGNED_LDST_EXCEPTION_PRIORITY": "high",
    "LRSC_FAIL_ON_NON_EXACT_LRSC": True,
    "MARCHID_IMPLEMENTED": False, "MIMPID_IMPLEMENTED": True, "IMP_ID_VALUE": 0x00010000,
    "WFI_U_MODE": False, "WFI_FINITE": False,       # WFI is illegal in U-mode
    "MCOUNTINHIBIT_IMPLEMENTED": True, "COUNTINHIBIT_EN": only(),        # reads as zero
    "MCOUNTENABLE_EN": only(0, 2), "SCOUNTENABLE_EN": only(0, 2),        # CY and IR; there is no time CSR
    "SEI_INTR_IMPL": True, "SSI_INTR_IMPL": True, "STI_INTR_IMPL": True,
    "MUTABLE_MISA_S": False, "S_MODE_ENDIANNESS": "little", "SXLEN": [32],
    "STVEC_MODES": [0, 1], "STVEC_BASE_ALIGNMENT_VECTORED": 4,
    "ASID_WIDTH": 0, "TRAP_ON_SFENCE_VMA_WHEN_SATP_MODE_IS_READ_ONLY": False,   # SFENCE.VMA is a no-op in M and S
    "SATP_MODE_BARE": True, "MSTATUS_FS_LEGAL_VALUES": [0], "MSTATUS_VS_LEGAL_VALUES": [0],
    "MEDELEG_DELEGATABLE": [1 <= i <= 9 for i in range(64)], "MIDELEG_DELEGATABLE": [i in (1, 5, 9) for i in range(64)],
    "NUM_PMP_ENTRIES": 16, "NUM_USABLE_PMP_ENTRIES": 8,
})
for k in ("ARCH_ID_VALUE", "MUTABLE_MISA_B"): p.pop(k, None)
with open(f"{out}/{name}.yaml", "w") as f: yaml.safe_dump(d, f, sort_keys=False)

# ---- Sail reference model ----------------------------------------------------------
j = json.loads(re.sub(r"^\s*//.*$", "", open(f"{src}/sail.json").read(), flags=re.M))
b = j["base"]
b["misa"]["has_non_standard_extensions"] = False
b["mcountinhibit"]["writable_bits"]["value"] = "0x0000_0000"
b["mcounteren_writable_bits"]["value"] = b["scounteren_writable_bits"]["value"] = "0x5"
b["medeleg"]["delegatable_bits"]["value"] = "0x0000_0000_0000_03fe"
b["mideleg"]["delegatable_bits"]["value"] = "0x0000_0222"
b["stvec"]["direct"]["supported"] = b["stvec"]["vectored"]["supported"] = True
b["reserved_behavior"]["illegal_privilege"] = "IllegalPriv_Ignore"   # a write of the reserved MPP keeps the old value
for k in ("illegal_instruction", "software_breakpoint", "load_access_fault", "samo_access_fault", "fetch_access_fault",
          "load_address_misaligned", "samo_address_misaligned", "fetch_address_misaligned"):
    b["xtval_nonzero"][k] = True
m = j["memory"]
m["pmp"].update({"count": 16, "usable_count": 8})
# A legal WFI waits for an interrupt; one that mstatus.TW forbids traps at once.
j["platform"].update({"archid": 0, "impid": 0x00010000, "wfi_is_nop": False, "wfi_available_to_user_mode": False})
j["platform"]["reservation"].update({"reservation_set_size_exp": 2, "require_exact_reservation_addr": True,
                                     "invalidate_on_same_hart_store": False, "invalidate_on_xret": True})
e = j["extensions"]
for k in ("B", "Zba", "Zbs", "Zbc", "Zbkb", "Zbkc", "Zbkx", "Zihintntl", "Zihintpause"): e[k]["supported"] = False
e["Svbare"]["sfence_vma_illegal_if_svbare_only"] = False
e["S"]["supported"] = e["Svbare"]["supported"] = True
json.dump(j, open(f"{out}/sail.json", "w"), indent=1)

# ---- macros, linker script, framework file ---------------------------------------
s = open(f"{src}/rvmodel_macros.h").read()
s = re.sub(r"#define RVMODEL_BOOT .*?\n\n", "", s, flags=re.S)                     # nothing to boot
s = re.sub(r"#define RVMODEL_ACCESS_FAULT_ADDRESS_\w+ .*\n", "", s)                 # no bus errors
for op, reg in (("SET", "0x040"), ("CLR", "0x050")):                               # the core's own supervisor external line
    s = s.replace("#endif // _RVMODEL_MACROS_H", f"""#define RVMODEL_{op}_SEXT_INT(_R1, _R2) \\
    li _R1, H3_IO_BASE ; \\
    li _R2, 1          ; \\
    sw _R2, {reg}(_R1)

#endif // _RVMODEL_MACROS_H""")
open(f"{out}/rvmodel_macros.h", "w").write(s)
open(f"{out}/link.ld", "w").write(open(f"{src}/link.ld").read())
open(f"{out}/test_config.yaml", "w").write(f"""name: {name}
compiler_exe: {gcc}gcc
objdump_exe: {gcc}objdump
ref_model_exe: {sail}
udb_config: {name}.yaml
linker_script: link.ld
dut_include_dir: .
""")
print(out, name)
