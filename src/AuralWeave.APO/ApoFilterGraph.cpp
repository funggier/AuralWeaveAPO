#include "ApoFilterGraph.hpp"
#include <new>
#include <exception>
#include <utility>

namespace auralweave::apo {
bool NativeFilterGraph::Prepare(std::uint32_t sample_rate,
    std::uint32_t channels, const NativeFilterConfiguration& config) noexcept {
    // Fail closed: release any previous graph before creating a new one.
    Reset();
    if (config.count > NativeFilterConfiguration::max_stages ||
        sample_rate < 8000 || sample_rate > 384000 ||
        channels == 0 || channels > 32)
        return false;

    for (std::uint32_t i=0; i<config.count; ++i) {
        const auto& slot=config.slots[i];
        if (static_cast<std::uint32_t>(slot.kind)>5) {Reset();return false;}
        DspSettings settings{};
        if (slot.enabled) {
            switch (slot.kind) {
                case NativeFilterKind::Gain:
                    settings.gain=slot.gain;
                    break;
                case NativeFilterKind::NoiseGate:
                    settings.gate_enabled=true;
                    settings.gate_threshold_db=slot.gate_threshold_db;
                    break;
                case NativeFilterKind::Equalizer:
                    settings.eq_enabled=true;
                    settings.eq_bands=slot.eq_bands;
                    settings.eq_db=slot.eq_db;
                    break;
                case NativeFilterKind::Compressor:
                    settings.compressor_enabled=true;
                    settings.compressor_threshold_db=slot.compressor_threshold_db;
                    settings.compressor_ratio=slot.compressor_ratio;
                    settings.compressor_attack_ms=slot.compressor_attack_ms;
                    settings.compressor_release_ms=slot.compressor_release_ms;
                    settings.compressor_makeup_db=slot.compressor_makeup_db;
                    break;
                case NativeFilterKind::Limiter:
                    settings.limiter_enabled=true;
                    settings.limiter_ceiling_db=slot.limiter_ceiling_db;
                    break;
                case NativeFilterKind::Rnnoise:
                    // In-process native RNNoise v0.1.1 from original AuralWeave.
                    // It requires mono/stereo and adds ~10ms frame latency.
                    // Do not instantiate it for unsupported multichannel.
                    if(channels<=2) {
                        try {
                            denoisers_[i]=std::make_unique<auralweave::RnnoiseProcessor>(
                                sample_rate,static_cast<std::uint16_t>(channels));
                        } catch(...) {Reset();return false;}
                    }
                    break;
            }
        }
        auto stage=std::unique_ptr<DspChain>(new(std::nothrow) DspChain{});
        if (!stage || !stage->Prepare(sample_rate,channels,settings)) {
            Reset();return false;
        }
        stages_[i]=std::move(stage);
        count_=i+1;
    }
    return true;
}

void NativeFilterGraph::Process(float* samples,std::size_t frames) noexcept {
    if (!samples || frames==0) return;
    for(std::uint32_t i=0;i<count_;++i) {
        if (denoisers_[i]) denoisers_[i]->process(samples,frames);
        else stages_[i]->Process(samples,frames);
    }
}

void NativeFilterGraph::Reset() noexcept {
    for (auto& stage : stages_) stage.reset();
    for (auto& denoiser : denoisers_) denoiser.reset();
    count_=0;
}
} // namespace auralweave::apo