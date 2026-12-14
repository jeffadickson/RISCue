// PLAIN single-hart experiment. Commands retire one at a time in bank zero.
// All deadlines are absolute NexRT ticks. Forward steps fit the signed half range.
module mt4_ready #(
    parameter int unsigned BANKS=4,
    localparam int unsigned SLOTS=BANKS-1
) (
    input logic clk, rst_n, write, kill, pending,
    input logic [11:0] addr,
    input logic [31:0] value,
    input logic [$clog2(BANKS+2)-1:0] owner,
    input logic [SLOTS-1:0] seeded,
    input logic [SLOTS-1:0] grant,
    output logic [SLOTS-1:0] sleepers,
    output logic [SLOTS-1:0] ready,
    output logic [SLOTS-1:0] waiting,
    output logic initialized, invalid
);
    logic [SLOTS-1:0] sleeping;
    // External-event waiters never receive a semaphore token.
    assign sleepers=sleeping & ~waiting;
    logic [31:0] deadline[0:SLOTS-1];
    logic [31:0] now;
    wire [31:0] delta=value-now;
    wire [SLOTS-1:0] target=SLOTS'(32'b1 << (32'(owner)-1));
    localparam logic [11:0] INIT=12'h7ca, SLEEP=12'h7cb, FINISH=12'h7cc,
        TICK=12'h7cd, SIGNAL=12'h7cf, WAIT_IRQ=12'h7d0;

    always_comb begin
        invalid=0;
        if (write) begin
            invalid=pending || (!initialized && addr!=INIT);
            case (addr)
                INIT: invalid |= initialized || value!=32'(seeded) || value==0;
                SLEEP,WAIT_IRQ: invalid |= !(|(target & ready)) || delta==0 || delta[31];
                FINISH: invalid |= !(|(target & ready)) || value!=0;
                TICK: invalid |= delta[31];
                SIGNAL: invalid |= value!=0;
                default: invalid=1;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            initialized<=0;
            now<=0;
            ready<='0;
            sleeping<='0;
            waiting<='0;
            for (int i=0;i<SLOTS;i++) deadline[i]<=0;
        end else if (|grant && !kill) begin
            assert(!write && !pending && $onehot(grant) && (grant & sleepers)==grant);
            ready<=ready | grant;
            sleeping<=sleeping & ~grant;
        end else if (write && !kill && !invalid) begin
            case (addr)
                INIT: begin initialized<=1; ready<=value[SLOTS-1:0]; end
                FINISH: ready<=ready & ~target;
                SLEEP,WAIT_IRQ: begin
                    ready<=ready & ~target;
                    sleeping<=sleeping | target;
                    if (addr==WAIT_IRQ) waiting<=waiting | target;
                    for (int i=0;i<SLOTS;i++) if (target[i]) deadline[i]<=value;
                end
                TICK: begin
                    now<=value;
                    // Parallel expiry includes equality and simultaneous wraps.
                    for (int i=0;i<SLOTS;i++)
                        if (sleeping[i] && $signed(value-deadline[i])>=0) begin
                            ready[i]<=1;
                            sleeping[i]<=0;
                            waiting[i]<=0;
                        end
                end
                SIGNAL: begin
                    ready<=ready | waiting;
                    sleeping<=sleeping & ~waiting;
                    waiting<='0;
                end
                default: ;
            endcase
        end
    end
    always_ff @(posedge clk) if (rst_n) begin
        assert((ready & sleeping)=='0);
        assert((waiting & ~sleeping)=='0);
    end
endmodule
