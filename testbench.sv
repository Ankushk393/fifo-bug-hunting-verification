module testbench;

    parameter DATA_WIDTH = 8;
    parameter DEPTH      = 8;

    reg clk, rst_n;
    reg wr_en, rd_en;
    reg  [DATA_WIDTH-1:0] wr_data;
    wire [DATA_WIDTH-1:0] rd_data;
    wire full, empty;

    integer bugs_detected = 0;

    // DUT instantiation
    sync_fifo #(.DATA_WIDTH(DATA_WIDTH), .DEPTH(DEPTH)) dut (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en), .wr_data(wr_data),
        .rd_en(rd_en), .rd_data(rd_data),
        .full(full), .empty(empty)
    );

    // Clock generation
    initial clk = 0;
    always #5 clk = ~clk;

    // ---- Reference model: simple array-based queue instead of logic[$] ----
    reg [DATA_WIDTH-1:0] ref_mem [0:255];
    integer ref_head = 0;
    integer ref_tail = 0;

    task ref_push(input [DATA_WIDTH-1:0] data);
        begin
            ref_mem[ref_tail] = data;
            ref_tail = ref_tail + 1;
        end
    endtask

    task ref_pop(output [DATA_WIDTH-1:0] data);
        begin
            data = ref_mem[ref_head];
            ref_head = ref_head + 1;
        end
    endtask

    function integer ref_size;
        begin
            ref_size = ref_tail - ref_head;
        end
    endfunction

    // Push into reference model on write
    always @(posedge clk) begin
        if (rst_n && wr_en && !full) begin
            ref_push(wr_data);
        end
    end

    // Scoreboard: compare rd_data against expected, one cycle after read
    reg rd_en_d1;
    reg [DATA_WIDTH-1:0] expected_data;

    always @(posedge clk) begin
        rd_en_d1 <= rd_en && !empty;
    end

    always @(posedge clk) begin
        if (rst_n && rd_en_d1) begin
            if (ref_size() > 0) begin
                ref_pop(expected_data);
                if (rd_data !== expected_data) begin
                    $display("[SCOREBOARD MISMATCH] time=%0t expected=%0h got=%0h",
                              $time, expected_data, rd_data);
                    bugs_detected = bugs_detected + 1;
                end
            end
        end
    end

    // ---- Assertion-style checks (replacing SVA) ----
    always @(posedge clk) begin
        if (rst_n) begin
            // full and empty should never both be true
            if (full && empty) begin
                $display("[ASSERT FAIL] full and empty asserted simultaneously at time %0t", $time);
                bugs_detected = bugs_detected + 1;
            end
        end
    end

    // ---- Simple coverage counters (replacing covergroup) ----
    integer cov_full_seen        = 0;
    integer cov_empty_seen       = 0;
    integer cov_write_while_full = 0;
    integer cov_read_while_empty = 0;
    integer cov_simul_rw         = 0;

    always @(posedge clk) begin
        if (rst_n) begin
            if (full)  cov_full_seen  = cov_full_seen + 1;
            if (empty) cov_empty_seen = cov_empty_seen + 1;
            if (full && wr_en)   cov_write_while_full = cov_write_while_full + 1;
            if (empty && rd_en)  cov_read_while_empty = cov_read_while_empty + 1;
            if (wr_en && rd_en)  cov_simul_rw = cov_simul_rw + 1;
        end
    end

    // Stimulus
    integer i;
    initial begin
        rst_n   = 0;
        wr_en   = 0;
        rd_en   = 0;
        wr_data = 0;

        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        // Directed test: fill FIFO completely (and try to overfill)
        for (i = 0; i < DEPTH + 2; i = i + 1) begin
            @(posedge clk);
            wr_en   = 1;
            wr_data = $random;
            rd_en   = 0;
        end
        @(posedge clk);
        wr_en = 0;

        // Directed test: drain FIFO completely (and try to over-read)
        for (i = 0; i < DEPTH + 2; i = i + 1) begin
            @(posedge clk);
            rd_en = 1;
        end
        @(posedge clk);
        rd_en = 0;

        // Randomized test: mixed read/write
        for (i = 0; i < 500; i = i + 1) begin
            @(posedge clk);
            wr_en   = $random % 2;
            rd_en   = $random % 2;
            wr_data = $random;
        end

        @(posedge clk);
        wr_en = 0;
        rd_en = 0;

        repeat (5) @(posedge clk);

        // Report
        $display("========================================");
        $display("TEST COMPLETE");
        $display("Scoreboard mismatches / bugs detected : %0d", bugs_detected);
        $display("Cycles FIFO seen full                 : %0d", cov_full_seen);
        $display("Cycles FIFO seen empty                : %0d", cov_empty_seen);
        $display("Write attempted while full             : %0d", cov_write_while_full);
        $display("Read attempted while empty             : %0d", cov_read_while_empty);
        $display("Simultaneous read+write cycles         : %0d", cov_simul_rw);
        $display("========================================");

        $finish;
    end

    // Timeout watchdog
    initial begin
        #100000;
        $display("TIMEOUT - simulation ran too long");
        $finish;
    end

endmodule
