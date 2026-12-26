// ============================================================================
// 测试用例（被 tb_top.sv 以 `include 方式包含）
//
// 每个用例是一个 task，开头的注释说明：测什么 / 怎么测 / 波形里看什么。
// 新增用例的步骤：
//   1. 仿照下面的用例写一个 task，例如 task automatic tc_my_case(); ... endtask
//   2. 把用例名加到 ALL_TESTS 列表中（运行全部用例时按列表顺序执行）
//   3. 在 run_case 的 case 语句里加一行 "tc_my_case": tc_my_case();
//   4. make -C sim sv-vcs TEST=tc_my_case 单独运行
// 地址约定：每个用例使用自己的 4KB 页（P(n) = n × 4KB），互不覆盖；控制器容量为 MEM_BYTES（默认 64KB，16 页）。
//           tc_wrap、tc_fixed 共用 P0（依次运行，参考存储记录全部写入，不影响核对）。
// 突发类型：make_txn 的第 5 个参数，BURST_INCR（默认）/ BURST_WRAP / BURST_FIXED。
// ============================================================================

localparam longint PAGE = 4096;
localparam int     FULL = $clog2(BYTES);            // 全宽传输的 SIZE（256 位总线为 5）
function automatic longint unsigned P(int n);
    return longint'(n) * PAGE;
endfunction

string ALL_TESTS [$] = '{
    "tc_single", "tc_bursts", "tc_strobe", "tc_narrow", "tc_long_burst", "tc_4k_edge",
    "tc_decerr", "tc_outstanding", "tc_same_id", "tc_backpressure", "tc_link_down", "tc_mc_stress",
    "tc_random", "tc_wrap", "tc_fixed", "tc_write_only", "tc_throughput", "tc_local_slverr", "tc_pending_fault"
};

task automatic run_case(string name);
    case (name)
        "tc_single":       tc_single();
        "tc_bursts":       tc_bursts();
        "tc_strobe":       tc_strobe();
        "tc_narrow":       tc_narrow();
        "tc_long_burst":   tc_long_burst();
        "tc_4k_edge":      tc_4k_edge();
        "tc_decerr":       tc_decerr();
        "tc_outstanding":  tc_outstanding();
        "tc_same_id":      tc_same_id();
        "tc_backpressure": tc_backpressure();
        "tc_link_down":    tc_link_down();
        "tc_mc_stress":    tc_mc_stress();
        "tc_random":       tc_random();
        "tc_wrap":         tc_wrap();
        "tc_fixed":        tc_fixed();
        "tc_write_only":   tc_write_only();
        "tc_throughput":   tc_throughput();
        "tc_local_slverr": tc_local_slverr();
        "tc_pending_fault": tc_pending_fault();
        default:           fail($sformatf("没有名为 %s 的用例", name));
    endcase
endtask

// ----------------------------------------------------------------------------
// tc_single：单拍写后读
//   测什么：最基本的一笔全宽写和一笔全宽读能否走通两端桥、链路和控制器。
//   怎么测：在 P1 写 1 拍，再读回，记分板核对数据与 RESP。
//   看波形：AW/W 握手 → soc_tx_valid（请求帧发出）→ hif_cmd_valid（写命令）→ hif_wdata_ptr_valid（控制器
//           回送写指针）→ hif_wdata_valid（写数据）→ B；读同理，看 hif_rdata_valid 与 R。
// ----------------------------------------------------------------------------
//   自检：运行时加 +CORRUPT（make sv-vcs TEST=tc_single SV_ARGS=+CORRUPT），写完后故意改错参考存储中的
//         一个字节，读回时记分板必须报“读数据错误”，用例结束时存储后门检查必须报“存储内容错误”，
//         用来确认两种检查确实生效。
task automatic tc_single();
    txn_t t = make_txn(P(1) + 2 * BYTES, 1, FULL, 1);
    axi_write(t);
    if ($test$plusargs("CORRUPT")) ref_mem[t.addr] = ~ref_byte(t.addr);
    axi_read(t);
endtask

// ----------------------------------------------------------------------------
// tc_bursts：不同长度的突发
//   测什么：2、4、16 拍，以及正好写满一个 4KB 页的突发。
//   怎么测：在 P2 依次写入并读回，每次用不同的数据种子。
//   看波形：长突发时组帧器一帧装多条 WDATA，消息跨帧（u_soc.u_transport.u_tx 的 used、spill_offset）。
// ----------------------------------------------------------------------------
task automatic tc_bursts();
    int lens [$] = '{2, 4, 16, int'(PAGE / BYTES)};
    foreach (lens[i]) begin
        txn_t t = make_txn(P(2), lens[i], FULL, 2 + i);
        axi_write(t);
        axi_read(t);
    end
