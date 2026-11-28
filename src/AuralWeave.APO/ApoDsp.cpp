#include "ApoDsp.hpp"
#include <algorithm>
#include <cmath>
#include <numbers>

namespace auralweave::apo {

// Adapted from AuralWeave.Native/voice_filters.cpp: RBJ Audio EQ Cookbook.
// Unlike the original stereo-only biquad state, this has up to 32 channels.
void DspChain::Biquad::Configure(std::uint32_t rate, double hz,
                                double db, bool low, bool high) noexcept {
    *this = Biquad{};
    if (db == 0.0 || hz >= static_cast<double>(rate) / 2.0) return;
    active = true;
    const double amplitude = std::pow(10.0, db / 40.0);
    const double omega = 2.0 * std::numbers::pi * hz / rate;
    const double cosine = std::cos(omega), sine = std::sin(omega);
    double a0{};
    if (!low && !high) {
        const double alpha = sine / 1.6; // Q 0.8
        a0 = 1.0 + alpha / amplitude;
        a1 = b1 = -2.0 * cosine;
        a2 = 1.0 - alpha / amplitude;
        b0 = 1.0 + alpha * amplitude;
        b2 = 1.0 - alpha * amplitude;
    } else {
        const double sum = amplitude + 1.0;
        const double difference = amplitude - 1.0;
        const double beta = std::sqrt(2.0 * amplitude) * sine;
        const double sum_cos = sum * cosine;
        const double diff_cos = difference * cosine;
        if (low) {
            b0 = amplitude * (sum - diff_cos + beta);
            b1 = 2.0 * amplitude * (difference - sum_cos);
            b2 = amplitude * (sum - diff_cos - beta);
            a0 = sum + diff_cos + beta;
            a1 = -2.0 * (difference + sum_cos);
            a2 = sum + diff_cos - beta;
        } else {
            b0 = amplitude * (sum + diff_cos + beta);
            b1 = -2.0 * amplitude * (difference + sum_cos);
            b2 = amplitude * (sum + diff_cos - beta);
            a0 = sum - diff_cos + beta;
            a1 = 2.0 * (difference - sum_cos);
            a2 = sum - diff_cos - beta;
        }
    }
    b0 /= a0;
    b1 /= a0;
    b2 /= a0;
    a1 /= a0;
    a2 /= a0;
}

void DspChain::Biquad::Process(float* interleaved, std::size_t frames,
                               std::uint32_t channels) noexcept {
    if (!active) return;
    for (std::size_t f = 0; f < frames; ++f) {
        for (std::uint32_t ch = 0; ch < channels; ++ch) {
            float& sample = interleaved[f * channels + ch];
            const double input = sample;
            const double output = b0 * input + z1[ch];
            z1[ch] = b1 * input - a1 * output + z2[ch];
            z2[ch] = b2 * input - a2 * output;
            sample = static_cast<float>(output);
        }
    }
    // Flush very small IIR tails to avoid denormal CPU penalties.
    for (std::uint32_t ch = 0; ch < channels; ++ch) {
        if (std::abs(z1[ch]) < 1e-30) z1[ch] = 0.0;
        if (std::abs(z2[ch]) < 1e-30) z2[ch] = 0.0;
    }
}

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
        settings.limiter_ceiling_db > 0.0f ||
        !std::isfinite(settings.compressor_threshold_db) ||
        settings.compressor_threshold_db < -60.0f ||
        settings.compressor_threshold_db > 0.0f ||
        !std::isfinite(settings.compressor_ratio) ||
        settings.compressor_ratio < 1.0f ||
        settings.compressor_ratio > 20.0f ||
        !std::isfinite(settings.compressor_attack_ms) ||
        settings.compressor_attack_ms < 1.0f ||
        settings.compressor_attack_ms > 100.0f ||
        !std::isfinite(settings.compressor_release_ms) ||
        settings.compressor_release_ms < 10.0f ||
        settings.compressor_release_ms > 1000.0f ||
        !std::isfinite(settings.compressor_makeup_db) ||
        settings.compressor_makeup_db < 0.0f ||
        settings.compressor_makeup_db > 24.0f ||
        (settings.eq_bands != 3 && settings.eq_bands != 5 && settings.eq_bands != 7))
        return false;
    for (const float db : settings.eq_db)
        if (!std::isfinite(db) || db < -12.0f || db > 12.0f) return false;
    std::array<bool, 5> seen{};
    for (const auto kind : settings.stage_order) {
        if (kind >= 5 || seen[kind]) return false;
        seen[kind] = true;
    }

    channels_ = channels;
    settings_ = settings;
    eq_count_ = settings.eq_enabled ? settings.eq_bands : 0;
    static constexpr std::array<double,3> freq3{160.,1000.,3500.};
    static constexpr std::array<double,5> freq5{100.,300.,1000.,3000.,8000.};
    static constexpr std::array<double,7> freq7{80.,160.,400.,1000.,2500.,5000.,10000.};
    for (std::uint32_t i=0; i<7; ++i) {
        eq_[i]=Biquad{};
        if (i < eq_count_) {
            const double hz = eq_count_==3 ? freq3[i] :
                              eq_count_==5 ? freq5[i] : freq7[i];
            eq_[i].Configure(rate,hz,settings.eq_db[i],
                             i==0,i==eq_count_-1);
        }
    }
    gate_threshold_ = std::pow(10.0f, settings.gate_threshold_db / 20.0f);
    gate_attack_ = std::exp(-1.0f / (static_cast<float>(rate) * 0.005f));
    gate_release_ = std::exp(-1.0f / (static_cast<float>(rate) * 0.080f));
    compressor_threshold_=std::pow(10.0f,settings.compressor_threshold_db/20.0f);
    compressor_exponent_=1.0f/settings.compressor_ratio-1.0f;
    compressor_attack_=std::exp(-1000.0f/(rate*settings.compressor_attack_ms));
    compressor_release_=std::exp(-1000.0f/(rate*settings.compressor_release_ms));
    compressor_makeup_=std::pow(10.0f,settings.compressor_makeup_db/20.0f);
    limiter_ceiling_ = std::pow(10.0f, settings.limiter_ceiling_db / 20.0f);
    limiter_release_ = std::exp(-1.0f / (static_cast<float>(rate) * 0.100f));
    Reset();
    return true;
}

