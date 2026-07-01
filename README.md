# AML-KEM-OSH

## Overview

AML-KEM-OSH is a Vivado 2023.2 FPGA project for a unified lattice-based KEM hardware design. The project implements both ML-KEM and Aigis-enc behind one top-level streaming interface, with runtime selection of the algorithm family, parameter set, and operation.

The design supports the complete KEM operation set:

- `KeyGen`
- `Encaps`
- `Decaps`

The top-level module is `aml_kem_top` in `AML-KEM-OSH.srcs/sources_1/aml_kem_top.v`.

## Supported Algorithms

The top-level control interface uses `algorithm`, `mode`, and `alg_para` to select the active operation.

| Field | Value | Meaning |
| --- | ---: | --- |
| `algorithm` | `0` | ML-KEM |
| `algorithm` | `1` | Aigis-enc |
| `mode` | `0` | KeyGen |
| `mode` | `1` | Encaps |
| `mode` | `2` | Decaps |

ML-KEM parameter sets:

| `alg_para` | Target | `k` | Public key | Secret key | Ciphertext |
| ---: | --- | ---: | ---: | ---: | ---: |
| `1` | ML-KEM-512 | 2 | 800 B | 1632 B | 768 B |
| `2` | ML-KEM-768 | 3 | 1184 B | 2400 B | 1088 B |
| `3` | ML-KEM-1024 | 4 | 1568 B | 3168 B | 1568 B |

Aigis-enc parameter sets:

| `alg_para` | Target | `k` | Public key | Secret key | Ciphertext |
| ---: | --- | ---: | ---: | ---: | ---: |
| `1` | Aigis-enc1 | 2 | 672 B | 1568 B | 736 B |
| `2` | Aigis-enc2 | 3 | 896 B | 2208 B | 992 B |
| `3` | Aigis-enc3 | 3 | 992 B | 2304 B | 1056 B |
| `4` | Aigis-enc4 | 4 | 1440 B | 3168 B | 1568 B |

## Top-Level Interface

`aml_kem_top` exposes a simple 32-bit streaming interface:

```verilog
module aml_kem_top (
    input clk,
    input rst,
    input algorithm,       // 0=ML-KEM, 1=AIGIS
    input [1:0] mode,      // 0=KeyGen, 1=Encaps, 2=Decaps
    input [2:0] alg_para,
    input start,

    input valid_i,
    output ready_i,
    input [31:0] data_i,
    output valid_o,
    input ready_o,
    output [31:0] data_o,

    output busy,
    output done
);
```

Input stream format:

| Operation | Input stream |
| --- | --- |
| KeyGen | 16 seed words |
| Encaps | public key words, then 8 coin words |
| Decaps | ciphertext words, then secret key words |

Output stream format:

| Operation | Output stream |
| --- | --- |
| KeyGen | public key, then secret key |
| Encaps | ciphertext, then shared secret |
| Decaps | shared secret |

All external data movement uses the standard `valid/ready` handshake. The `busy` signal marks an active operation, and `done` marks operation completion.

## Architecture

The project is organized around a unified top-level scheduler with shared compute resources and algorithm-specific leaf cores.

Main top-level operation cores:

- `kem_keygen_core.v`
- `kem_encap_core.v`
- `kem_decap_core.v`

ML-KEM implementation blocks include:

- `mlkem_indcpa_keygen_core.v`
- `mlkem_indcpa_enc_core.v`
- `mlkem_indcpa_dec_core.v`
- `mlkem_polyvec_ntt_stream.v`
- `mlkem_polyvec_intt_stream.v`
- `mlkem_pointwise_acc.v`
- `mlkem_keygen_pack_stream.v`
- `mlkem_encap_ct_pack_stream.v`

Aigis-enc implementation blocks include:

- `aigis_keygen_core.v`
- `aigis_owcpa_enc_core.v`
- `aigis_decap_core.v`
- `aigis_polyvec_ntt_stream.v`
- `aigis_poly_intt_stream.v`
- `aigis_pointwise_acc3.v`
- `aigis_pointwise_acc3_ntt.v`
- `aigis_encap_ct_pack.v`
- `aigis_decap_ct_unpack.v`

Shared hardware blocks:

- `kem_shared_ntt_intt_arb4.v` arbitrates NTT/INTT clients from KeyGen, Encaps, and Decaps.
- `pq_ntt_core.v` is the shared NTT datapath.
- `pq_intt_core.v` is the shared inverse-NTT datapath.
- `kem_shared_hash_kdf_core.v` shares a `Keccak1600` backend for hash and KDF clients.
- `Keccak1600.vhd` and the VHDL round functions implement the Keccak permutation.
- `kem_ct_compress_stream.v` is the shared ciphertext compression path for ML-KEM and Aigis-enc.
- `kem_public_t_pack_stream.v` is the shared public-key `t` packing path.

The shared NTT/INTT cores use algorithm selection to switch between ML-KEM arithmetic over `q = 3329` and Aigis-enc arithmetic over `q = 7681`.

## Repository Layout