endtask

// ----------------------------------------------------------------------------
// tc_strobe：写选通
//   测什么：部分选通只改写选中的字节；全零选通不改写任何字节。
//   怎么测：先全选通写，再用部分选通覆盖，读回检查新旧数据混合；再全零选通写，读回检查不变。
//   看波形：部分选通时 WDATA 消息带 WSTRB（8 粒度），全选通时为 WDATAFULL（7 粒度）；存储侧 hif_wdata_mask。
// ----------------------------------------------------------------------------
task automatic tc_strobe();
    txn_t t;
    t = make_txn(P(3), 4, FULL, 6);                     axi_write(t);
    t = make_txn(P(3), 4, FULL, 6); t.strb = STRB_PART; axi_write(t);
    axi_read(make_txn(P(3), 4, FULL, 6));
    t = make_txn(P(3), 4, FULL, 6); t.strb = STRB_ZERO; axi_write(t);
    axi_read(make_txn(P(3), 4, FULL, 6));
endtask

// ----------------------------------------------------------------------------
// tc_narrow：窄传输
//   测什么：每拍字节数小于总线宽度时，字节通道按地址轮转；存储侧把相邻窄拍合并成一行再发 HIF 命令。
//   怎么测：4 字节 × 16 拍（部分选通）；再对每种窄 SIZE 各做一笔 4 拍突发。
//   看波形：s_axi_wstrb 每拍右移 4 字节；存储侧 stage_valid（行合并）与 hif_cmd_valid 的次数少于 W 拍数。
// ----------------------------------------------------------------------------
task automatic tc_narrow();
    txn_t t = make_txn(P(4) + 4, 16, 2, 7);
    t.strb = STRB_PART;
    axi_write(t);
    axi_read(t);
    for (int s = 0; s < FULL; s++) begin
        t = make_txn(P(4) + 1024 + s * 512, 4, s, 8);
        axi_write(t);
        axi_read(t);
    end
endtask

// ----------------------------------------------------------------------------
// tc_long_burst：AXI 最长突发
//   测什么：256 拍（AxLEN = 255）的读写。
//   怎么测：SIZE = 2（每拍 4 字节，共 1KB），在 P5 写入并读回。
// ----------------------------------------------------------------------------
task automatic tc_long_burst();
    txn_t t = make_txn(P(5), 256, 2, 9);
    axi_write(t);
    axi_read(t);
endtask

// ----------------------------------------------------------------------------
// tc_4k_edge：恰好止于 4KB 边界的突发
//   测什么：突发的最后一个字节是一页的最后一个字节时，桥的边界检查不误报、切行正确。
//   怎么测：从 P7 往前 4 拍处开始写 4 拍。
// ----------------------------------------------------------------------------
task automatic tc_4k_edge();
    txn_t t = make_txn(P(7) - 4 * BYTES, 4, FULL, 10);
    axi_write(t);
    axi_read(t);
endtask

// ----------------------------------------------------------------------------
// tc_decerr：错误响应
//   测什么：(1) 在桥的窗口内、超出控制器容量的地址：控制器报 addr_err，桥回 DECERR；
//           (2) 在桥的窗口外的地址：桥直接回 DECERR，不发 HIF 命令；
//           错误响应不是协议错误，之后的正常访问不受影响。
//   怎么测：两种地址各写、读一次，期望 RESP = DECERR；最后做一次正常读写。
//   看波形：情况 (2) 时 hif_cmd_valid 不拉高，B / R 直接返回。
// ----------------------------------------------------------------------------
task automatic tc_decerr();
    txn_t t;
    t = make_txn(MEM_BYTES + 256, 2, FULL, 11);  axi_write(t);  axi_read(t);
    t = make_txn(WINDOW + 256, 2, FULL, 12);     axi_write(t);  axi_read(t);
    t = make_txn(P(1), 2, FULL, 13);             axi_write(t);  axi_read(t);
endtask

