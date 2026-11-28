#include "ApoDsp.hpp"
#include <algorithm>
#include <cmath>
#include <limits>

namespace auralweave::apo {

bool DspChain::Prepare(std::uint32_t rate, std::uint32_t channels,
                       const DspSettings& settings) noexcept {
    channels_ = 0;
    if (rate < 8000 || rate > 384000 || channels == 0 || channels > 32 ||
        !std::isfinite(settings.gain) || settings.gain < 0.0f ||
        settings.gain > 4.0f ||
        !std::isfinite(settings.gate_threshold_db) ||
        settings.gate_threshold_db < -80.0f ||
        settings.gate_threshold_db > 0.0f ||
        !std::isfinite(settings.limiter_ceiling_db) ||
        settings.limiter_ceiling_db < -24.0f ||
        settings.limiter_ceiling_db > 0.0f) return false;

    channels_ = channels;
    settings_ = settings;
    gate_threshold_ = std::pow(10.0f, settings.gate_threshold_db / 20.0f);
    gate_attack_ = std::exp(-1.0f / (static_cast<float>(rate) * 0.005f));
    gate_release_ = std::exp(-1.0f / (static_cast<float>(rate) * 0.080f));
    limiter_ceiling_ = std::pow(10.0f, settings.limiter_ceiling_db / 20.0f);
    limiter_release_ = std::exp(-1.0f / (static_cast<float>(rate) * 0.100f));
    Reset();
    return true;
}

void DspChain::Reset() noexcept {
    gate_envelope_ = 1.0f;
    limiter_gain_ = 1.0f;
}

bool DspChain::Bypassed() const noexcept {
    return channels_ != 0 && settings_.gain == 1.0f &&
           !settings_.gate_enabled && !settings_.limiter_enabled;
}

void DspChain::Process(float* interleaved, std::size_t frames) noexcept {
    if (!interleaved || !channels_ || !frames || Bypassed()) return;
    const std::size_t channels = channels_;
    for (std::size_t frame = 0; frame < frames; ++frame) {
        float peak = 0.0f;
        const std::size_t offset = frame * channels;
        for (std::size_t ch = 0; ch < channels; ++ch) {
            float value = interleaved[offset + ch];
            // Avoid poisoning persistent DSP state with non-finite input.
            if (!std::isfinite(value)) value = 0.0f;
            value = std::clamp(value * settings_.gain, -1.0f, 1.0f);
            interleaved[offset + ch] = value;
            peak = std::max(peak, std::abs(value));
        }

        if (settings_.gate_enabled) {
            const float target = peak >= gate_threshold_ ? 1.0f : 0.0f;
            const float smoothing = target > gate_envelope_ ?
                gate_attack_ : gate_release_;
            gate_envelope_ = target + smoothing * (gate_envelope_ - target);
            for (std::size_t ch = 0; ch < channels; ++ch)
                interleaved[offset + ch] *= gate_envelope_;
            peak *= gate_envelope_;
        }
        if (settings_.limiter_enabled) {
            const float required = peak > limiter_ceiling_ ?
                limiter_ceiling_ / peak : 1.0f;
            limiter_gain_ = required < limiter_gain_ ?
                required : (1.0f + limiter_release_ * (limiter_gain_ - 1.0f));
            for (std::size_t ch = 0; ch < channels; ++ch) {
                float& value = interleaved[offset + ch];
                value = std::clamp(value * limiter_gain_,
                                   -limiter_ceiling_, limiter_ceiling_);
            }
        }
    }
}

} // namespace auralweave::apo
