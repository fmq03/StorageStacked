// One 64-byte line, two 256-bit beats. Exercise the HIF pins directly.
module tb_flit2hif;
    import aou_pkg::*;
    logic clk, rst_n, link_up, protocol_error;
    bridge_fault_t protocol_error_code;
    logic flit_tx_valid, flit_tx_ready, flit_rx_valid, flit_rx_ready;
    flit_t flit_tx_data, flit_rx_data;

    logic hif_cmd_valid, hif_cmd_autopre;
    logic [1:0] hif_cmd_type, hif_cmd_pri, hif_cmd_length;
    logic [39:0] hif_cmd_addr;
    logic [52:0] hif_cmd_token, hif_rdata_token;
    logic [18:0] hif_cmd_wdata_ptr, hif_wdata_ptr;
    logic [10:0] hif_cmd_latency;
    logic hif_wdata_valid, hif_wdata_end;
    logic [255:0] hif_wdata, hif_rdata;
    logic [31:0] hif_wdata_mask;
    logic hif_go2critical_lpr, hif_go2critical_hpr, hif_go2critical_wr;
    bit hif_wdata_ptr_valid, hif_cmd_stall, hif_wdata_stall;
    bit hif_lpr_credit, hif_wr_credit, hif_rdata_valid, hif_rdata_end;

    aou_peer #(.HOST(1)) peer (.*);
    flit2hif_target dut (
        .hif_hpr_credit('0), .hif_wrecc_credit('0), .hif_rdata_uncorr_ecc_err('0),
        .hif_rdata_addr_err('0), .hif_rdata_crc_err('0), .hif_wdata_ptr_addr_err('0), .*
    );
    ax_t req;
    logic [255:0] data[2], line[2], expected[2];
    localparam logic [31:0] MASK[2] = '{32'hffff_ffff, 32'h5a0f_89b6};
    int commands = 0, beats = 0;
    assert property (@(posedge clk) disable iff (!rst_n)
        hif_cmd_valid && hif_cmd_stall |=> hif_cmd_valid && $stable({hif_cmd_type, hif_cmd_addr,
            hif_cmd_pri, hif_cmd_token, hif_cmd_length, hif_cmd_wdata_ptr, hif_cmd_autopre, hif_cmd_latency}));
    assert property (@(posedge clk) disable iff (!rst_n)
        hif_wdata_valid && hif_wdata_stall |=> hif_wdata_valid && $stable({hif_wdata, hif_wdata_mask, hif_wdata_end}));
    always @(posedge clk) if (rst_n) begin
        if (hif_cmd_valid && !hif_cmd_stall) commands <= commands + 1;
        if (hif_wdata_valid && !hif_wdata_stall) beats <= beats + 1;
    end

    task automatic accept_cmd(input logic [1:0] kind);
        do @(posedge clk); while (!hif_cmd_valid);
        @(negedge clk);
        hif_cmd_stall = 0;
        @(posedge clk);
        if (!hif_cmd_valid || hif_cmd_type !== kind || hif_cmd_addr !== req.addr / 4 ||
            hif_cmd_length !== 0 || hif_cmd_pri !== 0)
            $fatal(1, "Bad HIF command type=%h addr=%h", hif_cmd_type, hif_cmd_addr);
        if (kind == 0) hif_wdata_ptr = hif_cmd_wdata_ptr;
        else hif_rdata_token = hif_cmd_token;
        @(negedge clk);
        hif_cmd_stall = 1;
    endtask

    initial begin
        req = '{id:10'h337, addr:64'h1240, user:16'h9876, size:3'd5, len:1, default:'0};
        hif_cmd_stall = 1;
        hif_wdata_stall = 1;
        wait (link_up);
        peer.send(K_WREQ, make_req(req, 1, 0));
        for (int i = 0; i < 2; i++) begin
            line[i] = {32{8'ha5}};
            for (int j = 0; j < 32; j++) begin
                data[i][8*j +: 8] = 8'(32*i + j);
                expected[i][8*j +: 8] = MASK[i][j] ? data[i][8*j +: 8] : 8'ha5;
            end
            peer.send(K_WDATA, make_wdata(MAX_DATA_W'(data[i]), MAX_STRB_W'(MASK[i]), 0, 0, 5, 0));
        end
        accept_cmd(0);
        repeat (2) @(negedge clk);
        hif_wdata_ptr_valid = 1;
        @(negedge clk);
        hif_wdata_ptr_valid = 0;
        do @(posedge clk); while (!hif_wdata_valid);
        @(negedge clk);
        hif_wdata_stall = 0;
        for (int i = 0; i < 2; i++) begin
            do @(posedge clk); while (!hif_wdata_valid);
            if (hif_wdata_mask !== MASK[i] || hif_wdata_end !== (i == 1))
                $fatal(1, "Bad HIF write mask/end at beat %0d", i);
            for (int j = 0; j < 32; j++) if (hif_wdata_mask[j])
                line[i][8*j +: 8] = hif_wdata[8*j +: 8];
            if (line[i] !== expected[i]) $fatal(1, "Bad HIF write bytes at beat %0d", i);
        end
        @(negedge clk);
        hif_wr_credit = 1;
        @(negedge clk);
        hif_wr_credit = 0;
        peer.check_msg(K_WRESP, make_b(req.id, req.user, 0, 0));

        peer.send(K_RREQ, make_req(req, 0, 0));
        accept_cmd(1);
        repeat (2) @(negedge clk);
        for (int i = 0; i < 2; i++) begin
            hif_lpr_credit = (i == 0);
            hif_rdata_valid = 1;
            hif_rdata_end = (i == 1);
            hif_rdata = line[i];
            @(negedge clk);
        end
        hif_rdata_valid = 0;
        hif_rdata_end = 0;
        for (int i = 0; i < 2; i++)
            peer.check_msg(K_RDATA, make_rdata(MAX_DATA_W'(expected[i]), req.id, req.user, 0, i == 1, 0, 5, 0));
        peer.check_drained();
        if (commands != 2 || beats != 2 || hif_cmd_valid || hif_wdata_valid)
            $fatal(1, "Unexpected HIF transfer counts commands=%0d beats=%0d", commands, beats);
        $display("FLIT2HIF PASS 64B masked roundtrip, commands=%0d write beats=%0d, WRESP and both RDATA checked", commands, beats);
        $finish;
    end
endmodule
