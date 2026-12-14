// MT6-002. Exercise the actual RTL with an independent queue-order oracle.
#include "Vmt6_io.h"
#include "verilated_cov.h"
#include <array>
#include <cstdio>
#include <cstdlib>
#include <random>

int main(int argc,char** argv) {
    if (argc!=3) return 2;
    const unsigned seed=std::strtoul(argv[1],nullptr,10);
    std::mt19937 rng(seed);
    Vmt6_io dut;
    std::array<unsigned,4> tokens{};
    unsigned elapsed=0,head=0,claim=0,meta=0,sync=0,grants=0;
    bool status=false;
    auto check=[&](bool pass) {
        if (!pass) {
            std::fprintf(stderr,"seed=%u step=%u op=%u pins=%u\n",
                         seed,elapsed,dut.operand,unsigned(dut.pins));
            std::abort();
        }
    };
    auto edge=[&] {
        dut.clk=0; dut.eval();
        dut.clk=1; dut.eval();
        dut.clk=0; dut.eval();
    };
    dut.rst_n=0;
    dut.accept=dut.kill=dut.command=dut.pins=0;
    edge();
    dut.rst_n=1;
    auto step=[&](unsigned op,unsigned pins,bool issue,bool accept,bool killed) {
        ++elapsed;
        dut.command=issue;
        dut.operand=op;
        dut.pins=pins;
        dut.kill=killed;
        dut.accept=accept;
        dut.eval();
        check(dut.pending==(sync!=0));
        unsigned chosen=head;
        if (sync) {
            while (!(sync & (1u<<chosen))) chosen=(chosen+1)%4;
            check(dut.selected==chosen);
        }
        if (!killed) {
            if (accept) {
                check(sync!=0);
                ++grants;
                claim=chosen;
                head=(claim+1)%4;
            }
            if (issue) {
                auto& value=tokens[op%4];
                const int next=int(value)+(op>=4 ? 1 : -1);
                status=op<8 && next>=0 && next<=255;
                if (status) value=unsigned(next);
            }
            sync=meta;
            meta=pins;
        }
        edge();
        check(dut.success==status && dut.claimed==claim);
    };
    // Held contention must rotate even across simultaneous counter updates.
    for (unsigned i=0;i<260;++i) step(4,15,true,i>=2,false);
    for (unsigned i=0;i<260;++i) step(0,15,true,true,false);
    for (unsigned i=0;i<100000;++i) {
        const unsigned op=rng()%10 ? rng()%8 : rng()|8u;
        const unsigned pins=rng()%16;
        const bool issue=rng()%5!=0,accept=sync && rng()%2,kill=rng()%13==0;
        step(op,pins,issue,accept,kill);
    }
    // Drain through empty to reveal latent count corruption on rejected ops.
    for (unsigned i=0;i<4;++i)
        for (unsigned j=0;j<256;++j) step(i,0,true,false,false);
    dut.final();
    VerilatedCov::write(argv[2]);
    std::printf("MT6 IO PASS seed=%u steps=%u claims=%u\n",seed,elapsed,grants);
}
