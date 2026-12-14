// MT6-002/003. Exercise the actual RTL with an independent queue-order oracle.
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
    dut.arm=dut.owner=dut.sleepers=0;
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
    // MT6-003. Model three application banks as independent subscriptions,
    // scanning in ring order rather than using the RTL's mask arithmetic.
    // Standalone mutation builds use the RTL default of four banks.
#ifndef IO_BANKS
#define IO_BANKS 4
#endif
    constexpr unsigned slots=IO_BANKS-1;
    static_assert(slots>=3 && slots<=31);
    std::array<int,slots> waiting;
    waiting.fill(-1);
    std::array<unsigned,4> cursor{};
    unsigned reserved=0, handoffs=0;
    dut.accept=0;
    dut.pins=0;
    auto transfer=[&](unsigned bank,unsigned op,bool arm,bool kill,unsigned expired) {
        ++elapsed;
        dut.command=!arm;
        dut.arm=arm;
        dut.owner=bank;
        dut.operand=op;
        dut.kill=kill;
        unsigned asleep=0;
        for (unsigned i=0;i<slots;++i) {
            if (expired & (1u<<i)) waiting[i]=-1;
            if (waiting[i]>=0) asleep|=1u<<i;
        }
        if (arm && bank>=1 && bank<=slots) asleep|=1u<<(bank-1);
        dut.sleepers=asleep;
        dut.eval();
        const unsigned slot=op%4;
        const bool invalid=arm && (!bank || bank>slots || op>3 ||
            waiting[bank-1]>=0 || tokens[slot]);
        check(dut.invalid_arm==invalid);
        unsigned chosen=0;
        if (!arm && op>=4 && op<8) {
            for (unsigned offset=0;offset<slots;++offset) {
                const unsigned i=(cursor[slot]+offset)%slots;
                if (waiting[i]==int(slot)) { chosen=i+1; break; }
            }
        }
        check(dut.grant==(chosen ? 1u<<(chosen-1) : 0));
        if (!kill && !invalid) {
            if (arm) waiting[bank-1]=int(slot);
            else {
                reserved=chosen ? 1u<<(chosen-1) : 0;
                if (chosen) {
                    waiting[chosen-1]=-1;
                    cursor[slot]=chosen%slots;
                    ++handoffs;
                    status=true;
                } else {
                    auto& value=tokens[slot];
                    const int next=int(value)+(op>=4 ? 1 : -1);
                    status=op<8 && next>=0 && next<=255;
                    if (status) value=unsigned(next);
                }
            }
        }
        edge();
        check(dut.success==status && dut.last_grant==reserved);
    };
    // Duplicate and malformed arms, a killed post, rearm before peers
    // run, then expiry winning over a subsequent release.
    transfer(0,0,true,false,0);
    transfer(1,0,true,false,0);
    transfer(1,1,true,false,0);
    transfer(2,0,true,false,0);
    transfer(3,0,true,false,0);
    transfer(0,4,false,true,0);
    transfer(0,4,false,false,0);
    transfer(1,0,true,false,0);
    transfer(0,4,false,false,0);
    transfer(0,4,false,false,4);
    // Leave at least one clearing edge after an expiry before rearming.
    for (unsigned i=0;i<100000;++i) {
        const unsigned mode=rng()%8;
        const unsigned bank=1+rng()%slots;
        const unsigned slot=rng()%4;
        const unsigned expired=mode==0 ? rng() & ((1u<<slots)-1) : 0;
        const bool arm=mode>=5;
        const unsigned op=arm ? slot : (mode>=3 ? slot+4 : slot);
        transfer(bank,op,arm,!expired && rng()%19==0,expired);
    }
    std::printf("MT6 handoffs=%u\n",handoffs);
    dut.final();
    VerilatedCov::write(argv[2]);
    std::printf("MT6 IO PASS seed=%u steps=%u claims=%u\n",seed,elapsed,grants);
}