The current workspace may contain a Windows shortcut to the Vivado project. For publishing, include the actual Vivado project directory and source tree, not only the `.lnk` file.

```text
AML-KEM-OSH/
├── AML-KEM-OSH.xpr                  # Vivado 2023.2 project
├── AML-KEM-OSH.srcs/
│   ├── sources_1/                   # RTL and VHDL sources
│   │   ├── aml_kem_top.v            # Top-level module
│   │   ├── kem_*                    # Unified KEM wrappers and shared blocks
│   │   ├── mlkem_*                  # ML-KEM datapaths
│   │   ├── aigis_*                  # Aigis-enc datapaths
│   │   ├── pq_ntt_core.v            # Shared NTT core
│   │   ├── pq_intt_core.v           # Shared INTT core
│   │   ├── Keccak1600.vhd           # Keccak permutation core
│   │   ├── mlkem_params.vh          # ML-KEM parameters
│   │   └── aigis_params.vh          # Aigis-enc parameters
│   └── sim_1/
│       ├── tb_keygen_once_top.v     # KeyGen KAT testbench
│       ├── tb_encaps_once_top.v     # Encaps KAT testbench
│       ├── tb_decaps_once_top.v     # Decaps KAT testbench
│       └── KAT/                     # Reference KAT text files
├── AML-KEM-OSH.sim/                 # Generated XSim outputs
├── AML-KEM-OSH.runs/                # Vivado run outputs
└── synth_200m_reports/
    └── clock_200m_temp.xdc          # 200 MHz synthesis clock constraint
```

## Vivado Project

The project was created with Vivado 2023.2.

Project settings:

| Item | Value |
| --- | --- |
| Project file | `AML-KEM-OSH.xpr` |
| Top module | `aml_kem_top` |
| FPGA part | `xc7z035ffg676-2` |
| Active design fileset | `sources_1` |
| Active simulation fileset | `sim_1` |
| Constraint file | `synth_200m_reports/clock_200m_temp.xdc` |

Open the project:

```tcl
open_project AML-KEM-OSH.xpr
```

or from a shell with Vivado on `PATH`:

```bat
vivado AML-KEM-OSH.xpr
```

## Synthesis

From the Vivado Tcl console:

```tcl
open_project AML-KEM-OSH.xpr
update_compile_order -fileset sources_1
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
open_run synth_1
report_utilization -file synth_200m_reports/utilization_synth.rpt
report_timing_summary -file synth_200m_reports/timing_summary_200m_synth.rpt
```

The checked-in constraint file targets a 200 MHz clock.

## Simulation And KAT Checks

The simulation fileset contains three one-shot KAT testbenches:

| Testbench | Operation |
| --- | --- |
| `tb_keygen_once_top.v` | KeyGen |
| `tb_encaps_once_top.v` | Encaps |
| `tb_decaps_once_top.v` | Decaps |

Each testbench can run all seven supported parameter sets:

- ML-KEM-512
- ML-KEM-768
- ML-KEM-1024
- Aigis-enc1
- Aigis-enc2
- Aigis-enc3
- Aigis-enc4

The testbenches write generated hex text files and compare them against reference KAT files in:

```text
AML-KEM-OSH.srcs/sim_1/KAT/
```

Expected transcript markers include:

```text
KEYGEN_ONCE_KAT_COMPARE ... result=PASS
ENCAPS_ONCE_KAT_COMPARE ... result=PASS
DECAPS_ONCE_KAT_COMPARE ... result=PASS

KEYGEN_ONCE_SUMMARY total=7 pass=7
ENCAPS_ONCE_SUMMARY total=7 pass=7
DECAPS_ONCE_SUMMARY total=7 pass=7
```

To run a testbench in Vivado, set the simulation top and pass `+RUN_ALL=1`. Example:

```tcl
open_project AML-KEM-OSH.xpr
set_property top tb_keygen_once_top [get_filesets sim_1]
set_property xsim.simulate.xsim.more_options {+RUN_ALL=1} [get_filesets sim_1]
launch_simulation
```

Repeat with `tb_encaps_once_top` and `tb_decaps_once_top` for the other operation tests.

The testbenches use SystemVerilog features even though their file extension is `.v`; keep them configured as SystemVerilog in Vivado/XSim.

## Development Notes

- Keep `mlkem_params.vh` and `aigis_params.vh` separate so both algorithm families remain auditable.
- `aml_kem_top.v` is the integration point for operation scheduling, stream routing, shared memory access, and shared arithmetic ownership.
- Shared modules are intentionally placed at the top level so KeyGen, Encaps, and Decaps can reuse the same physical resources.
- The generated directories `AML-KEM-OSH.cache`, `AML-KEM-OSH.runs`, `AML-KEM-OSH.sim`, and `AML-KEM-OSH.hw` are Vivado artifacts. They are useful for reproducing local runs but are not hand-written RTL.
- KAT files under `AML-KEM-OSH.srcs/sim_1/KAT` are part of the verification flow and should be preserved.

## License

Add the intended open-source license before publishing this project.
