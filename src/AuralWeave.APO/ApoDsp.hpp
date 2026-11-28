#pragma once
#include <cstddef>
#include <array>
#include <cstdint>

namespace auralweave::apo {

// Snapshot configuration is created off the audio thread and remains immutable
// until the current audio graph is unlocked. No UI or registry calls are made
// from Process. Stages can be reordered per endpoint without allocations.
struct DspSettings final {
    float gain{1.0f};                 // 0.0 through 4.0
    bool gate_enabled{false};
    float gate_threshold_db{-55.0f}; // -80.0 through 0.0
    bool eq_enabled{false};
    std::uint32_t eq_bands{3};      // 3, 5 or 7
    std::array<float, 7> eq_db{};   // per-band -12 .. +12 dB
    bool compressor_enabled{false};
    float compressor_threshold_db{-18.0f}; // -60..0 dBFS
    float compressor_ratio{3.0f};         // 1..20
    float compressor_attack_ms{10.0f};    // 1..100
    float compressor_release_ms{150.0f};  // 10..1000
    float compressor_makeup_db{0.0f};     // 0..24
    bool limiter_enabled{false};
    float limiter_ceiling_db{-1.0f};  // -24.0 through 0.0
    // 0 Gain, 1 Gate, 2 EQ, 3 Compressor, 4 Limiter. Unique permutation.
    std::array<std::uint32_t, 5> stage_order{0, 1, 2, 3, 4};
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
    struct Biquad {
        double b0{1.0}, b1{}, b2{}, a1{}, a2{};
        std::array<double,32> z1{}, z2{};
        bool active{};
        void Configure(std::uint32_t rate, double frequency,
                       double gain_db, bool low_shelf, bool high_shelf) noexcept;
        void Process(float* interleaved, std::size_t frames,
                     std::uint32_t channels) noexcept;
    };
    std::array<Biquad, 7> eq_{};
    std::uint32_t eq_count_{0};
    DspSettings settings_{};
    std::uint32_t channels_{0};
    float gate_threshold_{0.0f};
    float gate_attack_{0.0f};
    float gate_release_{0.0f};
    float gate_envelope_{1.0f};
    float compressor_threshold_{1.0f};
    float compressor_exponent_{0.0f};
    float compressor_attack_{0.0f};
    float compressor_release_{0.0f};
    float compressor_makeup_{1.0f};
    float compressor_gain_{1.0f};
    float limiter_ceiling_{1.0f};
    float limiter_release_{0.0f};
    float limiter_gain_{1.0f};
};

} // namespace auralweave::apo