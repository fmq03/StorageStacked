module tb_axi2flit;
    import aou_pkg::*;
    logic clk, rst_n, link_up, protocol_error;
    bridge_fault_t protocol_error_code;
    logic flit_tx_valid, flit_tx_ready, flit_rx_valid, flit_rx_ready;
    flit_t flit_tx_data, flit_rx_data;
    bit aw, w, ar, b_ready, r_ready;
    logic aw_ready, w_ready, ar_ready, b, r, last;
    logic [9:0] bid, rid;
    logic [15:0] buser, ruser;
    logic [1:0] bresp, rresp;
    logic [255:0] rdata;
    localparam logic [255:0] DATA = 256'h00112233445566778899aabbccddeeff_fedcba98765432100123456789abcdef;
    localparam logic [31:0] MASK = 32'hf07c_5a81;
    ax_t req;

    aou_peer peer (.*);
    axi2flit_soc dut (
        .s_axi_awvalid(aw), .s_axi_awready(aw_ready), .s_axi_awaddr(req.addr), .s_axi_awid(req.id),
        .s_axi_awlen('0), .s_axi_awsize(3'd5), .s_axi_awburst(2'b01), .s_axi_awprot('0),
        .s_axi_awcache('0), .s_axi_awqos('0), .s_axi_awlock(1'b0), .s_axi_awuser(req.user),
        .s_axi_wvalid(w), .s_axi_wready(w_ready), .s_axi_wdata(DATA), .s_axi_wstrb(MASK),
        .s_axi_wlast(1'b1), .s_axi_wuser(16'hbb77),
        .s_axi_arvalid(ar), .s_axi_arready(ar_ready), .s_axi_araddr(req.addr), .s_axi_arid(req.id),
        .s_axi_arlen('0), .s_axi_arsize(3'd5), .s_axi_arburst(2'b01), .s_axi_arprot('0),
        .s_axi_arcache('0), .s_axi_arqos('0), .s_axi_arlock(1'b0), .s_axi_aruser(req.user),
        .s_axi_bvalid(b), .s_axi_bready(b_ready), .s_axi_bid(bid), .s_axi_bresp(bresp), .s_axi_buser(buser),
        .s_axi_rvalid(r), .s_axi_rready(r_ready), .s_axi_rid(rid), .s_axi_rresp(rresp),
        .s_axi_ruser(ruser), .s_axi_rlast(last), .s_axi_rdata(rdata), .*
    );

    assert property (@(posedge clk) disable iff (!rst_n)
        b && !b_ready |=> b && $stable({bid, buser, bresp}));
    assert property (@(posedge clk) disable iff (!rst_n)
        r && !r_ready |=> r && $stable({rid, ruser, rresp, rdata, last}));

    task automatic read_req(input bit misaligned);
        @(negedge clk);
        req.addr[0] = misaligned;
        ar = 1;
        do @(posedge clk); while (!ar_ready);
        @(negedge clk);
        ar = 0;
        if (!misaligned) begin
            peer.check_msg(K_RREQ, make_req(req, 0, 0));
            peer.send(K_RDATA, make_rdata(MAX_DATA_W'(~DATA), req.id, req.user, 0, 1, 0, 5, 0));
        end
        do @(posedge clk); while (!r);
        @(negedge clk);
        r_ready = 1;
        @(posedge clk);
        if (!r || !last || rid !== req.id || ruser !== req.user ||
            rresp !== (misaligned ? 2'b10 : 2'b00) || (!misaligned && rdata !== ~DATA))
            $fatal(1, "Bad AXI R response id=%h resp=%h data=%h", rid, rresp, rdata);
        @(negedge clk);
        r_ready = 0;
    endtask

    task automatic write_req(input bit misaligned);
        @(negedge clk);
        req.addr[0] = misaligned;
        aw = 1;
        do @(posedge clk); while (!aw_ready);
        @(negedge clk);
        aw = 0;
        w = 1;
        do @(posedge clk); while (!w_ready);
        @(negedge clk);
        w = 0;
        if (!misaligned) begin
            peer.check_msg(K_WREQ, make_req(req, 1, 0));
            peer.check_msg(K_WDATA, make_wdata(MAX_DATA_W'(DATA), MAX_STRB_W'(MASK), 16'hbb77, 0, 5, 0));
            peer.send(K_WRESP, make_b(req.id, req.user, 0, 0));
        end
        do @(posedge clk); while (!b);
        @(negedge clk);
        b_ready = 1;
        @(posedge clk);
        if (!b || bid !== req.id || buser !== req.user || bresp !== (misaligned ? 2'b10 : 2'b00))
            $fatal(1, "Bad AXI B response id=%h resp=%h", bid, bresp);
        @(negedge clk);
        b_ready = 0;
    endtask

    initial begin
        req = '{id:10'h305, addr:64'h1240, user:16'h6789, size:3'd5, default:'0};
        wait (link_up);
        write_req(0);
        read_req(0);
        write_req(1);
        read_req(1);
        peer.check_drained();
        if (r || b) $fatal(1, "Extra AXI response");
        $display("AXI2FLIT PASS 32B write mask=%h, B, 32B read, unaligned write/read local SLVERR", MASK);
        $finish;
    end
endmodule
