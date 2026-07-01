`timescale 1ns / 1ps
`include "mlkem_params.vh"
`include "aigis_params.vh"

`ifdef ENCAPS_RUN_SINGLE
`define ENCAPS_RUN_ALL 0
`else
`define ENCAPS_RUN_ALL 1
`endif

`ifdef ENCAPS_ALG_AIGIS
`define ENCAPS_ALGORITHM 1
`else
`define ENCAPS_ALGORITHM 0
`endif

`ifdef ENCAPS_ALG_PARA4
`define ENCAPS_ALG_PARA 4
`elsif ENCAPS_ALG_PARA3
`define ENCAPS_ALG_PARA 3
`elsif ENCAPS_ALG_PARA2
`define ENCAPS_ALG_PARA 2
`else
`define ENCAPS_ALG_PARA 1
`endif

module tb_encaps_once_top #(
    parameter integer RUN_ALL   = `ENCAPS_RUN_ALL,
    parameter integer ALGORITHM = `ENCAPS_ALGORITHM,
    parameter integer ALG_PARA      = `ENCAPS_ALG_PARA
);
    localparam integer FAMILY_MLKEM = 0;
    localparam integer FAMILY_AIGIS = 1;
    localparam integer NUM_SETS = 7;
    localparam integer P = 10;
    localparam string OUT_DIR = ".";
    localparam string KAT_DIR = "../../../../AML-KEM-OSH.srcs/sim_1/KAT";

    localparam [255:0] M_HEX = 256'h3057B3CE42666EAEEC334F2E727529F24BDEC2C019D241FB27CB5D8C90F200EF;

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

    reg [31:0] pk_mem [0:`MLKEM1024_PK_WORDS-1];
    reg [31:0] coins_mem [0:7];
    reg [31:0] ct_mem [0:`MLKEM1024_CT_WORDS-1];
    reg [31:0] ss_mem [0:7];

    integer run_all_cfg;
    integer algorithm_cfg;
    integer alg_para_cfg;
    integer cur_fam;
    integer cur_alg_para;
    integer pk_feed;
    integer coins_feed;
    integer ct_count;
    integer ss_count;
    integer expected_pk_words;
    integer expected_ct_words;
    integer expected_ss_words;
    integer cycles;
    integer mismatches;
    integer total_tests;
    integer pass_tests;
    integer i;
    integer fd;
    integer fd_kat;
    integer c;
    integer nib;
    integer hi_nib;
    integer byte_count;
    integer word_idx;
    reg [31:0] tmp_word;
    reg [7:0] tmp_byte;
    integer plusarg_hit;
    string pk_filename;
    string ct_filename;
    string ss_filename;
    string ct_kat_filename;
    string ss_kat_filename;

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

    function integer alg_para_ct_words;
        input integer family;
        input integer ALG_PARA;
        begin
            if (family == FAMILY_MLKEM) begin
                case (ALG_PARA[2:0])
                    `MLKEM512:  alg_para_ct_words = `MLKEM512_CT_WORDS;
                    `MLKEM768:  alg_para_ct_words = `MLKEM768_CT_WORDS;
                    `MLKEM1024: alg_para_ct_words = `MLKEM1024_CT_WORDS;
                    default:         alg_para_ct_words = 0;
                endcase
            end else begin
                case (ALG_PARA[2:0])
                    `AIGIS_ENC1: alg_para_ct_words = `AIGIS1_CT_WORDS;
                    `AIGIS_ENC2: alg_para_ct_words = `AIGIS2_CT_WORDS;
                    `AIGIS_ENC3: alg_para_ct_words = `AIGIS3_CT_WORDS;
                    `AIGIS_ENC4: alg_para_ct_words = `AIGIS4_CT_WORDS;
                    default:      alg_para_ct_words = 0;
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
                $display("ENCAPS_ONCE_KAT_COMPARE label=%0s result=FAIL reason=open generated=%0s kat=%0s",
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
                    $display("ENCAPS_ONCE_KAT_COMPARE label=%0s result=PASS nibbles=%0d generated=%0s kat=%0s",
                             label, nib_idx, generated_filename, kat_filename);
                end else begin
                    $display("ENCAPS_ONCE_KAT_COMPARE label=%0s result=FAIL mismatch_nibble=%0d generated_nibble=%0d kat_nibble=%0d generated=%0s kat=%0s",
                             label, mismatch_idx, gen_nib, kat_nib, generated_filename, kat_filename);
                    mismatches = mismatches + 1;
                end

                $fclose(fd);
                $fclose(fd_kat);
            end
        end
    endtask

    task init_message;
        integer j;
        begin
            for (j = 0; j < 8; j = j + 1)
                coins_mem[j] = word_from_hex256(M_HEX, j);
        end
    endtask

    task load_pk_file;
        input string filename;
        input integer nwords;
        begin
            for (i = 0; i < `MLKEM1024_PK_WORDS; i = i + 1)
                pk_mem[i] = 32'd0;
            fd = $fopen(filename, "r");
            if (fd == 0) begin
                $display("ENCAPS_ONCE_LOAD_PK_FAIL file=%0s", filename);
                mismatches = mismatches + 1;
            end else begin
                byte_count = 0;
                word_idx = 0;
                tmp_word = 32'd0;
                hi_nib = -1;
                while (!$feof(fd) && byte_count < nwords * 4) begin
                    c = $fgetc(fd);
                    nib = hex_nibble(c);
                    if (nib >= 0) begin
                        if (hi_nib < 0) begin
                            hi_nib = nib;
                        end else begin
                            tmp_byte = ((hi_nib & 15) << 4) | (nib & 15);
                            case (byte_count % 4)
                                0: tmp_word[7:0] = tmp_byte;
                                1: tmp_word[15:8] = tmp_byte;
                                2: tmp_word[23:16] = tmp_byte;
                                default: begin
                                    tmp_word[31:24] = tmp_byte;
                                    pk_mem[word_idx] = tmp_word;
                                    word_idx = word_idx + 1;
                                    tmp_word = 32'd0;
                                end
                            endcase
                            byte_count = byte_count + 1;
                            hi_nib = -1;
                        end
                    end
                end
                $fclose(fd);
                if (byte_count != nwords * 4) begin
                    $display("ENCAPS_ONCE_PK_SIZE_MISMATCH file=%0s bytes=%0d expected=%0d", filename, byte_count, nwords * 4);
                    mismatches = mismatches + 1;
                end else begin
                    $display("ENCAPS_ONCE_LOADED_PK file=%0s words=%0d bytes=%0d", filename, nwords, nwords * 4);
                end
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
        input integer is_ss;
        begin
            fd = $fopen(filename, "w");
            if (fd == 0) begin
                $display("ERROR: cannot open %0s", filename);
                mismatches = mismatches + 1;
            end else begin
                for (i = 0; i < nwords; i = i + 1) begin
                    if (is_ss)
                        $fwrite(fd, "%02x%02x%02x%02x", ss_mem[i][7:0], ss_mem[i][15:8], ss_mem[i][23:16], ss_mem[i][31:24]);
                    else
                        $fwrite(fd, "%02x%02x%02x%02x", ct_mem[i][7:0], ct_mem[i][15:8], ct_mem[i][23:16], ct_mem[i][31:24]);
                    if (((i + 1) % 8) == 0 || (i + 1) == nwords)
                        $fwrite(fd, "\n");
                end
                $fclose(fd);
                $display("ENCAPS_ONCE_WROTE file=%0s words=%0d bytes=%0d", filename, nwords, nwords * 4);
            end
        end
    endtask

    task write_outputs;
        begin
            $sformat(ct_filename, "%0s/Encap_ct_%0s_once.txt", OUT_DIR, alg_para_name(cur_fam, cur_alg_para));
            $sformat(ss_filename, "%0s/Encap_ss_%0s_once.txt", OUT_DIR, alg_para_name(cur_fam, cur_alg_para));
            $sformat(ct_kat_filename, "%0s/Encap_ct_%0s_KAT.txt", KAT_DIR, alg_para_name(cur_fam, cur_alg_para));
            $sformat(ss_kat_filename, "%0s/Encap_ss_%0s_KAT.txt", KAT_DIR, alg_para_name(cur_fam, cur_alg_para));
            write_hex_words(ct_filename, expected_ct_words, 0);
            write_hex_words(ss_filename, expected_ss_words, 1);
            compare_hex_file(ct_filename, ct_kat_filename, "ct");
            compare_hex_file(ss_filename, ss_kat_filename, "ss");
        end
    endtask

    task run_encaps_one;
        input integer family;
        input integer ALG_PARA;
        begin
            cur_fam = family;
            cur_alg_para = ALG_PARA;
            expected_pk_words = alg_para_pk_words(family, ALG_PARA);
            expected_ct_words = alg_para_ct_words(family, ALG_PARA);
            expected_ss_words = 8;
            pk_feed = 0;
            coins_feed = 0;
            ct_count = 0;
            ss_count = 0;
            cycles = 0;
            mismatches = 0;

            if (expected_pk_words == 0 || expected_ct_words == 0) begin
                $display("ENCAPS_ONCE_BAD_CONFIG family=%0s ALG_PARA=%0d", family_name(family), ALG_PARA);
                total_tests = total_tests + 1;
            end else begin
                $sformat(pk_filename, "%0s/KeyGen_pk_%0s_once.txt", OUT_DIR, alg_para_name(family, ALG_PARA));
                load_pk_file(pk_filename, expected_pk_words);

                algorithm <= family[0];
                alg_para_r <= ALG_PARA[2:0];
                do_reset();

                $display("ENCAPS_ONCE_START family=%0s ALG_PARA=%0d pk_words=%0d ct_words=%0d ss_words=%0d",
                         family_name(cur_fam), cur_alg_para, expected_pk_words, expected_ct_words, expected_ss_words);
                @(negedge clk);
                mode <= 2'd1;
                start <= 1'b1;
                @(negedge clk);
                start <= 1'b0;

                while (!done && cycles < 5000000) begin
                    @(posedge clk);
                    cycles = cycles + 1;
                end

                if (cycles >= 5000000) begin
                    $display("ENCAPS_ONCE_TIMEOUT family=%0s ALG_PARA=%0d busy=%0d", family_name(cur_fam), cur_alg_para, busy);
                    mismatches = mismatches + 1;
                end

                repeat (4) @(posedge clk);