// ----------------------------------------------------------------------------
// tc_outstanding：多笔事务并发
//   测什么：多笔写与多笔读同时在途；AW、W、AR 三个通道各自推进，写数据按 AW 顺序发送。
//   怎么测：先在 P7 写好 4 段数据；然后同时发出 4 笔写（P8）和 4 笔读（P7，不同 ID），
//           等全部完成后再读回 P8。
//   看波形：AW 连续握手、W 与 AR 同时进行；u_soc 的 wr_live / rd_live（在途表）有多位为 1。
// ----------------------------------------------------------------------------
task automatic tc_outstanding();
    txn_t wr [4], rd [4];
    for (int i = 0; i < 4; i++) axi_write(make_txn(P(7) + i * 1024, 4, FULL, 20 + i));
    for (int i = 0; i < 4; i++) begin
        wr[i] = make_txn(P(8) + i * 1024, 4, FULL, 30 + i);
        rd[i] = make_txn(P(7) + i * 1024, 4, FULL, 40 + i);
    end
    fork
        for (int i = 0; i < 4; i++) send_aw(wr[i]);
        for (int i = 0; i < 4; i++) send_w(wr[i]);
        for (int i = 0; i < 4; i++) send_ar(rd[i]);
    join
    for (int i = 0; i < 4; i++) begin wait_done(wr[i]); wait_done(rd[i]); end
    for (int i = 0; i < 4; i++) axi_read(make_txn(P(8) + i * 1024, 4, FULL, 50 + i));
endtask

// ----------------------------------------------------------------------------
// tc_same_id：同 ID 保序
//   测什么：同一 ID 的多笔写、多笔读，响应按发出顺序返回（记分板按 ID 队首比对，顺序错了数据就对不上）。
//   怎么测：ID = 60，连续发 4 笔写不等 B，再连续发 4 笔读不等 R。
// ----------------------------------------------------------------------------
task automatic tc_same_id();
    txn_t t [4];
    for (int i = 0; i < 4; i++) t[i] = make_txn(P(9) + i * 1024, 4, FULL, 60);
    fork
        for (int i = 0; i < 4; i++) send_aw(t[i]);
        for (int i = 0; i < 4; i++) send_w(t[i]);
    join
    for (int i = 0; i < 4; i++) wait_done(t[i]);
    for (int i = 0; i < 4; i++) t[i] = make_txn(P(9) + i * 1024, 4, FULL, 60);
    for (int i = 0; i < 4; i++) send_ar(t[i]);
    for (int i = 0; i < 4; i++) wait_done(t[i]);
endtask

// ----------------------------------------------------------------------------
// tc_backpressure：长时间背压
//   测什么：主机不收 R、主机不收 B、控制器停顿、链路停顿时，各级缓冲逐级反压、不丢数据，解除后自动恢复。
//   怎么测：每种停顿持续数百个周期，期间发起访问；解除后核对结果。
//   看波形：r_hold = 1 时 s_axi_rvalid 保持、RDATA 不变（u_soc.r_locked = 1）；接收缓冲填满后
//           链路 credit 不再归还，存储侧停发；mc_block 时 hif_cmd_stall = 1。
// ----------------------------------------------------------------------------
task automatic tc_backpressure();
    txn_t t;
    t = make_txn(P(10), 64, 2, 70);
    axi_write(t);
    r_hold = 1;                                         // (1) 主机不收 R
    fork
        axi_read(t);
        begin repeat (300) @(posedge clk); r_hold = 0; end
    join
    b_hold = 1;                                         // (2) 主机不收 B
    fork
        axi_write(make_txn(P(10) + 1024, 8, FULL, 71));
        begin repeat (300) @(posedge clk); b_hold = 0; end
    join
    mc_block = 1;                                       // (3) 控制器停顿
    fork
        axi_read(make_txn(P(10) + 1024, 8, FULL, 72));
        begin repeat (200) @(posedge clk); mc_block = 0; end
    join
    link_stop = 1;                                      // (4) 链路停顿
    fork
        axi_read(make_txn(P(10), 64, 2, 73));
        begin repeat (200) @(posedge clk); link_stop = 0; end
    join
endtask

