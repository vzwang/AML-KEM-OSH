`timescale 1ns / 1ps
`include "mlkem_params.vh"
`include "aigis_params.vh"

`ifdef KEYGEN_RUN_SINGLE
`define KEYGEN_RUN_ALL 0
`else
`define KEYGEN_RUN_ALL 1
`endif

`ifdef KEYGEN_ALG_AIGIS
`define KEYGEN_ALGORITHM 1
`else
`define KEYGEN_ALGORITHM 0
`endif

`ifdef KEYGEN_ALG_PARA4
`define KEYGEN_ALG_PARA 4
`elsif KEYGEN_ALG_PARA3
`define KEYGEN_ALG_PARA 3
`elsif KEYGEN_ALG_PARA2
`define KEYGEN_ALG_PARA 2
`else
`define KEYGEN_ALG_PARA 1
`endif

// KeyGen-only testbench for aml_kem_top.
//
// Default behavior:
//   RUN_ALL = 1 runs all 7 parameter sets:
//     MLKEM modes 1/2/3 and AIGIS modes 1/2/3/4.
//
// Single-case behavior:
//   RUN_ALL = 0 runs ALGORITHM/ALG_PARA only.
//     ALGORITHM = 0: MLKEM
//     ALGORITHM = 1: AIGIS
//
// The same controls can be overridden at runtime with plusargs:
//   +RUN_ALL=0 +ALGORITHM=1 +ALG_PARA=4
//
// Generated files are written in the simulator working directory:
//   KeyGen_pk_<alg_para>_once.txt
//   KeyGen_sk_<alg_para>_once.txt