void DspChain::Reset() noexcept {
    gate_envelope_=1.0f;
    limiter_gain_=1.0f;
    compressor_gain_=1.0f;
    for (auto& band : eq_) {
        band.z1.fill(0.0);
        band.z2.fill(0.0);
    }
}

bool DspChain::Bypassed() const noexcept {
    if (channels_==0 || settings_.gain!=1.0f ||
        settings_.gate_enabled || settings_.compressor_enabled ||
        settings_.limiter_enabled) return false;
    for (std::uint32_t i=0; i<eq_count_; ++i)
        if (eq_[i].active) return false;
    return true;
}

void DspChain::Process(float* interleaved, std::size_t frames) noexcept {
    if (!interleaved || !channels_ || !frames || Bypassed()) return;
    const std::size_t channels=channels_;
    // Sanitize non-finite input exactly once, regardless of stage order.
    for (std::size_t i=0; i<frames*channels; ++i)
        if (!std::isfinite(interleaved[i])) interleaved[i]=0.0f;

    for (const auto stage : settings_.stage_order) {
        switch (stage) {
        case 0: // Gain
            if (settings_.gain==1.0f) break;
            for (std::size_t i=0; i<frames*channels; ++i)
                interleaved[i]=std::clamp(
                    interleaved[i]*settings_.gain,-1.0f,1.0f);
            break;
        case 1: // Noise Gate
            if (!settings_.gate_enabled) break;
            for (std::size_t f=0;f<frames;++f) {
                const std::size_t offset=f*channels;
                float peak=0.0f;
                for(std::size_t c=0;c<channels;++c)
                    peak=std::max(peak,std::abs(interleaved[offset+c]));
                const float target=peak>=gate_threshold_?1.0f:0.0f;
                const float smoothing=target>gate_envelope_?
                    gate_attack_:gate_release_;
                gate_envelope_=target+smoothing*(gate_envelope_-target);
                for(std::size_t c=0;c<channels;++c)
                    interleaved[offset+c]*=gate_envelope_;
            }
            break;
        case 2: // EQ
            for(std::uint32_t b=0;b<eq_count_;++b)
                eq_[b].Process(interleaved,frames,channels_);
            break;
        case 3: // Compressor
            if (!settings_.compressor_enabled) break;
            for(std::size_t f=0;f<frames;++f) {
                const std::size_t offset=f*channels;
                float peak=0.0f;
                for(std::size_t c=0;c<channels;++c)
                    peak=std::max(peak,std::abs(interleaved[offset+c]));
                const float target=peak>compressor_threshold_?
                    std::pow(peak/compressor_threshold_,compressor_exponent_) : 1.0f;
                const float smoothing=target<compressor_gain_?
                    compressor_attack_:compressor_release_;
                compressor_gain_=target+smoothing*(compressor_gain_-target);
                const float applied=compressor_gain_*compressor_makeup_;
                for(std::size_t c=0;c<channels;++c)
                    interleaved[offset+c]*=applied;
            }
            break;
        case 4: // Limiter
            if(!settings_.limiter_enabled) break;
            for(std::size_t f=0;f<frames;++f) {
                const std::size_t offset=f*channels;
                float peak=0.0f;
                for(std::size_t c=0;c<channels;++c)
                    peak=std::max(peak,std::abs(interleaved[offset+c]));
                const float needed=peak>limiter_ceiling_?
                    limiter_ceiling_/peak:1.0f;
                limiter_gain_=needed<limiter_gain_?needed:
                    (1.0f+limiter_release_*(limiter_gain_-1.0f));
                for(std::size_t c=0;c<channels;++c) {
                    float& value=interleaved[offset+c];
                    value=std::clamp(value*limiter_gain_,
                                     -limiter_ceiling_,limiter_ceiling_);
                }
            }
            break;
        default: // Prepare() validated the permutation; never reachable.
            break;
        }
    }
}

} // namespace auralweave::apo