// ----------------------------------------------------------------------------
// tc_link_down：事务在途时 link_up 拉低（模拟链路重训练，前提是链路保留在途帧）
//   测什么：link_up 为低期间桥只暂停新的工作（不收新 AXI 请求、不收发新帧、不发新 HIF 命令），
//           已开始的握手照常完成：已呈现的 HIF 命令保持到被接收，HIF 读数据、写指针与写数据照常收发，
//           已拉高的 RVALID / BVALID 保持到握手；link_up 恢复后自动继续，不丢数据、不报错。
//   怎么测：(1) 主机不收 R 时让 RVALID 先拉高，再拉低 link_up；
//           (2) 多笔读写的 HIF 命令刚被接收时拉低 link_up，此时控制器继续返回读数据、回送写指针；
//           (3) 控制器停顿（hif_cmd_stall = 1）、命令已呈现未接收时拉低 link_up，掉链期间解除停顿，
//               该命令必须保持并被接收，之后不再发新命令。
//           每次持续 300 个周期后恢复，核对全部结果；握手与命令保持由 tb_top 中的检查负责。
//   看波形：link_up = 0 期间 hif_rdata_valid、hif_wdata_ptr_valid 仍有脉冲；(3) 中 hif_cmd_valid 保持到
//           stall 解除后被接收，随后不再拉高；s_axi_rvalid 保持为 1 直到 r_hold 解除。
// ----------------------------------------------------------------------------
task automatic tc_link_down();
    txn_t wr [4], rd [4];
    for (int i = 0; i < 4; i++) axi_write(make_txn(P(6) + i * 256, 2, FULL, 150 + i));
    // (1) RVALID 已拉高、主机未接收时掉链
    r_hold = 1;
    fork
        axi_read(make_txn(P(6), 2, FULL, 160));
        begin
            wait (s_axi_rvalid);
            @(posedge clk);
            @(negedge clk) link_up = 0;
            repeat (300) @(negedge clk);
            link_up = 1;
            repeat (20) @(negedge clk);
            r_hold = 0;
        end
    join
    // (2) HIF 命令刚发出、控制器即将返回时掉链
    for (int i = 0; i < 4; i++) begin
        wr[i] = make_txn(P(6) + 1024 + i * 256, 2, FULL, 170 + i);
        rd[i] = make_txn(P(6) + i * 256, 2, FULL, 180 + i);
    end
    fork
        for (int i = 0; i < 4; i++) send_aw(wr[i]);
        for (int i = 0; i < 4; i++) send_w(wr[i]);
        for (int i = 0; i < 4; i++) send_ar(rd[i]);
        begin
            wait (hif_cmd_valid && !hif_cmd_stall);
            @(posedge clk);
            @(negedge clk) link_up = 0;
            repeat (300) @(negedge clk);
            link_up = 1;
        end
    join
    for (int i = 0; i < 4; i++) begin wait_done(wr[i]); wait_done(rd[i]); end
    for (int i = 0; i < 4; i++) axi_read(make_txn(P(6) + 1024 + i * 256, 2, FULL, 190 + i));
    // (3) 命令已呈现、被 stall 时掉链；掉链期间解除 stall
    for (int i = 0; i < 4; i++) begin
        wr[i] = make_txn(P(6) + 2048 + i * 256, 2, FULL, 200 + i);
        rd[i] = make_txn(P(6) + 1024 + i * 256, 2, FULL, 210 + i);
    end
    mc_block = 1;
    fork
        for (int i = 0; i < 4; i++) send_aw(wr[i]);
        for (int i = 0; i < 4; i++) send_w(wr[i]);
        for (int i = 0; i < 4; i++) send_ar(rd[i]);
        begin
            wait (hif_cmd_valid && hif_cmd_stall);
            @(posedge clk);
            @(negedge clk) link_up = 0;
            repeat (20) @(negedge clk);
            mc_block = 0;
            repeat (280) @(negedge clk);
            link_up = 1;
        end
    join
    for (int i = 0; i < 4; i++) begin wait_done(wr[i]); wait_done(rd[i]); end
    for (int i = 0; i < 4; i++) axi_read(make_txn(P(6) + 2048 + i * 256, 2, FULL, 220 + i));
endtask

// ----------------------------------------------------------------------------
// tc_mc_stress：控制器乱序、交织返回
//   测什么：控制器打乱读数据返回顺序、在不同 token 间交织、随机 stall 时，读 ROB 仍按顺序还原数据。
//   怎么测：打开 mc_stress 与随机 READY，多笔读写并发；结束时打印控制器的乱序、交织次数。
//   看波形：hif_rdata_token 不按 0、1、2… 递增；u_target.rob_head 仍按顺序前进。
// ----------------------------------------------------------------------------
task automatic tc_mc_stress();
    txn_t wr [8], rd [8];
    int ooo0 = mc_stat_ooo, itl0 = mc_stat_interleave;
    mc_stress = 1;
    rand_ready = 1;
    for (int i = 0; i < 8; i++) begin
        wr[i] = make_txn(P(11) + i * 512, 4, FULL, 80 + i);
        rd[i] = make_txn(P(11) + i * 512, 4, FULL, 90 + i);
    end
    fork
        for (int i = 0; i < 8; i++) send_aw(wr[i]);
        for (int i = 0; i < 8; i++) send_w(wr[i]);
    join
    for (int i = 0; i < 8; i++) wait_done(wr[i]);
    for (int i = 0; i < 8; i++) send_ar(rd[i]);
    for (int i = 0; i < 8; i++) wait_done(rd[i]);
    mc_stress = 0;
    rand_ready = 0;
    $display("     控制器乱序返回 %0d 次、交织 %0d 次", mc_stat_ooo - ooo0, mc_stat_interleave - itl0);