`ifdef ENCAPS_AIGIS_DEBUG
                if (cur_fam == FAMILY_AIGIS) begin
                    for (i = 0; i < 8; i = i + 1) begin
                        $display("AIGIS_DEBUG ALG_PARA=%0d kind=hm idx=%0d word=%08x", cur_alg_para, i, dut.encap_core_i.aigis_m_words[i]);
                        $display("AIGIS_DEBUG ALG_PARA=%0d kind=hpk idx=%0d word=%08x", cur_alg_para, i, dut.encap_core_i.aigis_hpk_words[i]);
                        $display("AIGIS_DEBUG ALG_PARA=%0d kind=kr idx=%0d word=%08x", cur_alg_para, i, dut.encap_core_i.aigis_kr_words[i]);
                    end
                end
`endif

                if (pk_feed != expected_pk_words || coins_feed != 8 || ct_count != expected_ct_words || ss_count != expected_ss_words) begin
                    $display("ENCAPS_ONCE_COUNT_MISMATCH family=%0s ALG_PARA=%0d pk=%0d/%0d m=%0d/8 ct=%0d/%0d ss=%0d/%0d",
                             family_name(cur_fam), cur_alg_para, pk_feed, expected_pk_words, coins_feed,
                             ct_count, expected_ct_words, ss_count, expected_ss_words);
                    mismatches = mismatches + 1;
                end

                write_outputs();
                total_tests = total_tests + 1;
                if (mismatches == 0) begin
                    pass_tests = pass_tests + 1;
                    $display("ENCAPS_ONCE_RESULT family=%0s ALG_PARA=%0d result=PASS cycles=%0d ct_words=%0d ss_words=%0d",
                             family_name(cur_fam), cur_alg_para, cycles, expected_ct_words, expected_ss_words);
                end else begin
                    $display("ENCAPS_ONCE_RESULT family=%0s ALG_PARA=%0d result=FAIL cycles=%0d mismatches=%0d",
                             family_name(cur_fam), cur_alg_para, cycles, mismatches);
                end
            end
        end
    endtask

    always @(negedge clk) begin
        valid_i <= 1'b0;
        data_i <= 32'd0;
        if (!rst && ready_i && pk_feed < expected_pk_words) begin
            valid_i <= 1'b1;
            data_i <= pk_mem[pk_feed];
            pk_feed = pk_feed + 1;
        end else if (!rst && ready_i && coins_feed < 8) begin
            valid_i <= 1'b1;
            data_i <= coins_mem[coins_feed];
            coins_feed = coins_feed + 1;
        end
    end

    always @(posedge clk) begin
        #1;
        if (!rst && valid_o) begin
            if (has_x32(data_o)) begin
                $display("ENCAPS_ONCE_OUT_X family=%0s ALG_PARA=%0d word=%08x",
                         family_name(cur_fam), cur_alg_para, data_o);
                mismatches = mismatches + 1;
            end

            if (ct_count < expected_ct_words) begin
                if (ct_count < `MLKEM1024_CT_WORDS)
                    ct_mem[ct_count] <= data_o;
                ct_count = ct_count + 1;
            end else if (ss_count < expected_ss_words) begin
                if (ss_count < 8)
                    ss_mem[ss_count] <= data_o;
                ss_count = ss_count + 1;
            end else begin
                $display("ENCAPS_ONCE_EXTRA_OUT family=%0s ALG_PARA=%0d word=%08x",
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

        init_message();
        total_tests = 0;
        pass_tests = 0;

        if (run_all_cfg != 0) begin
            run_encaps_one(FAMILY_MLKEM, `MLKEM512);
            run_encaps_one(FAMILY_MLKEM, `MLKEM768);
            run_encaps_one(FAMILY_MLKEM, `MLKEM1024);
            run_encaps_one(FAMILY_AIGIS, `AIGIS_ENC1);
            run_encaps_one(FAMILY_AIGIS, `AIGIS_ENC2);
            run_encaps_one(FAMILY_AIGIS, `AIGIS_ENC3);
            run_encaps_one(FAMILY_AIGIS, `AIGIS_ENC4);
        end else begin
            if (!(algorithm_cfg == FAMILY_MLKEM || algorithm_cfg == FAMILY_AIGIS))
                $fatal(1, "ALGORITHM must be 0(MLKEM) or 1(AIGIS), got %0d", algorithm_cfg);
            run_encaps_one(algorithm_cfg, alg_para_cfg);
        end

        $display("ENCAPS_ONCE_SUMMARY total=%0d pass=%0d", total_tests, pass_tests);
        if (total_tests == pass_tests)
            $display("ENCAPS_ONCE_ALL_PASS");
        else
            $display("ENCAPS_ONCE_ALL_FAIL");
        $finish;
    end
endmodule














