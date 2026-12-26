// Single-RP message source and scoreboard. Use only the shared transport on
// the other side of the flit wires so each test elaborates just one endpoint.
module aou_peer #(parameter bit HOST = 0) (
    output bit clk, rst_n, link_up,
    input logic flit_tx_valid,
    output logic flit_tx_ready,
    input aou_pkg::flit_t flit_tx_data,
    output logic flit_rx_valid,
    input logic flit_rx_ready,
    output aou_pkg::flit_t flit_rx_data,
    input logic protocol_error,
    input aou_pkg::bridge_fault_t protocol_error_code
);
    import aou_pkg::*;
    logic [MSG_KIND_COUNT-1:0] tx_valid[1], tx_ready[1], rx_valid[1], rx_ready[1];
    msg_t tx_data[1][MSG_KIND_COUNT], rx_data[1][MSG_KIND_COUNT];
    logic fault;
    fault_reason_t fault_reason;
    aou_transport #(
        .RX_DEPTH0(HOST ? 0 : 24), .RX_DEPTH1(HOST ? 0 : 32),
        .RX_DEPTH2(HOST ? 0 : 36), .RX_DEPTH3(HOST ? 32 : 0), .RX_DEPTH4(HOST ? 24 : 0)
    ) transport (
        .flit_tx_valid(flit_rx_valid), .flit_tx_ready(flit_rx_ready), .flit_tx_data(flit_rx_data),
        .flit_rx_valid(flit_tx_valid), .flit_rx_ready(flit_tx_ready), .flit_rx_data(flit_tx_data), .*
    );

    always #1ns clk = !clk;
    initial begin
        tx_valid[0] = '0;
        rx_ready[0] = '0;
        repeat (4) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);
        link_up = 1;
        repeat (500) @(posedge clk);
        $fatal(1, "Endpoint timeout");
    end
    always @(posedge clk) if (rst_n && (fault || protocol_error))
        $fatal(1, "AoU fault peer=%h endpoint=%h", fault_reason, protocol_error_code);

    // Drive at falling edges, sample on the accepting rising edge.
    task automatic send(input int kind, input msg_t data);
        @(negedge clk);
        tx_data[0][kind] = data;
        tx_valid[0][kind] = 1;
        do @(posedge clk); while (!tx_ready[0][kind]);
        @(negedge clk);
        tx_valid[0][kind] = 0;
    endtask

    task automatic check_msg(input int kind, input msg_t expected);
        @(negedge clk);
        rx_ready[0][kind] = 1;
        do @(posedge clk); while (!rx_valid[0][kind]);
        if (rx_data[0][kind] !== expected)
            $fatal(1, "AoU kind %0d expected %h got %h", kind, expected, rx_data[0][kind]);
        @(negedge clk);
        rx_ready[0][kind] = 0;
    endtask

    task automatic check_drained();
        repeat (20) @(posedge clk);
        if (rx_valid[0] !== '0) $fatal(1, "Unexpected AoU messages %b", rx_valid[0]);
    endtask
endmodule