module tb_keygen_once_top #(
    parameter integer RUN_ALL   = `KEYGEN_RUN_ALL,
    parameter integer ALGORITHM = `KEYGEN_ALGORITHM,
    parameter integer ALG_PARA      = `KEYGEN_ALG_PARA
);
    localparam integer FAMILY_MLKEM = 0;
    localparam integer FAMILY_AIGIS = 1;
    localparam integer NUM_SETS = 7;
    localparam integer P = 10;
    localparam string OUT_DIR = ".";
    localparam string KAT_DIR = "../../../../AML-KEM-OSH.srcs/sim_1/KAT";

    // Vectors copied in byte order from the C reference program:
    // keypair_internal(pk, sk, seed || z).
    localparam [255:0] SEED_HEX  = 256'h42E7614103B3BF518B54B4CF3117E2BB455CDEA31C7833F7E247AAD93D2155B1;
    localparam [255:0] Z_HEX     = 256'h7259EE526ECF03D789ECB511FF4ECD7199288ECBD85E7E6C2349FB880097B47A;

    reg clk = 1'b0;
    reg rst = 1'b1;
    reg start = 1'b0;
    reg [1:0] mode = 2'd0;
    reg algorithm = 1'b0;
    reg [2:0] alg_para_r = 3'd1;

    reg valid_i = 1'b0;
    reg [31:0] data_i = 32'd0;
    wire ready_i;
    wire valid_o;
    wire [31:0] data_o;
    wire busy;
    wire done;

    reg [31:0] seed_mem [0:15];
    reg [31:0] pk_mem [0:`MLKEM1024_PK_WORDS-1];
    reg [31:0] sk_mem [0:`MLKEM1024_SK_WORDS-1];

    integer run_all_cfg;
    integer algorithm_cfg;
    integer alg_para_cfg;
    integer cur_fam;
    integer cur_alg_para;
    integer seed_idx;
    integer pk_count;
    integer sk_count;
    integer expected_pk_words;
    integer expected_sk_words;
    integer cycles;
    integer mismatches;
    integer total_tests;
    integer pass_tests;
    integer i;
    integer plusarg_hit;
    integer fd;
    integer fd_kat;
    integer start_time;
    string pk_filename;
    string sk_filename;
    string pk_kat_filename;
    string sk_kat_filename;

    always #(P / 2) clk = ~clk;

    aml_kem_top dut (
        .clk(clk),
        .rst(rst),
        .algorithm(algorithm),
        .mode(mode),
        .alg_para(alg_para_r),
        .start(start),
        .valid_i(valid_i),
        .ready_i(ready_i),
        .data_i(data_i),
        .valid_o(valid_o),
        .ready_o(1'b1),
        .data_o(data_o),
        .busy(busy),
        .done(done)
    );

    function [8*8-1:0] family_name;
        input integer family;
        begin
            case (family)
                FAMILY_MLKEM: family_name = "MLKEM";
                FAMILY_AIGIS: family_name = "AIGIS";
                default:      family_name = "UNKNOWN";
            endcase
        end
    endfunction

    function [8*12-1:0] alg_para_name;
        input integer family;
        input integer ALG_PARA;
        begin
            if (family == FAMILY_MLKEM) begin
                case (ALG_PARA[2:0])
                    `MLKEM512:  alg_para_name = "MLKEM512";
                    `MLKEM768:  alg_para_name = "MLKEM768";
                    `MLKEM1024: alg_para_name = "MLKEM1024";
                    default:    alg_para_name = "UNKNOWN";
                endcase
            end else begin
                case (ALG_PARA[2:0])
                    `AIGIS_ENC1: alg_para_name = "AIGIS_ENC1";
                    `AIGIS_ENC2: alg_para_name = "AIGIS_ENC2";
                    `AIGIS_ENC3: alg_para_name = "AIGIS_ENC3";
                    `AIGIS_ENC4: alg_para_name = "AIGIS_ENC4";
                    default:     alg_para_name = "UNKNOWN";
                endcase
            end
        end
    endfunction
    function integer cfg_family;
        input integer idx;
        begin
            cfg_family = (idx < 3) ? FAMILY_MLKEM : FAMILY_AIGIS;
        end
    endfunction

    function integer cfg_alg_para;
        input integer idx;
        begin
            case (idx)
                0: cfg_alg_para = `MLKEM512;
                1: cfg_alg_para = `MLKEM768;
                2: cfg_alg_para = `MLKEM1024;
                3: cfg_alg_para = `AIGIS_ENC1;
                4: cfg_alg_para = `AIGIS_ENC2;
                5: cfg_alg_para = `AIGIS_ENC3;
                default: cfg_alg_para = `AIGIS_ENC4;
            endcase
        end
    endfunction

    function integer alg_para_pk_words;
        input integer family;
        input integer ALG_PARA;
        begin
            if (family == FAMILY_MLKEM) begin
                case (ALG_PARA[2:0])
                    `MLKEM512:  alg_para_pk_words = `MLKEM512_PK_WORDS;
                    `MLKEM768:  alg_para_pk_words = `MLKEM768_PK_WORDS;
                    `MLKEM1024: alg_para_pk_words = `MLKEM1024_PK_WORDS;
                    default:         alg_para_pk_words = 0;
                endcase
            end else begin
                case (ALG_PARA[2:0])
                    `AIGIS_ENC1: alg_para_pk_words = `AIGIS1_PK_WORDS;
                    `AIGIS_ENC2: alg_para_pk_words = `AIGIS2_PK_WORDS;
                    `AIGIS_ENC3: alg_para_pk_words = `AIGIS3_PK_WORDS;
                    `AIGIS_ENC4: alg_para_pk_words = `AIGIS4_PK_WORDS;
                    default:      alg_para_pk_words = 0;
                endcase
            end
        end
    endfunction

    function integer alg_para_sk_words;
        input integer family;
        input integer ALG_PARA;
        begin
            if (family == FAMILY_MLKEM) begin
                case (ALG_PARA[2:0])
                    `MLKEM512:  alg_para_sk_words = `MLKEM512_SK_WORDS;
                    `MLKEM768:  alg_para_sk_words = `MLKEM768_SK_WORDS;
                    `MLKEM1024: alg_para_sk_words = `MLKEM1024_SK_WORDS;
                    default:         alg_para_sk_words = 0;
                endcase
            end else begin
                case (ALG_PARA[2:0])
                    `AIGIS_ENC1: alg_para_sk_words = `AIGIS1_SK_WORDS;
                    `AIGIS_ENC2: alg_para_sk_words = `AIGIS2_SK_WORDS;
                    `AIGIS_ENC3: alg_para_sk_words = `AIGIS3_SK_WORDS;
                    `AIGIS_ENC4: alg_para_sk_words = `AIGIS4_SK_WORDS;
                    default:      alg_para_sk_words = 0;
                endcase
            end
        end
    endfunction

    function [31:0] word_from_hex256;
        input [255:0] value;
        input integer idx;
        reg [31:0] word_be;
        begin
            word_be = value[255 - (idx * 32) -: 32];
            word_from_hex256 = {word_be[7:0], word_be[15:8], word_be[23:16], word_be[31:24]};
        end
    endfunction

    function integer hex_nibble;
        input integer ch;
        begin
            if (ch >= "0" && ch <= "9") hex_nibble = ch - "0";
            else if (ch >= "a" && ch <= "f") hex_nibble = ch - "a" + 10;
            else if (ch >= "A" && ch <= "F") hex_nibble = ch - "A" + 10;
            else hex_nibble = -1;
        end
    endfunction

    function has_x32;
        input [31:0] word;
        begin
            has_x32 = ((^word) === 1'bx);
        end
    endfunction

    task read_next_hex_nibble;
        input integer file_id;
        output integer nibble;
        integer ch;
        begin
            nibble = -1;
            while (nibble < 0 && !$feof(file_id)) begin
                ch = $fgetc(file_id);
                nibble = hex_nibble(ch);
            end
        end
    endtask

    task compare_hex_file;
        input string generated_filename;
        input string kat_filename;
        input string label;
        integer gen_nib;
        integer kat_nib;
        integer nib_idx;
        integer mismatch_idx;
        begin
            fd = $fopen(generated_filename, "r");
            fd_kat = $fopen(kat_filename, "r");

            if (fd == 0 || fd_kat == 0) begin
                $display("KEYGEN_ONCE_KAT_COMPARE label=%0s result=FAIL reason=open generated=%0s kat=%0s",
                         label, generated_filename, kat_filename);
                mismatches = mismatches + 1;
                if (fd != 0) $fclose(fd);
                if (fd_kat != 0) $fclose(fd_kat);
            end else begin
                nib_idx = 0;
                mismatch_idx = -1;
                read_next_hex_nibble(fd, gen_nib);
                read_next_hex_nibble(fd_kat, kat_nib);

                while ((gen_nib >= 0 || kat_nib >= 0) && mismatch_idx < 0) begin
                    if (gen_nib != kat_nib) begin
                        mismatch_idx = nib_idx;
                    end else begin
                        nib_idx = nib_idx + 1;
                        read_next_hex_nibble(fd, gen_nib);
                        read_next_hex_nibble(fd_kat, kat_nib);
                    end
                end

                if (mismatch_idx < 0) begin
                    $display("KEYGEN_ONCE_KAT_COMPARE label=%0s result=PASS nibbles=%0d generated=%0s kat=%0s",
                             label, nib_idx, generated_filename, kat_filename);
                end else begin
                    $display("KEYGEN_ONCE_KAT_COMPARE label=%0s result=FAIL mismatch_nibble=%0d generated_nibble=%0d kat_nibble=%0d generated=%0s kat=%0s",
                             label, mismatch_idx, gen_nib, kat_nib, generated_filename, kat_filename);
                    mismatches = mismatches + 1;
                end

                $fclose(fd);
                $fclose(fd_kat);
            end
        end
    endtask

    task init_seed;
        integer j;
        begin
            for (j = 0; j < 8; j = j + 1) begin
                seed_mem[j]     = word_from_hex256(SEED_HEX, j);
                seed_mem[j + 8] = word_from_hex256(Z_HEX, j);
            end
        end
    endtask

    task do_reset;
        begin
            valid_i <= 1'b0;
            data_i <= 32'd0;
            start <= 1'b0;
            mode <= 2'd0;
            valid_i <= 1'b0;
            rst <= 1'b1;
            repeat (16) @(posedge clk);
            rst <= 1'b0;
            repeat (4) @(posedge clk);
        end
    endtask

    task write_hex_words;
        input string filename;
        input integer nwords;
        input integer is_sk;
        begin
            fd = $fopen(filename, "w");
            if (fd == 0) begin
                $display("ERROR: cannot open %0s", filename);
                mismatches = mismatches + 1;
            end else begin
                for (i = 0; i < nwords; i = i + 1) begin
                    if (is_sk) begin
                        $fwrite(fd, "%02x%02x%02x%02x", sk_mem[i][7:0], sk_mem[i][15:8], sk_mem[i][23:16], sk_mem[i][31:24]);
                    end else begin
                        $fwrite(fd, "%02x%02x%02x%02x", pk_mem[i][7:0], pk_mem[i][15:8], pk_mem[i][23:16], pk_mem[i][31:24]);
                    end

                    if (((i + 1) % 8) == 0 || (i + 1) == nwords)
                        $fwrite(fd, "\n");
                end
                $fclose(fd);
                $display("KEYGEN_ONCE_WROTE file=%0s words=%0d bytes=%0d", filename, nwords, nwords * 4);
            end
        end
    endtask

    task write_outputs;
        begin
            $sformat(pk_filename, "%0s/KeyGen_pk_%0s_once.txt", OUT_DIR, alg_para_name(cur_fam, cur_alg_para));
            $sformat(sk_filename, "%0s/KeyGen_sk_%0s_once.txt", OUT_DIR, alg_para_name(cur_fam, cur_alg_para));
            $sformat(pk_kat_filename, "%0s/KeyGen_pk_%0s_KAT.txt", KAT_DIR, alg_para_name(cur_fam, cur_alg_para));
            $sformat(sk_kat_filename, "%0s/KeyGen_sk_%0s_KAT.txt", KAT_DIR, alg_para_name(cur_fam, cur_alg_para));
            write_hex_words(pk_filename, expected_pk_words, 0);
            write_hex_words(sk_filename, expected_sk_words, 1);
            compare_hex_file(pk_filename, pk_kat_filename, "pk");
            compare_hex_file(sk_filename, sk_kat_filename, "sk");
        end
    endtask

    task run_keygen_one;
        input integer family;
        input integer ALG_PARA;
        begin
            cur_fam = family;
            cur_alg_para = ALG_PARA;
            expected_pk_words = alg_para_pk_words(family, ALG_PARA);
            expected_sk_words = alg_para_sk_words(family, ALG_PARA);
            seed_idx = 0;
            pk_count = 0;
            sk_count = 0;
            cycles = 0;
            mismatches = 0;

            if (expected_pk_words == 0 || expected_sk_words == 0) begin
                $display("KEYGEN_ONCE_BAD_CONFIG family=%0s ALG_PARA=%0d", family_name(family), ALG_PARA);
                total_tests = total_tests + 1;
            end else begin
                algorithm <= family[0];
                alg_para_r <= ALG_PARA[2:0];
                do_reset();

                $display("KEYGEN_ONCE_START family=%0s ALG_PARA=%0d pk_words=%0d sk_words=%0d",
                         family_name(cur_fam), cur_alg_para, expected_pk_words, expected_sk_words);
                @(negedge clk);
                mode <= 2'd0;
                start <= 1'b1;
                start_time = $time;
                @(negedge clk);
                start <= 1'b0;

                while (!done && cycles < 3000000) begin
                    @(posedge clk);
                    cycles = cycles + 1;
                end

                if (cycles >= 3000000) begin
                    $display("KEYGEN_ONCE_TIMEOUT family=%0s ALG_PARA=%0d busy=%0d", family_name(cur_fam), cur_alg_para, busy);
                    mismatches = mismatches + 1;
                end

                repeat (4) @(posedge clk);

                if (seed_idx != 16 || pk_count != expected_pk_words || sk_count != expected_sk_words) begin
                    $display("KEYGEN_ONCE_COUNT_MISMATCH family=%0s ALG_PARA=%0d seed=%0d/16 pk=%0d/%0d sk=%0d/%0d",
                             family_name(cur_fam), cur_alg_para, seed_idx,
                             pk_count, expected_pk_words, sk_count, expected_sk_words);
                    mismatches = mismatches + 1;
                end

                write_outputs();
                total_tests = total_tests + 1;
                if (mismatches == 0) begin
                    pass_tests = pass_tests + 1;
                    $display("KEYGEN_ONCE_RESULT family=%0s ALG_PARA=%0d result=PASS cycles=%0d pk_words=%0d sk_words=%0d",
                             family_name(cur_fam), cur_alg_para, cycles, expected_pk_words, expected_sk_words);
                end else begin
                    $display("KEYGEN_ONCE_RESULT family=%0s ALG_PARA=%0d result=FAIL cycles=%0d mismatches=%0d",
                             family_name(cur_fam), cur_alg_para, cycles, mismatches);
                end
            end
        end
    endtask

    always @(negedge clk) begin
        valid_i <= 1'b0;
        data_i <= 32'd0;
        if (!rst && ready_i && seed_idx < 16) begin
            valid_i <= 1'b1;
            data_i <= seed_mem[seed_idx];
            seed_idx = seed_idx + 1;
        end
    end

    always @(posedge clk) begin
        #1;
        if (!rst && valid_o) begin
            if (has_x32(data_o)) begin
                $display("KEYGEN_ONCE_OUT_X family=%0s ALG_PARA=%0d word=%08x",
                         family_name(cur_fam), cur_alg_para, data_o);
                mismatches = mismatches + 1;
            end

            if (pk_count < expected_pk_words) begin
                if (pk_count < `MLKEM1024_PK_WORDS)
                    pk_mem[pk_count] <= data_o;
                pk_count = pk_count + 1;
            end else if (sk_count < expected_sk_words) begin
                if (sk_count < `MLKEM1024_SK_WORDS)
                    sk_mem[sk_count] <= data_o;
                sk_count = sk_count + 1;
            end else begin
                $display("KEYGEN_ONCE_EXTRA_OUT family=%0s ALG_PARA=%0d word=%08x",
                         family_name(cur_fam), cur_alg_para, data_o);
                mismatches = mismatches + 1;
            end
        end
    end

    initial begin
        run_all_cfg = RUN_ALL;
        algorithm_cfg = ALGORITHM;
        alg_para_cfg = ALG_PARA;
        plusarg_hit = $value$plusargs("RUN_ALL=%d", run_all_cfg);
        plusarg_hit = $value$plusargs("ALGORITHM=%d", algorithm_cfg);
        plusarg_hit = $value$plusargs("ALG_PARA=%d", alg_para_cfg);

        init_seed();
        total_tests = 0;
        pass_tests = 0;

        if (run_all_cfg != 0) begin
            run_keygen_one(FAMILY_MLKEM, `MLKEM512);
            run_keygen_one(FAMILY_MLKEM, `MLKEM768);
            run_keygen_one(FAMILY_MLKEM, `MLKEM1024);
            run_keygen_one(FAMILY_AIGIS, `AIGIS_ENC1);
            run_keygen_one(FAMILY_AIGIS, `AIGIS_ENC2);
            run_keygen_one(FAMILY_AIGIS, `AIGIS_ENC3);
            run_keygen_one(FAMILY_AIGIS, `AIGIS_ENC4);
        end else begin
            if (!(algorithm_cfg == FAMILY_MLKEM || algorithm_cfg == FAMILY_AIGIS))
                $fatal(1, "ALGORITHM must be 0(MLKEM) or 1(AIGIS), got %0d", algorithm_cfg);
            run_keygen_one(algorithm_cfg, alg_para_cfg);
        end

        $display("KEYGEN_ONCE_SUMMARY total=%0d pass=%0d", total_tests, pass_tests);
        if (total_tests == pass_tests)
            $display("KEYGEN_ONCE_ALL_PASS");
        else
            $display("KEYGEN_ONCE_ALL_FAIL");
        $finish;
    end
endmodule















