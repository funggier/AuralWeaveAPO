#pragma once
#include <cstddef>
#include <cstdint>

namespace auralweave::apo {

// Snapshot configuration is created off the audio thread and remains immutable
// until the current audio graph is unlocked. No UI or registry calls are made
// from Process. The ordered stages are Gain -> Gate -> Limiter.
struct DspSettings final {
    float gain{1.0f};                 // 0.0 through 4.0
    bool gate_enabled{false};
    float gate_threshold_db{-55.0f}; // -80.0 through 0.0
    bool limiter_enabled{false};
    float limiter_ceiling_db{-1.0f};  // -24.0 through 0.0
};

class DspChain final {
public:
    [[nodiscard]] bool Prepare(std::uint32_t sample_rate,
                               std::uint32_t channels,
                               const DspSettings& settings) noexcept;
    void Process(float* interleaved, std::size_t frames) noexcept;
    void Reset() noexcept;
    [[nodiscard]] bool Bypassed() const noexcept;
    [[nodiscard]] std::uint32_t Channels() const noexcept { return channels_; }

private:
    DspSettings settings_{};
    std::uint32_t channels_{0};
    float gate_threshold_{0.0f};
    float gate_attack_{0.0f};
    float gate_release_{0.0f};
    float gate_envelope_{1.0f};
    float limiter_ceiling_{1.0f};
    float limiter_release_{0.0f};
    float limiter_gain_{1.0f};
};

} // namespace auralweave::apo
