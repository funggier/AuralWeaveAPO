#include "ApoDsp.hpp"
#include <array>
#include <cmath>
#include <cstdio>
#include <limits>
#include <vector>

using auralweave::apo::DspChain;
using auralweave::apo::DspSettings;

bool close(float a,float b,float eps=0.0005f){return std::fabs(a-b)<=eps;}
int main(){
    DspChain dsp;
    DspSettings cfg;
    if(!dsp.Prepare(48000,2,cfg)||!dsp.Bypassed())return 1;
    std::array<float,4> stereo{0.25f,-0.5f,0.75f,-0.9f};
    dsp.Process(stereo.data(),2);
    if(!close(stereo[0],0.25f)||!close(stereo[3],-0.9f))return 2;

    cfg.gain=0.5f;
    if(!dsp.Prepare(48000,2,cfg)||dsp.Bypassed())return 3;
    dsp.Process(stereo.data(),2);
    if(!close(stereo[0],0.125f)||!close(stereo[3],-0.45f))return 4;

    // The gate follows envelope attack/release without oscillating on chunk boundaries.
    cfg=DspSettings{};
    cfg.gate_enabled=true;
    cfg.gate_threshold_db=-20.0f;
    if(!dsp.Prepare(48000,2,cfg))return 5;
    std::vector<float> quiet(48000*2,0.01f);
    for(int i=0;i<48;++i)dsp.Process(quiet.data()+i*1000*2,1000);
    if(std::fabs(quiet.back())>0.0001f)return 6;
    std::vector<float> loud(10000*2,0.7f);
    for(int i=0;i<10;++i)dsp.Process(loud.data()+i*1000*2,1000);
    if(loud.back()<0.69f)return 7;

    cfg=DspSettings{};
    cfg.limiter_enabled=true;
    cfg.limiter_ceiling_db=-6.0f;
    if(!dsp.Prepare(48000,2,cfg))return 8;
    std::array<float,8> loudPair{0.9f,0.45f,0.9f,0.45f,0.9f,0.45f,0.9f,0.45f};
    dsp.Process(loudPair.data(),4);
    const float ceiling=std::pow(10.0f,-6.0f/20.0f);
    if(loudPair[0]>ceiling+0.0001f||!close(loudPair[1]*2.0f,loudPair[0]))return 9;

    // Support more than stereo without sharing gain state incorrectly.
    cfg=DspSettings{};
    cfg.gain=0.75f;
    if(!dsp.Prepare(96000,6,cfg))return 10;
    std::array<float,12> surround{};
    surround.fill(0.8f);
    dsp.Process(surround.data(),2);
    for(float value:surround)if(!close(value,0.6f))return 11;

    cfg.gain=std::numeric_limits<float>::quiet_NaN();
    if(dsp.Prepare(48000,2,cfg))return 12;
    cfg=DspSettings{};
    cfg.gain=0.5f;
    if(!dsp.Prepare(48000,2,cfg))return 13;
    std::array<float,2> nonfinite{std::numeric_limits<float>::infinity(),
                                   std::numeric_limits<float>::quiet_NaN()};
    dsp.Process(nonfinite.data(),1);
    if(nonfinite[0]!=0||nonfinite[1]!=0)return 14;
    std::puts("PASS: Gain, Gate, Limiter, channel linking, 6-channel audio, invalid config and nonfinite safety");
    return 0;
}
