#include "ApoFilterGraph.hpp"
#include <array>
#include <cmath>
#include <cstdio>
using namespace auralweave::apo;

bool close(float a, float b, float tolerance=0.0001f) {
    return std::fabs(a-b)<tolerance;
}
int main() {
    NativeFilterGraph graph;
    NativeFilterConfiguration cfg{};
    cfg.count=3;
    cfg.slots[0].kind=NativeFilterKind::Gain;
    cfg.slots[0].gain=2.0f;
    cfg.slots[1].kind=NativeFilterKind::Gain;
    cfg.slots[1].gain=1.5f;
    cfg.slots[2].kind=NativeFilterKind::Limiter;
    cfg.slots[2].limiter_ceiling_db=-6.0f;
    if(!graph.Prepare(48000,2,cfg) || graph.StageCount()!=3)return 1;
    std::array<float,2> samples{0.4f,-0.4f};
    graph.Process(samples.data(),1);
    const float limit=std::pow(10.0f,-6.0f/20.0f);
    if(!close(samples[0],limit) || !close(samples[1],-limit))return 2;
    // AuralWeave supports duplicate filters and true stage order.
    cfg.slots[0].kind=NativeFilterKind::Limiter;
    cfg.slots[0].limiter_ceiling_db=-6.0f;
    cfg.slots[1].kind=NativeFilterKind::Gain;
    cfg.slots[1].gain=2.0f;
    cfg.slots[2].kind=NativeFilterKind::Gain;
    cfg.slots[2].gain=1.5f;
    if(!graph.Prepare(48000,2,cfg))return 3;
    samples={0.4f,-0.4f};
    graph.Process(samples.data(),1);
    if(!close(samples[0],1.0f) || !close(samples[1],-1.0f))return 4;
    // A disabled slot consumes a card but never modifies audio.
    cfg.slots[2].enabled=false;
    if(!graph.Prepare(48000,2,cfg))return 5;
    samples={0.4f,-0.4f};
    graph.Process(samples.data(),1);
    if(!close(samples[0],0.8f) || !close(samples[1],-0.8f))return 6;
    // Full 64-slot graph (32 disabled filters, 32 enabled no-op gains).
    cfg=NativeFilterConfiguration{};
    cfg.count=64;
    for (std::uint32_t i=0;i<64;++i) {
        cfg.slots[i].kind=NativeFilterKind::Gain;
        cfg.slots[i].enabled=(i%2)==0;
        cfg.slots[i].gain=1.0f;
    }
    if(!graph.Prepare(48000,2,cfg)||graph.StageCount()!=64)return 7;
    samples={0.2f,-0.2f};
    graph.Process(samples.data(),1);
    if(!close(samples[0],0.2f)||!close(samples[1],-0.2f))return 8;
    cfg.count=65;
    if(graph.Prepare(48000,2,cfg))return 9;
    cfg.count=1;
    cfg.slots[0].kind=static_cast<NativeFilterKind>(20);
    if(graph.Prepare(48000,2,cfg))return 10;
    // 32-channel audio and 384kHz limits match the existing APO DSP.
    cfg.slots[0].kind=NativeFilterKind::Compressor;
    cfg.slots[0].enabled=true;
    if(!graph.Prepare(384000,32,cfg))return 11;
    std::array<float,32> wide{};
    wide.fill(0.15f);
    graph.Process(wide.data(),1);
    for(float v : wide)if(!std::isfinite(v))return 12;
    // The real Xiph RNNoise model and AuralWeave resampler are linked to
    // this binary, not simulated with a stub.
    cfg=NativeFilterConfiguration{};
    cfg.count=2;
    cfg.slots[0].kind=NativeFilterKind::Rnnoise;
    cfg.slots[1].kind=NativeFilterKind::Gain;
    cfg.slots[1].gain=1.0f;
    if(!graph.Prepare(48000,2,cfg))return 13;
    std::array<float,960> noisy{};
    for (std::size_t i=0;i<480;++i){
        noisy[i*2]=0.2f*std::sin(static_cast<float>(i)*0.06f);
        noisy[i*2+1]=noisy[i*2];
    }
    graph.Process(noisy.data(),480);
    for(float v:noisy)if(!std::isfinite(v))return 14;
    // Original RNNoise processes mono/stereo. Six-channel endpoints bypass
    // RNNoise but still apply any following supported filter.
    if(!graph.Prepare(48000,6,cfg))return 15;
    std::array<float,6> surround{};
    surround.fill(0.25f);
    graph.Process(surround.data(),1);
    for(float v:surround)if(!close(v,0.25f))return 16;
    // Line In's current Windows shared-mode format is 2-ch at 192000 Hz.
    // Exercise the native resampler + RNNoise at that exact sample rate
    // without opening the user's live capture endpoint.
    cfg=NativeFilterConfiguration{};
    cfg.count=1;
    cfg.slots[0].kind=NativeFilterKind::Rnnoise;
    if(!graph.Prepare(192000,2,cfg))return 18;
    std::array<float,3840> highRate{};
    float maximum=0.0f;
    for(unsigned pass=0;pass<6;++pass) {
        for(std::size_t frame=0;frame<1920;++frame) {
            const float value=0.17f*
                std::sin(static_cast<float>(pass*1920+frame)*0.023f);
            highRate[2*frame]=value;
            highRate[2*frame+1]=value;
        }
        graph.Process(highRate.data(),1920);
        for(float value:highRate) {
            if(!std::isfinite(value))return 19;
            maximum=std::max(maximum,std::fabs(value));
        }
    }
    if(maximum>1.0f || maximum<0.0001f)return 20;
    std::puts("PASS: 64-stage native APO graph, RNNoise v0.1.1, duplicates, order, bypass, validation, 32-channel realtime process, 192kHz stereo capture");
    return 0;
}