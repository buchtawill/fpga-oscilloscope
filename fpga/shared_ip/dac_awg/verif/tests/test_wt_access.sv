// test_wt_access: wavetable CPU access: WT_ADDR auto-increments after each WT_DATA read
// and write, wraps at the table depth (upper WT_ADDR bits are ignored for the access),
// random-address read back of random data, reads return the entry in [15:0] and 0 above.
class test_wt_access extends test_base;
    function new(env e);
        super.new(e);
        name = "test_wt_access";
        timeout_us = 20000;
    endfunction

    virtual task run();
        logic [31:0] v;
        int n = 1 << e.wt_depth_log2;
        load_random_wt(0);
        e.rd(A_WT_ADDR, v); check(v == 0, $sformatf("WT_ADDR after a full load %0d (wrap)", v));
        info("sequential read back");
        for (int i = 0; i < n; i++) begin
            e.rd(A_WT_DATA, v);
            check(v == {16'h0, e.wt[i]}, $sformatf("WT[%0d] read %h expected %h", i, v, e.wt[i]));
        end
        info("random access");
        repeat (300) begin
            int a = $urandom_range(n - 1);
            logic [15:0] d = $urandom();
            e.wr(A_WT_ADDR, a | ($urandom_range(15) << e.wt_depth_log2));   // upper bits ignored
            if ($urandom_range(1)) begin
                e.wr(A_WT_DATA, {$urandom(), d} & 32'hFFFF_FFFF);           // upper data bits ignored
                e.wt[a] = d;
            end else begin
                e.rd(A_WT_DATA, v);
                check(v == {16'h0, e.wt[a]}, $sformatf("WT[%0d] read %h expected %h", a, v, e.wt[a]));
            end
            e.rd(A_WT_ADDR, v);
            check(v == (a + 1) % n, $sformatf("WT_ADDR %0d after access at %0d", v, a));
        end
        // everything still in place
        e.wr(A_WT_ADDR, 0);
        for (int i = 0; i < n; i += 37) begin
            e.wr(A_WT_ADDR, i);
            e.rd(A_WT_DATA, v);
            check(v == {16'h0, e.wt[i]}, $sformatf("final WT[%0d] read %h expected %h", i, v, e.wt[i]));
        end
    endtask
endclass
