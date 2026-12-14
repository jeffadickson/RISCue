// MT5-001. Compare against elapsed-cycle division, including a wrap of mtime.
#include "Vmt5_clock.h"
#include "verilated_cov.h"
#include <cstdio>
#include <cstdlib>
#include <random>

int main(int argc,char** argv) {
    if (argc!=3) return 2;
    const unsigned seed=static_cast<unsigned>(std::strtoul(argv[1],nullptr,10));
    std::mt19937 rng(seed);
    Vmt5_clock dut;
    unsigned trial=0,cycle=0;
    auto check=[&](bool ok) {
        if (!ok) {
            std::fprintf(stderr,"seed=%u trial=%u cycle=%u\n",seed,trial,cycle);
            std::abort();
        }
    };
    auto edge=[&] {
        dut.clk=0; dut.eval();
        dut.clk=1; dut.eval();
        dut.clk=0; dut.eval();
    };
    for (;trial<128;++trial) {
        const uint64_t origin=UINT64_MAX-64;
        const unsigned delay=1+rng()%96;
        const unsigned period=trial ? 1+rng()%71 : 1;
        dut.arm=dut.accept=dut.kill=dut.safe=dut.rst_n=0;
        dut.mtime=origin;
        dut.first=origin+delay;
        edge();
        check(!dut.visible && !dut.pending);
        dut.rst_n=dut.arm=1;
        dut.period=0; dut.eval(); check(dut.invalid); edge();
        dut.period=period; dut.kill=1; edge();
        dut.kill=0; dut.eval(); check(!dut.invalid); edge();
        check(dut.invalid); // a second arm must fail
        dut.arm=0;
        unsigned stamp=0;
        bool pending=false;
        for (cycle=1;cycle<=1024;++cycle) {
            dut.mtime=origin+cycle;
            // Freeze publication through the wrap, then alternate masks
            // independently of interrupt acceptance or deadline phase.
            dut.safe=cycle>128 && (rng()%5==0 || cycle==1024);
            dut.accept=pending && rng()%3==0;
            const unsigned ticks=cycle<delay ? 0 : 1+(cycle-delay)/period;
            const bool release=dut.safe && ticks!=stamp;
            dut.eval();
            check(!dut.invalid && dut.stamp==ticks && dut.publish==release);
            pending=release || (pending && !dut.accept);
            if (release) stamp=ticks;
            edge();
            check(dut.visible==stamp && dut.pending==pending);
        }
    }
    dut.final();
    VerilatedCov::write(argv[2]);
    std::printf("MT5 clock PASS seed=%u cycles=%u\n",seed,trial*1024);
}
