// Differential test against the real NexRT software scheduler. This target
// drives the CSR retirement interface independently of the CPU simulation.
#include "Vmt3_scheduler.h"
#include "verilated_cov.h"
#include "scheduler.hpp"
#include <cstdio>
#include <cstdlib>
#include <random>

namespace {
constexpr unsigned slots=RTOS_MAX_THREADS;
constexpr unsigned banks=slots+1;
constexpr uint32_t mask=(uint32_t{1}<<slots)-1;
constexpr uint32_t all=mask|(uint32_t{1}<<slots);
constexpr uint32_t rotate=uint32_t{1}<<31;
unsigned step, seed;

void require(bool ok,const char* what) {
    if (!ok) {
        std::fprintf(stderr,"MT3 mismatch seed=%u step=%u banks=%u %s\n",seed,step,banks,what);
        std::abort();
    }
}
struct Rig {
    Vmt3_scheduler dut;
    rtos::detail::Scheduler reference{};
    rtos::Thread tasks[slots]{},idle{};
    rtos::Thread* prior{};

    void edge() {
        dut.clk=0; dut.eval();
        dut.clk=1; dut.eval();
        dut.clk=0; dut.eval();
    }
    void reset() {
        dut.priority_we=dut.dispatch=dut.consume=dut.kill=0;
        dut.command=0;
        dut.seeded=all;
        dut.rst_n=0; edge(); dut.rst_n=1;
        require(!dut.pending && dut.previous==0,"reset");
        reference={};
        prior=nullptr;
        for (auto& t:tasks) {
            t={};
            require(reference.add(t),"registry");
        }
    }
    // A malformed or aborted operation must never alter the outstanding
    // decision. Further valid dispatches check the preserved order.
    void reject(bool malformed=true) {
        auto before=dut.previous;
        auto valid=dut.pending;
        dut.eval();
        require(dut.invalid==malformed,"command validation");
        edge();
        require(dut.previous==before && dut.pending==valid,"unwanted commit");
        dut.priority_we=dut.dispatch=dut.consume=dut.kill=0;
    }
    void weight(unsigned i,unsigned priority) {
        tasks[i].priority=static_cast<uint8_t>(priority);
        dut.priority_we=1;
        dut.command=(priority<<5)|i;
        dut.eval();
        require(!dut.invalid,"priority write");
        edge(); dut.priority_we=0;
    }
    void decide(uint32_t ready,bool turn) {
        for (unsigned i=0;i<slots;++i)
            tasks[i].state=(ready&(uint32_t{1}<<i)) ? rtos::State::ready : rtos::State::blocked;
        auto* expected=reference.pick(prior,turn);
        const unsigned id=expected ? unsigned(reference.index_of(*expected))+1 : banks;
        dut.dispatch=1;
        dut.command=ready|(turn ? rotate : 0);
        dut.eval();
        if (dut.winner!=id)
            std::fprintf(stderr,"mask=%08x previous=%u expected=%u actual=%u\n",
                         dut.command,unsigned(dut.previous),id,unsigned(dut.winner));
        require(!dut.invalid && dut.winner==id,"selection");
        edge(); dut.dispatch=0;
        require(dut.pending && dut.previous==id,"publish");
        if (step%31==0) {
            dut.priority_we=1; dut.command=0; reject();
            dut.dispatch=1; dut.command=0; reject();
            dut.consume=1; dut.kill=1; reject(false);
        }
        dut.consume=1; dut.eval();
        require(!dut.invalid,"consume");
        edge(); dut.consume=0;
        require(!dut.pending && dut.previous==id,"consumed");
        prior=expected ? expected : &idle;
    }
    void run() {
        reset();
        // Nonrotating boot must preserve registration order on the next tie.
        for (unsigned i=0;i<slots;++i) weight(i,0);
        decide(mask,false);
        decide(mask & ~uint32_t{1},false);
        decide(mask,true);
        reset();
        dut.consume=1; reject();
        dut.seeded=0;
        dut.priority_we=1; reject();
        dut.dispatch=1; reject();
        dut.seeded=all;
        dut.dispatch=1; dut.command=1; reject(); // Missing priority.
        dut.priority_we=1; dut.command=slots; reject();
        dut.priority_we=1; dut.command=8192; reject();
        dut.priority_we=dut.dispatch=1; dut.command=0; reject();
        for (unsigned i=0;i<slots;i++) weight(i,0);
        if (slots<31) { dut.dispatch=1; dut.command=mask+1; reject(); }
        dut.seeded=all-1;
        dut.dispatch=1; dut.command=1; reject();
        dut.seeded=all;
        dut.dispatch=1; dut.kill=1; dut.command=mask|rotate; reject(false);
        decide(mask,true);
        for (unsigned i=0;i<slots*3;++i) decide(mask,true);
        decide(0,true);
        decide(mask,false);
        weight(slots-1,255);
        decide(mask,true);
        require(dut.previous==slots,"last slot");
        std::mt19937 rng(seed);
        // Keep invalid descriptors on a separate stream so existing replay
        // seeds still exercise the identical sequence of legal commands.
        std::mt19937 malformed(seed ^ 0xa73c55d1u);
        for (step=1;step<=50000;++step) {
            if (step%10==0) {
                dut.priority_we=1;
                dut.command=malformed() | (uint32_t{1} << 13);
                reject();
                if constexpr (slots<31) {
                    dut.dispatch=1;
                    dut.command=malformed() | (uint32_t{1} << slots);
                    reject();
                }
            }
            if (step%4096==0) {
                reset();
                for (unsigned i=0;i<slots;++i) weight(i,rng()%4);
            }
            if (rng()%3==0) weight(rng()%slots,rng()%5 ? rng()%4 : rng()%256);
            const uint32_t ready=(step%17==0) ? 0 : (step%19==0 ? mask : rng()&mask);
            decide(ready,(rng()&1)!=0);
        }
        dut.final();
    }
};
}
int main(int argc,char** argv) {
    Verilated::commandArgs(argc,argv);
    if (argc!=3) return 2;
    seed=static_cast<unsigned>(std::strtoul(argv[1],nullptr,10));
    Rig rig;
    rig.run();
    VerilatedCov::write(argv[2]);
    std::printf("PASS MT3 banks=%u seed=%u random_decisions=50000\n",banks,seed);
}
