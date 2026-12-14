// MT4-001. A monotonic 64-bit reference checks 32-bit modular hardware time.
#include "Vmt4_ready.h"
#include "verilated_cov.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <random>

namespace {
constexpr unsigned slots=BANK_COUNT-1;
constexpr uint32_t all=(uint32_t{1}<<slots)-1;
constexpr unsigned init=0x7ca, sleep_op=0x7cb, finish=0x7cc, tick=0x7cd,
                   signal_op=0x7cf, wait_op=0x7d0;
unsigned seed,step;
void check(bool ok,const char* why) {
    if (!ok) {
        std::fprintf(stderr,"seed=%u step=%u banks=%u %s\n",seed,step,BANK_COUNT,why);
        std::abort();
    }
}
struct Fixture {
    Vmt4_ready hw;
    Fixture() { hw.grant=0; } // Baseline MT4 has no semaphore device.
    uint64_t time{},deadline[slots]{};
    uint32_t ready{},events{};
    bool live{};
    void edge() {
        hw.clk=0; hw.eval();
        hw.clk=1; hw.eval();
        hw.clk=0; hw.eval();
        check(hw.ready==ready && hw.initialized==live,"commit");
    }
    void reset() {
        ready=events=0; time=0; live=false;
        for (auto& d:deadline) d=0;
        hw.rst_n=hw.write=hw.kill=hw.pending=0;
        hw.seeded=all;
        edge(); hw.rst_n=1;
    }
    // Delay and step are relative in the reference. Only the bus wraps.
    void send(unsigned op,unsigned bank,uint32_t arg,bool bad=false,bool kill=false,bool pending=false) {
        hw.write=1; hw.kill=kill; hw.pending=pending;
        hw.addr=op; hw.owner=bank;
        hw.value=(op==tick || op==sleep_op || op==wait_op) ? uint32_t(time+arg) : arg;
        hw.eval();
        check(hw.invalid==bad,"validation");
        if (!bad && !kill) {
            if (op==init) { live=true; ready=arg; }
            if (op==tick) time+=arg;
            if (op==sleep_op || op==wait_op || op==finish) {
                const unsigned i=bank-1;
                ready &= ~(1u<<i);
                if (op!=finish) deadline[i]=time+arg;
                if (op==wait_op) events|=1u<<i;
            }
            for (unsigned i=0;i<slots;++i) {
                if (deadline[i] && (deadline[i]<=time || (op==signal_op && (events&(1u<<i))))) {
                    deadline[i]=0; ready|=1u<<i; events&=~(1u<<i);
                }
            }
        }
        edge();
    }
    void run() {
        reset();
        send(tick,0,1,true);
        send(init,0,0,true);
        send(init,0,all^1,true);
        send(init,0,all,false,true);
        send(init,0,all);
        send(init,0,all,true);
        send(0x7ce,0,0,true);
        send(tick,0,0x80000000u,true);
        send(signal_op,0,1,true);
        send(finish,1,1,true);
        send(sleep_op,0,1,true);
        send(sleep_op,BANK_COUNT,1,true);
        send(sleep_op,1,0,true);
        send(wait_op,1,0x80000000u,true);
        send(finish,1,0,true,false,true);
        send(tick,0,0x7fffffffu); send(tick,0,0x7fffffffu);
        send(sleep_op,1,3); send(wait_op,2,3); send(wait_op,3,4);
        send(finish,1,0,true); send(tick,0,2);
        send(signal_op,0,0,false,true);
        send(tick,0,1); send(signal_op,0,0);
        send(finish,1,0); send(tick,0,100); send(signal_op,0,0);
        std::mt19937 random(seed);
        for (step=0;step<50000;++step) {
            if (step%256==0) { reset(); send(init,0,all); }
            const unsigned i=random()%slots;
            const bool active=ready&(1u<<i);
            const bool killed=random()%13==0;
            const unsigned action=random()%10;
            if (action<4) send(tick,0,random()&0x7fffffffu,false,killed);
            else if (action<6) send(signal_op,0,0,false,killed);
            else if (action==6) send(finish,i+1,0,!active,killed);
            else send(action==7 ? sleep_op : wait_op,i+1,1+random()%0x7fffffffu,!active,killed);
        }
    }
};
}
int main(int argc,char** argv) {
    if (argc!=3) return 2;
    seed=static_cast<unsigned>(std::strtoul(argv[1],nullptr,10));
    Fixture f;
    f.run();
    f.hw.final();
    VerilatedCov::write(argv[2]);
    std::printf("MT4 PASS banks=%u seed=%u transitions=%u\n",BANK_COUNT,seed,step);
}
