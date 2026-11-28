#pragma once
#include "ApoDsp.hpp"
#include "auralweave/rnnoise_processor.hpp"
#include <array>
#include <cstddef>
#include <cstdint>
#include <memory>

namespace auralweave::apo {

// Versioned endpoint configuration follows the AuralWeave native concept:
// an ordered sequence of independently enabled, independently stateful
// instances. No allocations or external calls occur during APOProcess.
enum class NativeFilterKind : std::uint32_t {
    Gain = 0, NoiseGate = 1, Equalizer = 2, Compressor = 3, Limiter = 4,
    Rnnoise = 5
};

struct NativeFilterSlot final {
    NativeFilterKind kind{NativeFilterKind::Gain};
    bool enabled{true};
    float gain{1.0f};
    float gate_threshold_db{-55.0f};
    std::uint32_t eq_bands{3};
    std::array<float,7> eq_db{};
    float compressor_threshold_db{-18.0f};
    float compressor_ratio{3.0f};
    float compressor_attack_ms{10.0f};
    float compressor_release_ms{150.0f};
    float compressor_makeup_db{};
    float limiter_ceiling_db{-1.0f};
};

struct NativeFilterConfiguration final {
    static constexpr std::uint32_t max_stages = 64;
    std::uint32_t count{};
    std::array<NativeFilterSlot, max_stages> slots{};
};

class NativeFilterGraph final {
public:
    [[nodiscard]] bool Prepare(std::uint32_t sample_rate,
        std::uint32_t channels, const NativeFilterConfiguration& config) noexcept;
    void Process(float* samples, std::size_t frames) noexcept;
    void Reset() noexcept;
    [[nodiscard]] std::uint32_t StageCount() const noexcept { return count_; }
private:
    // Each filter is a separate instance with its own Gate/EQ/Compressor
    // smoothing state. The existing DspChain algorithms were adapted from
    // original AuralWeave.Native (not third-party plugin code).
    std::array<std::unique_ptr<DspChain>, NativeFilterConfiguration::max_stages> stages_{};
    std::array<std::unique_ptr<auralweave::RnnoiseProcessor>,
        NativeFilterConfiguration::max_stages> denoisers_{};
    std::uint32_t count_{};
};
} // namespace auralweave::apo