endtask

// ----------------------------------------------------------------------------
// tc_random：随机合法突发
//   测什么：随机的突发类型、地址、长度、SIZE、选通组合（种子固定，可用 +SEED= 更换）。
//   怎么测：45 笔，突发类型在 INCR / WRAP / FIXED 中随机选取，每笔写后用同样的突发读回；
//           地址落在 P12、P13，INCR 不跨 4KB，WRAP 的回绕块按总字节数对齐。
// ----------------------------------------------------------------------------
task automatic tc_random();
    for (int k = 0; k < 45; k++) begin
        int size = $urandom_range(0, FULL);
        int kind = $urandom_range(0, 2);
        logic [1:0] burst = kind == 0 ? BURST_INCR : kind == 1 ? BURST_WRAP : BURST_FIXED;
        int len  = burst == BURST_WRAP ? 2 << $urandom_range(0, 3) : $urandom_range(1, 16);
        int span = len * (1 << size);
        longint unsigned off = burst == BURST_WRAP
            ? longint'($urandom_range(0, int'(PAGE) / span - 1)) * span + longint'($urandom_range(0, len - 1)) * (1 << size)
            : ($urandom_range(0, int'(PAGE) - span) >> size) << size;
        txn_t t = make_txn(P(12 + k % 2) + off, len, size, 100 + k % 8, burst);
        t.strb = strb_mode_e'($urandom_range(0, 1));
        axi_write(t);
        axi_read(make_txn(t.addr, len, size, 110 + k % 8, burst));
    end
endtask

// ----------------------------------------------------------------------------
// tc_wrap：回绕突发（WRAP）
//   测什么：2/4/8/16 拍 WRAP 的地址回绕。线上没有 BURST 字段，SoC 侧把起点不在回绕块起始处的 WRAP 拆成两条 INCR，
//           返回时合并：读只有最后一拍 RLAST，写只有一个 B。
//   怎么测：(1) 全宽，每种拍数的每个起点（含块首，此时不拆分）：WRAP 写后 WRAP 读回；每种拍数最后再用一笔
//               覆盖整个回绕块的 INCR 读回，核对数据确实落在回绕后的地址上；
//           (2) 每种窄 SIZE、部分选通；16 拍 4 字节窄 WRAP；
//           (3) 同一 ID 连续发 WRAP 与 INCR 混合的 4 笔写、4 笔读，检查响应合并与同 ID 顺序；
//           (4) 主机暂停接收 B、R 时，合并后的 B 与被屏蔽的 RLAST 保持不变（tb_top 的保持检查负责）；
//           (5) 超出控制器容量、在桥窗口外的 WRAP 各返回一个 DECERR。
//   看波形：AW 握手前 u_soc.aw_part 由 0 变 1，SoC 侧发出两条 WREQ；R 通道第一段末拍 s_axi_rlast = 0。
// ----------------------------------------------------------------------------
task automatic tc_wrap();
    txn_t t, q [$];
    int lens [4] = '{2, 4, 8, 16};
    // (1) 全宽：每种拍数、每个起点
    foreach (lens[i]) begin
        for (int k = 0; k < lens[i]; k++) begin
            t = make_txn(P(0) + k * BYTES, lens[i], FULL, 230 + i, BURST_WRAP);
            axi_write(t);
            axi_read(t);
        end
        axi_read(make_txn(P(0), lens[i], FULL, 234));
    end
    // (2) 窄传输与部分选通
    for (int s = 0; s < FULL; s++) begin
        t = make_txn(P(0) + 2048 + s * 256 + 3 * (1 << s), 4, s, 235, BURST_WRAP);
        t.strb = STRB_PART;
        axi_write(t);
        axi_read(t);
    end
    t = make_txn(P(0) + 3072 + 20, 16, 2, 236, BURST_WRAP);
    t.strb = STRB_PART;
    axi_write(t);
    axi_read(t);
    // (3) 同一 ID 混发 WRAP 与 INCR（各笔地址不重叠）
    for (int i = 0; i < 4; i++)
        q.push_back(make_txn(P(0) + i * 8 * BYTES + (i % 2 ? 0 : 3 * BYTES), 4, FULL, 237,
                             i % 2 ? BURST_INCR : BURST_WRAP));
    write_read_batch(q);
    // (4) 背压下的合并
    t = make_txn(P(0) + 2 * BYTES, 4, FULL, 238, BURST_WRAP);
    b_hold = 1;
    fork
        axi_write(t);
        begin repeat (100) @(posedge clk); b_hold = 0; end
    join
    r_hold = 1;
    fork
        axi_read(t);
        begin repeat (100) @(posedge clk); r_hold = 0; end
    join
    // (5) 错误响应
    t = make_txn(MEM_BYTES + 2 * BYTES, 4, FULL, 239, BURST_WRAP);  axi_write(t);  axi_read(t);
    t = make_txn(WINDOW + 2 * BYTES, 4, FULL, 239, BURST_WRAP);     axi_write(t);  axi_read(t);
endtask

// ----------------------------------------------------------------------------
// tc_fixed：固定地址突发（FIXED）
//   测什么：1～16 拍 FIXED 每拍访问同一地址。SoC 侧拆成每拍一条单拍 INCR，返回时合并：只有最后一拍 RLAST、只有一个 B。
//   怎么测：(1) 全宽 1/2/7/16 拍，全选通与部分选通（各拍的数据与选通图样不同）：存储中应为各拍按顺序覆盖的结果，
//               读回的每一拍都是该地址的当前内容；
//           (2) 每种窄 SIZE，部分选通；
//           (3) 同一 ID 连续发 FIXED、INCR、WRAP 混合的 4 笔写、4 笔读；
//           (4) 超出控制器容量的 FIXED 返回一个 DECERR。
//   看波形：u_soc.aw_part 从 0 数到“拍数 - 1”，期间 s_axi_awready = 0；存储侧每拍一条 HIF 命令。
// ----------------------------------------------------------------------------
task automatic tc_fixed();
    txn_t t, q [$];
    int lens [4] = '{1, 2, 7, 16};
    // (1) 全宽
    foreach (lens[i]) begin
        t = make_txn(P(0) + 2048 + i * BYTES, lens[i], FULL, 240 + i, BURST_FIXED);
        axi_write(t);
        axi_read(t);
        t = make_txn(P(0) + 2048 + i * BYTES, lens[i], FULL, 240 + i, BURST_FIXED);
        t.strb = STRB_PART;
        axi_write(t);
        axi_read(t);
    end
    // (2) 窄传输
    for (int s = 0; s < FULL; s++) begin
        t = make_txn(P(0) + 3072 + s * 128, 5, s, 244, BURST_FIXED);
        t.strb = STRB_PART;
        axi_write(t);
        axi_read(t);
    end
    // (3) 同一 ID 混发 FIXED、INCR、WRAP（各笔地址不重叠）
    q.push_back(make_txn(P(0) + 1024, 3, FULL, 245, BURST_FIXED));
    q.push_back(make_txn(P(0) + 1024 + 2 * BYTES, 2, FULL, 245));
    q.push_back(make_txn(P(0) + 1024 + 5 * BYTES, 2, FULL, 245, BURST_WRAP));
    q.push_back(make_txn(P(0) + 1024 + 6 * BYTES, 2, FULL, 245, BURST_FIXED));
    write_read_batch(q);
    // (4) 错误响应
    t = make_txn(MEM_BYTES + BYTES, 4, FULL, 246, BURST_FIXED);  axi_write(t);  axi_read(t);
endtask

// ----------------------------------------------------------------------------
// tc_write_only：只写不读
//   测什么：数据是否真的按地址、按选通写进了控制器的存储（不经过读通路）。
//   怎么测：在 P15 做全宽、窄传输、部分选通、全零选通的写，以及 4 笔不同 ID 的并发写；全程不读。
//           只有 BRESP 由 B 监视器实时核对，数据由用例结束后的存储后门检查（check_mem）核对。
//   看波形：hif_wdata_mask 与 s_axi_wstrb 对应；全零选通那笔的掩码全为 0。
// ----------------------------------------------------------------------------
task automatic tc_write_only();
    txn_t t, wr [4];
    axi_write(make_txn(P(15), 8, FULL, 15));
    t = make_txn(P(15) + 512 + 4, 16, 2, 16);  t.strb = STRB_PART;  axi_write(t);
    t = make_txn(P(15), 4, FULL, 17);          t.strb = STRB_ZERO;  axi_write(t);
    for (int i = 0; i < 4; i++) wr[i] = make_txn(P(15) + 1024 + i * 512, 4, FULL, 140 + i);
    fork
        for (int i = 0; i < 4; i++) send_aw(wr[i]);
        for (int i = 0; i < 4; i++) send_w(wr[i]);
    join
    for (int i = 0; i < 4; i++) wait_done(wr[i]);
endtask

// ----------------------------------------------------------------------------
// tc_throughput：满载吞吐
//   测什么：连续 16 拍写、连续 16 拍读时的带宽。默认 HIF 为 256 位、500MHz，上限 16 GB/s；
//           写每笔突发另有一条 WREQ 占用组帧器一拍，256 位 AXI 时上限为 16 × 16/17 = 15.06 GB/s。
//   怎么测：AW 与 W 各用一个进程连续发送 TP_N 笔；读同理。带宽按“第一个数据拍握手到最后一个数据拍握手”计算，
//           不含首笔请求的延迟与末笔的收尾，即稳态带宽，可直接与上限比较。
//           写在 HIF 写数据口统计（数据真正写入存储的速率）：AXI W 口前面有写缓冲，AXI 端快于 HIF 时（512、1024 位）
//           W 会先以超过上限的速率灌满缓冲，在 W 口统计会偏高。读在 AXI R 口统计，即主机实际收到数据的速率。
// ----------------------------------------------------------------------------
localparam int TP_N = 32, TP_LEN = 16;

// 统计一个方向的数据拍：第一拍与最后一拍握手的周期、总拍数（在后台运行，由调用者停止）
//   写：HIF 写数据口（hif_wdata_valid && !hif_wdata_stall），每拍 HIF_W/8 字节
//   读：AXI R 口（s_axi_rvalid && s_axi_rready），每拍 BYTES 字节
longint tp_first, tp_last;
int     tp_beats;
task automatic count_beats(bit is_write);
    tp_first = 0; tp_last = 0; tp_beats = 0;
    forever begin
        @(posedge clk);
        if (is_write ? (hif_wdata_valid && !hif_wdata_stall) : (s_axi_rvalid && s_axi_rready)) begin
            if (tp_beats == 0) tp_first = cycle;
            tp_last = cycle;
            tp_beats++;
        end
    end
endtask

// N 拍之间有 N-1 个间隔：带宽 = (N-1) 拍的字节数 ÷ 首拍到末拍的时间（每周期 2ns）
function automatic void print_bw(string dir, string port, int beat_bytes);
    real gbps = real'((tp_beats - 1) * beat_bytes) / ((tp_last - tp_first) * PERIOD_NS);
    $display("     %s吞吐 %.2f GB/s（%s %0d 拍，首拍到末拍 %0d 周期）", dir, gbps, port, tp_beats, tp_last - tp_first);
endfunction

task automatic tc_throughput();
    txn_t t [TP_N];
    for (int i = 0; i < TP_N; i++) t[i] = make_txn(P(14) + (i % 4) * TP_LEN * BYTES, TP_LEN, FULL, 120 + i % 8);
    fork : wr_count
        count_beats(1);
    join_none
    fork
        for (int i = 0; i < TP_N; i++) send_aw(t[i]);
        for (int i = 0; i < TP_N; i++) send_w(t[i]);
    join
    for (int i = 0; i < TP_N; i++) wait_done(t[i]);
    disable wr_count;
    print_bw("写", "HIF 写数据口", HIF_W / 8);

    for (int i = 0; i < TP_N; i++) t[i] = make_txn(P(14) + (i % 4) * TP_LEN * BYTES, TP_LEN, FULL, 130 + i % 8);
    fork : rd_count
        count_beats(0);
    join_none
    for (int i = 0; i < TP_N; i++) send_ar(t[i]);
    for (int i = 0; i < TP_N; i++) wait_done(t[i]);
    disable rd_count;
    print_bw("读", "AXI R 口", BYTES);
endtask

// R、B同时被主机背压时向SoC侧注入一帧非法PH。单拍读先收R，两拍读先收B。
// 共用的握手监视器逐拍检查VALID和全部响应字段，记分板核对被接收的数据和响应。
task automatic tc_pending_fault();
    for (int beats = 1; beats <= 2; beats++) begin
        txn_t rd = make_txn(P(0), beats, FULL, 40);
        txn_t wr = make_txn(P(0) + 1024, 1, FULL, 41);
        int r_before, b_before;
        axi_write(rd);   // 为读响应准备可辨认的数据。
        @(negedge clk);
        r_before = n_rbeat;
        b_before = n_wr;
        r_hold = 1;
        b_hold = 1;
        send_ar(rd);
        send_aw(wr);
        send_w(wr);
        repeat (20000) begin
            @(negedge clk);
            if (s_axi_rvalid && s_axi_bvalid && !s_axi_rready && !s_axi_bready && !rev_full) break;
        end
        if (!(s_axi_rvalid && s_axi_bvalid && !s_axi_rready && !s_axi_bready && !rev_full))
            $fatal(1, "未等到R、B同时等待握手和反向FIFO可写");
        if (s_axi_rlast !== (beats == 1) || soc_error !== 1'b0)
            $fatal(1, "注入前的读响应或SoC错误状态不符");

        expect_bad_ph = 1;
        inject_bad_ph = 1;
        @(negedge clk);
        inject_bad_ph = 0;
        repeat (100) begin
            if (soc_error) break;
            @(negedge clk);
        end
        if (soc_error !== 1'b1 || soc_error_code !== {2'b00, ERR_FORMAT})
            $fatal(1, "注入坏帧后应报告SoC格式错误，实际为%h", soc_error_code);
        repeat (4) @(negedge clk);
        if ({s_axi_rvalid, s_axi_bvalid} !== 2'b11) fail("故障后已给出的响应未保持");

        // READY由平台在上升沿更新，隔一个上升沿后才完成相应握手。
        r_hold = beats != 1;
        b_hold = beats == 1;
        repeat (2) @(negedge clk);
        if (s_axi_rvalid !== r_hold || s_axi_bvalid !== b_hold ||
            n_rbeat != r_before + int'(beats == 1) || n_wr != b_before + int'(beats == 2))
            fail("第一路握手后，另一路响应应继续等待");
        r_hold = 0;
        b_hold = 0;
        repeat (4) @(negedge clk);
        if ({s_axi_rvalid, s_axi_bvalid} !== 2'b00 || n_rbeat != r_before + 1 || n_wr != b_before + 1 ||
            soc_error !== 1'b1 || soc_error_code !== {2'b00, ERR_FORMAT})
            fail("两路应各握手一次，停机期间不得发布新响应");

        check_mem();
        // 复位取消两拍读尚未给出的第二拍，同时清空控制器模型及其参考存储。
        if (beats == 2) begin
            rd_exp.delete(rd.id);
            rd_beat.delete(rd.id);
        end
        ref_mem.delete();
        reset_dut();
        @(negedge clk);
        expect_bad_ph = 0;
        if (soc_error !== 1'b0 || soc_error_code !== '0) fail("复位未清除SoC错误记录");
    end
endtask

// 本地读、写各占一个位置。逐路释放主机背压，检查第二笔请求的接受时机。
task automatic tc_local_slverr();
    txn_t good = make_txn(P(1), 2, FULL, 40);
    txn_t bad = make_txn(P(1)+1, 4, 2, 40);
    txn_t tail = make_txn(P(1)+4095, 1, 2, 41);
    txn_t first_r = renew(bad), second_r = renew(tail);
    txn_t mix[$];
    axi_write(good);
    @(negedge clk);
    r_hold = 1;
    b_hold = 1;
    send_ar(first_r);
    send_aw(bad);
    repeat (6) @(negedge clk);
    if (s_axi_bvalid) fail("未收写数据便给出本地B");
    send_w(bad);
    repeat (128) begin
        @(negedge clk);
        if (s_axi_rvalid && s_axi_bvalid) break;
    end
    if (!(s_axi_rvalid && s_axi_bvalid)) $fatal(1, "未收到本地R和B");
    // 另一个ID的正常地址在本地响应被背压时仍可握手。
    begin
        txn_t other_w = make_txn(P(2), 1, FULL, 42);
        txn_t other_r = make_txn(P(3), 1, FULL, 42);
        send_aw(other_w); send_w(other_w); send_ar(other_r);
        repeat (16) @(negedge clk);
        if (aw_q.size() || ar_q.size() || w_q.size()) fail("本地响应阻塞了其他ID的正常访问");
    end
    send_ar(second_r); send_aw(tail); send_w(tail);
    repeat (6) @(negedge clk);
    if (!(s_axi_arvalid && !s_axi_arready && s_axi_awvalid && !s_axi_awready))
        fail("第二笔错误地址应等待同方向的本地响应完成");
    r_hold = 0;
    wait_done(second_r);
    @(negedge clk);
    if (!s_axi_awvalid || s_axi_awready) fail("读完成不应释放写位置");
    b_hold = 0;
    wait_done(tail);
    axi_read(good);
    mix.push_back(renew(good));
    mix.push_back(renew(bad));
    mix.push_back(renew(good));
    write_read_batch(mix);
    axi_read(make_txn(P(3)+1, 256, 2, 43));
endtask
