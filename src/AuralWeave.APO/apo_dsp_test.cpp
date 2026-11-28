#include "ApoDsp.hpp"
#include <array>
#include <cmath>
#include <cstdio>
#include <limits>
#include <numbers>
#include <algorithm>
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
    // 7-band EQ reuses the RBJ filter topology from native AuralWeave,
    // extended to 6 channels. Processing must be chunk-invariant.
    cfg=DspSettings{};
    cfg.eq_enabled=true;
    cfg.eq_bands=7;
    cfg.eq_db={6.0f,0.0f,0.0f,0.0f,0.0f,0.0f,0.0f};
    DspChain eqA, eqB;
    if(!eqA.Prepare(48000,6,cfg)||!eqB.Prepare(48000,6,cfg))return 15;
    std::vector<float> single(48000*6), chunked(48000*6);
    for(std::size_t frame=0;frame<48000;frame++){
        const float value=0.03f*std::sin(
            2.0f*std::numbers::pi_v<float>*50.0f*static_cast<float>(frame)/48000.0f);
        for(std::size_t ch=0;ch<6;ch++)
            single[frame*6+ch]=chunked[frame*6+ch]=value;
    }
    eqA.Process(single.data(),48000);
    for(std::size_t block=0;block<480;block++)
        eqB.Process(chunked.data()+block*100*6,100);
    double outputPower=0.0,inputPower=0.0;
    for(std::size_t i=10000*6;i<single.size();i+=6){
        const double sample=single[i];
        if(!std::isfinite(sample))return 16;
        outputPower+=sample*sample;
        const double source=0.03*std::sin(
            2.0*std::numbers::pi*50.0*static_cast<double>(i/6)/48000.0);
        inputPower+=source*source;
    }
    if(outputPower < inputPower*1.25)return 17;
    for(std::size_t i=0;i<single.size();i++)
        if(std::abs(single[i]-chunked[i])>0.00025f)return 18;

    // Adapted AuralWeave compressor: verify reduction after attack, with linked channels.
    cfg=DspSettings{};
    cfg.compressor_enabled=true;
    cfg.compressor_threshold_db=-18.0f;
    cfg.compressor_ratio=4.0f;
    cfg.compressor_attack_ms=10.0f;
    cfg.compressor_release_ms=150.0f;
    if(!dsp.Prepare(48000,2,cfg))return 19;
    std::vector<float> compressed(48000*2,0.9f);
    dsp.Process(compressed.data(),48000);
    if(!std::isfinite(compressed.back()) ||
       compressed.back() >= 0.40f ||
       compressed.back() <= 0.12f) return 20;
    cfg.compressor_ratio=0.0f;
    if(dsp.Prepare(48000,2,cfg))return 21;

    // A different endpoint may use a different DSP order. Confirm that
    // moving Gain after Limiter has a different, deterministic result.
    cfg=DspSettings{};
    cfg.gain=2.0f;
    cfg.limiter_enabled=true;
    cfg.limiter_ceiling_db=-6.0f;
    DspChain orderedA,orderedB;
    if(!orderedA.Prepare(48000,2,cfg))return 22;
    cfg.stage_order={4,1,2,3,0};
    if(!orderedB.Prepare(48000,2,cfg))return 23;
    std::array<float,2> firstOrder{0.4f,-0.4f};
    std::array<float,2> secondOrder=firstOrder;
    orderedA.Process(firstOrder.data(),1);
    orderedB.Process(secondOrder.data(),1);
    if(!close(firstOrder[0],std::pow(10.0f,-6.0f/20.0f)) ||
       !close(secondOrder[0],0.8f)) return 24;
    cfg.stage_order={0,0,2,3,4};
    if(dsp.Prepare(48000,2,cfg))return 25;

    std::puts("PASS: Gain, Gate, 7-band EQ, Compressor, Limiter, per-device stage ordering, multichannel, chunk-invariance, invalid config and nonfinite safety");
    return 0;
}